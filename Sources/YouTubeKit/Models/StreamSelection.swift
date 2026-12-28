import Foundation

@available(iOS 13.0, watchOS 6.0, tvOS 13.0, macOS 10.15, *)
enum StreamSelection {
    case all
    case audioOnly(@Sendable (Stream) -> Bool)

    func includes(_ format: InnerTube.StreamingData.Format) -> Bool {
        switch self {
        case .all: return true
        case .audioOnly: return format.mimeType.hasPrefix("audio/")
        }
    }

    func select(_ streams: [Stream]) -> [Stream] {
        switch self {
        case .all: return streams
        case .audioOnly(let accepts): return streams.filterAudioOnly().filter(accepts)
        }
    }

    private func needsAdditionalResponse(_ streams: [Stream]) -> Bool {
        switch self {
        case .all: return !streams.contains(where: \.includesVideoAndAudioTrack)
        case .audioOnly: return streams.isEmpty
        }
    }

    func localStreams(
        from responses: [InnerTube.VideoInfo],
        resolve: ([InnerTube.StreamingData.Format], InnerTube.VideoInfo) async throws -> [Stream],
        additional: () async throws -> InnerTube.VideoInfo
    ) async throws -> [Stream] {
        var streams = [Stream]()
        var seen = Set<Int>()

        func collect(_ response: InnerTube.VideoInfo) async throws {
            try Task.checkCancellation()
            guard let data = response.streamingData else { return }
            let formats = Extraction.applyDescrambler(streamData: data, selection: self)
            if case .audioOnly = self, formats.isEmpty { return }

            // A rejected track must not hide a usable one with the same itag from another client.
            let candidates = try await resolve(formats, response)
            for stream in select(candidates) where seen.insert(stream.itag.itag).inserted {
                streams.append(stream)
            }
        }

        for response in responses {
            try await collect(response)
        }

        try Task.checkCancellation()
        if needsAdditionalResponse(streams) {
            // The extra request is best effort. Errors resolving a returned stream still matter.
            let fallback: InnerTube.VideoInfo?
            do {
                fallback = try await additional()
            } catch is CancellationError {
                throw CancellationError()
            } catch {
                fallback = nil
            }
            if let fallback { try await collect(fallback) }
        }
        try Task.checkCancellation()
        return streams
    }
}
