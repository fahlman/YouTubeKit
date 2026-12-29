import XCTest
@testable import YouTubeKit

@available(iOS 13.0, watchOS 6.0, tvOS 13.0, macOS 10.15, *)
final class PlayerScriptCacheTests: XCTestCase {
    private func confirm(_ source: String, for url: URL, in cache: PlayerScriptCache) async -> PlayerScriptCache.Entry {
        let entry = PlayerScriptCache.Entry(url: url, data: Data(source.utf8))
        await cache.confirm(entry)
        return entry
    }

    func testLateInvalidationCannotEvictNewerEntryAtSameURL() async throws {
        let cache = PlayerScriptCache()
        let url = try XCTUnwrap(URL(string: "https://example.com/player"))
        let older = await confirm("old", for: url, in: cache)
        let newer = await confirm("new", for: url, in: cache)
        await cache.invalidate(older)
        let kept = await cache.entry(for: url)
        XCTAssertEqual(kept, newer)
        await cache.invalidate(newer)
        let removed = await cache.entry(for: url)
        XCTAssertNil(removed)
    }

    func testInvalidatingDuplicateContentRemovesBothCopies() async throws {
        let cache = PlayerScriptCache()
        let url = try XCTUnwrap(URL(string: "https://example.com/player"))
        let first = await confirm("same", for: url, in: cache)
        _ = await confirm("same", for: url, in: cache)
        await cache.invalidate(first)
        let remaining = await cache.entry(for: url)
        XCTAssertNil(remaining)
    }

    func testRetryReusesConcurrentRefreshWithoutNetwork() async throws {
        let cache = PlayerScriptCache()
        let url = try XCTUnwrap(URL(string: "https://example.com/player"))
        let failed = await confirm("old", for: url, in: cache)
        let refreshed = await confirm("fresh", for: url, in: cache)

        let result = try await cache.load(for: url, replacing: failed) {
            throw URLError(.notConnectedToInternet)
        }
        XCTAssertEqual(result, refreshed)
    }

    func testRetryFetchesWhenIdenticalContentsWereStoredAgain() async throws {
        let cache = PlayerScriptCache()
        let url = try XCTUnwrap(URL(string: "https://example.com/player"))
        let failed = await confirm("old", for: url, in: cache)
        _ = await confirm("old", for: url, in: cache)

        let result = try await cache.load(for: url, replacing: failed) { Data("new".utf8) }
        XCTAssertEqual(result.source, "new")
        await cache.confirm(result)
        let cached = await cache.entry(for: url)
        XCTAssertEqual(cached, result)
    }

    func testRetryIgnoresASecondUnconfirmedResponse() async throws {
        let cache = PlayerScriptCache()
        let url = try XCTUnwrap(URL(string: "https://example.com/player"))
        let first = try await cache.load(for: url, replacing: nil) { Data("bad".utf8) }
        let second = try await cache.load(for: url, replacing: nil) { Data("<html>error</html>".utf8) }
        XCTAssertNotEqual(first, second)
        let retry = try await cache.load(for: url, replacing: first) { Data("recovered".utf8) }
        XCTAssertEqual(retry.source, "recovered")
        await cache.confirm(retry)
        let next = try await cache.load(for: url, replacing: second) { throw URLError(.timedOut) }
        XCTAssertEqual(next, retry)
    }

    func testRetryCannotReuseARefreshForAnotherURL() async throws {
        let cache = PlayerScriptCache()
        let url = try XCTUnwrap(URL(string: "https://example.com/player"))
        let failed = await confirm("old", for: url, in: cache)
        _ = await confirm("other", for: url.appendingPathComponent("other"), in: cache)

        let result = try await cache.load(for: url, replacing: failed) { Data("new".utf8) }
        XCTAssertEqual(result.url, url)
        XCTAssertEqual(result.source, "new")
    }

    func testUnusableResponseLeavesTheLastValidEntryAlone() async throws {
        let cache = PlayerScriptCache()
        let url = try XCTUnwrap(URL(string: "https://example.com/player"))
        let original = await confirm("existing", for: url, in: cache)
        for data in [Data(), Data([0xff])] {
            let result = PlayerScriptCache.Entry(url: url, data: data)
            await cache.confirm(result)
            XCTAssertEqual(result.source, "")
            let kept = await cache.entry(for: url)
            XCTAssertEqual(kept, original)
        }
    }

    func testConcurrentReadersNeverSeeAnotherURLsSource() async throws {
        let cache = PlayerScriptCache()
        let root = try XCTUnwrap(URL(string: "https://example.com/"))
        await withTaskGroup(of: Bool.self) { group in
            for index in 0..<64 {
                group.addTask {
                    let url = root.appendingPathComponent(String(index))
                    let entry = PlayerScriptCache.Entry(url: url, data: Data(String(index).utf8))
                    await cache.confirm(entry)
                    let read = await cache.entry(for: url)
                    await cache.invalidate(entry)
                    return read == nil || read == entry
                }
            }
            for await valid in group { XCTAssertTrue(valid) }
        }
    }

