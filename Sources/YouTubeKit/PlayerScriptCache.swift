import Foundation

/// A fresh JavaScript context receives exactly one representation of a program.
enum PlayerProgram: Sendable, Equatable {
    case source(String)
    case prepared(String)
}

/// All YouTube instances share one script. Keep the URL and source in the same
/// snapshot so concurrent loads cannot pair a URL with another script's text.
@available(iOS 13.0, watchOS 6.0, tvOS 13.0, macOS 10.15, *)
actor PlayerScriptCache {
    final class Entry: Sendable, Equatable {
        let url: URL
        let source: String

        init(url: URL, data: Data) {
            self.url = url
            self.source = String(data: data, encoding: .utf8) ?? ""
        }

        // Swift string equality treats canonically equivalent spellings as equal.
        // Source programs can distinguish those spellings inside literals.
        static func == (lhs: Entry, rhs: Entry) -> Bool {
            lhs === rhs || (lhs.url == rhs.url && lhs.source.utf8.elementsEqual(rhs.source.utf8))
        }
    }

    private var current: (entry: Entry, prepared: String?)?

    func entry(for url: URL) -> Entry? {
        current?.entry.url == url ? current?.entry : nil
    }

    func load(
        for url: URL,
        replacing rejected: Entry?,
        fetch: @Sendable () async throws -> Data
    ) async throws -> Entry {
        // Another lookup may already have refreshed this URL. Reject only
        // the failed contents and check for a replacement in one actor turn.
        if let rejected { invalidate(rejected) }
        if let cached = entry(for: url) { return cached }
        let data = try await fetch()
        return Entry(url: url, data: data)
    }

    private func preparation(for entry: Entry) -> String? {
        current?.entry == entry ? current?.prepared : nil
    }

    // Only the immutable text crosses requests. Run the expensive work outside
    // the actor so unrelated lookups never wait on another JavaScript context.
    nonisolated func process<Element>(
        _ entry: Entry,
        using run: (PlayerProgram) throws -> (streams: [Element], prepared: String?)
    ) async throws -> [Element] {
        if let cached = await preparation(for: entry) {
            try Task.checkCancellation()
            do {
                let result = try run(.prepared(cached))
                try Task.checkCancellation()
                // Never republish a hit after a concurrent invalidation.
                if !result.streams.isEmpty { return result.streams }
            } catch is CancellationError {
                throw CancellationError()
            } catch {
                try Task.checkCancellation()
            }
            // Fall back to the original input once. Only an error from that
            // path should trigger the existing network refresh.
            await discardPreparation(for: entry, matching: cached)
        }

        try Task.checkCancellation()
        let result = try run(.source(entry.source))
        try Task.checkCancellation()
        if !result.streams.isEmpty {
            await confirm(entry, prepared: result.prepared)
        }
        return result.streams
    }

    private func discardPreparation(for entry: Entry, matching text: String) {
        guard current?.entry == entry, current?.prepared?.utf8.elementsEqual(text.utf8) == true else { return }
        current?.prepared = nil
    }

    // Responses stay instance-local until they produce streams. In particular,
    // a second failed response must not displace a working script.
    func confirm(_ entry: Entry, prepared: String? = nil) {
        guard !Task.isCancelled, !entry.source.isEmpty else { return }
        current = (entry, prepared?.isEmpty == false ? prepared : nil)
    }

    func invalidate(_ entry: Entry) {
        // A different request may already have refreshed this same URL.
        if current?.entry == entry { current = nil }
    }
}
