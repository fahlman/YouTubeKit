import XCTest
@testable import YouTubeKit

@available(iOS 13.0, watchOS 6.0, tvOS 13.0, macOS 10.15, *)
final class WatchPageExtractionTests: XCTestCase {
    private let id = "example1234"
    private let aac = #"{"itag":140,"mimeType":"audio/mp4; codecs=\"mp4a.40.2\"","approxDurationMs":"65625"}"#

    private func page(_ formats: [String], status: String = "OK", live: Bool = false) -> String {
        #"""
        var ytInitialPlayerResponse = {
            "playabilityStatus":{"status":"\#(status)"},
            "videoDetails":{"videoId":"\#(id)","title":"A } title","lengthSeconds":"66","isLive":\#(live)},
            "streamingData":{"adaptiveFormats":[\#(formats.joined(separator: ","))]}
        };
        """#
    }

    private func duration(_ html: String) -> TimeInterval? {
        WatchPageMetadata(html: html, videoID: id)?.audioDuration { codec, ext in
            guard case .mp4a = codec else { return false }
            return ext == .m4a
        }
    }

    func testFractionalPreviewNeedsNoPlayerScriptOrMediaURL() {
        let webm = #"{"itag":251,"mimeType":"audio/webm; codecs=\"opus\"","approxDurationMs":"65999"}"#
        let video = #"{"itag":137,"mimeType":"video/mp4; codecs=\"avc1\"","approxDurationMs":"66000"}"#
        let html = page([video, webm, aac])
        XCTAssertEqual(WatchPageMetadata(html: html, videoID: id)?.title, "A } title")
        XCTAssertEqual(duration(html), 65.625)
        XCTAssertNil(duration(page([video, webm])))
    }

    func testMatchingTracksMustAgreeAndHaveUsableTiming() {
        let other = aac.replacingOccurrences(of: "140", with: "141")
        XCTAssertEqual(duration(page([aac, other])), 65.625)
        for value in ["65999", "0", "-1", "nan", "9223372036854775808"] {
            XCTAssertNil(duration(page([aac, other.replacingOccurrences(of: "65625", with: value)])))
        }
        let missing = #"{"itag":141,"mimeType":"audio/mp4; codecs=\"mp4a.40.2\""}"#
        XCTAssertNil(duration(page([aac, missing])))
        XCTAssertNil(duration(page([])))
    }

    func testRestrictedLiveMismatchedOrMissingPagesHaveNoPreview() {
        XCTAssertNil(WatchPageMetadata(html: page([aac]), videoID: "differentID"))
        XCTAssertNil(duration(page([aac], status: "LOGIN_REQUIRED")))
        XCTAssertNil(duration(page([aac], status: "UNPLAYABLE")))
        XCTAssertNil(duration(page([aac], live: true)))
        XCTAssertNil(duration("var ytInitialPlayerResponse = {"))
        XCTAssertNil(duration("<html></html>"))
    }

    func testIgnoresDubbedAndProtectedAudio() {
        let dubbed = aac.replacingOccurrences(of: "{", with: #"{"url":"https://example.com/?xtags=acont%3Ddubbed","#)
        let protected = aac.replacingOccurrences(of: "{", with: #"{"drmFamilies":["WIDEVINE"],"#)
        XCTAssertNil(duration(page([dubbed, protected])))
    }

    func testMalformedMediaDoesNotChangeAvailability() throws {
        let html = page([#"{"itag":false}"#])
        XCTAssertNil(duration(html))
        XCTAssertEqual(try Extraction.playabilityStatus(watchHTML: html).0, .ok)
    }
}
