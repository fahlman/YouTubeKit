import XCTest
@testable import YouTubeKit

@available(iOS 13.0, watchOS 6.0, tvOS 13.0, macOS 10.15, *)
final class AudioOnlyTests: XCTestCase {
    private let audio = StreamSelection.audioOnly { _ in true }
    private let aac = StreamSelection.audioOnly { stream in
        if case .mp4a? = stream.audioCodec { return stream.fileExtension == .m4a }
        return false
    }

    private func response(_ formats: String) throws -> InnerTube.VideoInfo {
        let json = #"{"streamingData":{\#(formats)}}"#
        return try JSONDecoder().decode(InnerTube.VideoInfo.self, from: Data(json.utf8))
    }

    private func mixed() throws -> InnerTube.VideoInfo {
        try response(#"""
        "formats": [
            {"itag":18,"url":"https://example.org/both","mimeType":"video/mp4; codecs=\"avc1.42, mp4a.40.2\""}
        ],
        "adaptiveFormats": [
            {"itag":137,"url":"https://example.org/video","mimeType":"video/mp4; codecs=\"avc1.42\""},
            {"itag":140,"url":"https://example.org/blocked","mimeType":"audio/mp4; codecs=\"mp4a.40.2\"","drmFamilies":["WIDEVINE"]},
            {"itag":140,"url":"https://example.org/audio","mimeType":"audio/mp4; codecs=\"mp4a.40.2\"","approxDurationMs":"65432"},
            {"itag":251,"url":"https://example.org/webm","mimeType":"audio/webm; codecs=\"opus\""}
        ]
        """#)
    }

    // The fixtures already have final URLs. No live requests or player script are needed.
    private func resolved(_ formats: [InnerTube.StreamingData.Format], _ info: InnerTube.VideoInfo) throws -> [YouTubeKit.Stream] {
        try formats.map { try YouTubeKit.Stream(format: $0, availableAt: info.streamsAvailableAt) }
    }

    func testSkipsVideoBeforeResolutionAndAvoidsExtraRequest() async throws {
        let video = try response(#""formats":[{"itag":18,"mimeType":"video/mp4"}]"#)
        let info = try mixed()
        var batches = [[Int]]()
        let result = try await audio.localStreams(from: [video, info], resolve: { formats, response in
            batches.append(formats.map(\.itag))
            return try self.resolved(formats, response)
        }, additional: {
            XCTFail("Audio is already available")
            return info
        })
        XCTAssertEqual(batches, [[140, 251]])
        XCTAssertEqual(result.map(\.itag.itag), [140, 251])
        XCTAssertEqual(result.first?.url.lastPathComponent, "audio")
        XCTAssertEqual(result.first?.approximateDuration, 65.432)
        XCTAssertEqual(result.first?.availableAt, info.streamsAvailableAt)
    }

    func testAACInFormatsSkipsFallbackEvenWithoutCombinedVideo() async throws {
        let first = try response(#""formats":[{"itag":140,"url":"https://example.org/first","mimeType":"audio/mp4; codecs=\"mp4a.40.2\""}]"#)
        let second = try response(#""adaptiveFormats":[{"itag":140,"url":"https://example.org/second","mimeType":"audio/mp4; codecs=\"mp4a.40.2\""}]"#)
        let result = try await aac.localStreams(from: [first, second], resolve: resolved) {
            XCTFail("No video fallback for an audio query")
            return second
        }
        XCTAssertEqual(result.map(\.url.lastPathComponent), ["first"])
    }

    func testIncompatibleAudioStillAllowsAnotherResponse() async throws {
        let webm = try response(#""adaptiveFormats":[{"itag":251,"url":"https://example.org/webm","mimeType":"audio/webm; codecs=\"opus\""}]"#)
        var requests = 0
        let result = try await aac.localStreams(from: [webm], resolve: resolved) {
            requests += 1
            return try self.mixed()
        }
        XCTAssertEqual(requests, 1)
        XCTAssertEqual(result.map(\.itag.itag), [140])
    }

    func testFullQueryStillLooksForCombinedVideo() async throws {
        let first = try response(#""adaptiveFormats":[{"itag":140,"url":"https://example.org/first","mimeType":"audio/mp4; codecs=\"mp4a.40.2\""}]"#)
        let all = try await StreamSelection.all.localStreams(from: [first], resolve: resolved) {
            try self.mixed()
        }
        XCTAssertEqual(all.map(\.itag.itag), [140, 18, 137, 251])
        XCTAssertEqual(all.first?.url.lastPathComponent, "first")
        XCTAssertEqual(audio.select(all).map(\.itag.itag), [140, 251])
        XCTAssertEqual(aac.select(all).map(\.itag.itag), [140])
    }

    func testFullQueryKeepsCombinedVideoAndAvoidsRedundantFallback() async throws {
        let info = try mixed()
        let result = try await StreamSelection.all.localStreams(from: [info], resolve: resolved) {
            XCTFail("Combined video is already available")
            return info
        }
        XCTAssertEqual(result.map(\.itag.itag), [18, 137, 140, 251])
    }

    func testExtraRequestIsOptionalButCancellationPropagates() async throws {
        let empty = try await audio.localStreams(from: [], resolve: resolved) {
            throw URLError(.notConnectedToInternet)
        }
        XCTAssertTrue(empty.isEmpty)
        do {
            _ = try await audio.localStreams(from: [], resolve: resolved) {
                throw CancellationError()
            }
            XCTFail("Expected cancellation")
        } catch is CancellationError {}
    }
}