    func testReusesPreparedTextOnlyForSameURLAndBytes() async throws {
        let cache = PlayerScriptCache()
        let url = try XCTUnwrap(URL(string: "https://example.com/player"))
        let entry = PlayerScriptCache.Entry(url: url, data: Data("é".utf8))
        var inputs = [PlayerProgram]()
        func lookup(_ source: PlayerScriptCache.Entry) async throws {
            let streams = try await cache.process(source) { program in
                inputs.append(program)
                return ([1], "prepared")
            }
            XCTAssertEqual(streams, [1])
        }

        try await lookup(entry)
        let hit = try await cache.load(for: url, replacing: nil) { throw URLError(.notConnectedToInternet) }
        try await lookup(hit)
        // Canonically equivalent Swift strings may have different JavaScript code units.
        try await lookup(.init(url: url, data: Data("e\u{301}".utf8)))
        try await lookup(.init(url: url.appendingPathComponent("other"), data: Data("e\u{301}".utf8)))
        try await lookup(entry)
        XCTAssertEqual(inputs, [.source("é"), .prepared("prepared"), .source("e\u{301}"),
                                .source("e\u{301}"), .source("é")])
    }

    func testEmptyResultsAndMissingPreparationDoNotPoisonCache() async throws {
        let cache = PlayerScriptCache()
        let url = try XCTUnwrap(URL(string: "https://example.com/player"))
        let entry = PlayerScriptCache.Entry(url: url, data: Data("input".utf8))
        let _: [Int] = try await cache.process(entry) { _ in ([], "unused") }
        let cached = await cache.entry(for: url)
        XCTAssertNil(cached)
        for text in [nil, "", "usable"] as [String?] {
            let _: [Int] = try await cache.process(entry) { program in
                XCTAssertEqual(program, .source("input"))
                return ([1], text)
            }
        }
        let _: [Int] = try await cache.process(entry) { program in
            XCTAssertEqual(program, .prepared("usable"))
            return ([1], nil)
        }
    }

    func testBadPreparationRetriesWithSourceAndRetainsOnlyReplacement() async throws {
        for throwsError in [false, true] {
            let cache = PlayerScriptCache()
            let url = try XCTUnwrap(URL(string: "https://example.com/player"))
            let entry = PlayerScriptCache.Entry(url: url, data: Data("input".utf8))
            await cache.confirm(entry, prepared: "bad")
            var inputs = [PlayerProgram]()
            for _ in 0..<2 {
                let results: [Int] = try await cache.process(entry) { program in
                    inputs.append(program)
                    if program == .prepared("bad") {
                        if throwsError { throw URLError(.cannotDecodeContentData) }
                        return ([], nil)
                    }
                    return ([7], "good")
                }
                XCTAssertEqual(results, [7])
            }
            XCTAssertEqual(inputs, [.prepared("bad"), .source("input"), .prepared("good")])
            let refreshed = try await cache.load(for: url, replacing: entry) { Data("input".utf8) }
            let _: [Int] = try await cache.process(refreshed) { program in
                XCTAssertEqual(program, .source("input"))
                return ([1], nil)
            }
        }
    }

    func testCancellationDoesNotRetryOrDiscardPreparedText() async throws {
        let cache = PlayerScriptCache()
        let url = try XCTUnwrap(URL(string: "https://example.com/player"))
        let entry = PlayerScriptCache.Entry(url: url, data: Data("input".utf8))
        await cache.confirm(entry, prepared: "good")
        do {
            let _: [Int] = try await cache.process(entry) { program in
                XCTAssertEqual(program, .prepared("good"))
                throw CancellationError()
            }
            XCTFail("Expected cancellation")
        } catch is CancellationError {}
        let _: [Int] = try await cache.process(entry) { program in
            XCTAssertEqual(program, .prepared("good"))
            return ([1], nil)
        }
    }

    func testCancellationDuringPreparationDoesNotPublish() async throws {
        let cache = PlayerScriptCache()
        let url = try XCTUnwrap(URL(string: "https://example.com/player"))
        let entry = PlayerScriptCache.Entry(url: url, data: Data("input".utf8))
        let task = Task {
            try await cache.process(entry) { _ in
                withUnsafeCurrentTask { $0?.cancel() }
                return ([1], "cancelled")
            }
        }
        do {
            _ = try await task.value
            XCTFail("Expected cancellation")
        } catch is CancellationError {}
        let cached = await cache.entry(for: url)
        XCTAssertNil(cached)
    }
}
