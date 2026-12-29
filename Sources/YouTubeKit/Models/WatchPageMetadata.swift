import Foundation

/// A local preview for a playable, recorded video. Contains no media URLs.
@available(iOS 13.0, watchOS 6.0, tvOS 13.0, macOS 10.15, *)
public struct WatchPageMetadata: Sendable {
    public let title: String?
    private let audio: [Audio]

    private struct Audio: Sendable {
        let codec: AudioCodec
        let fileExtension: FileExtension
        let duration: TimeInterval?
    }

    private struct Response: Decodable {
        let playabilityStatus: Extraction.InitialPlayerResponse.PlayabilityStatus
        let videoDetails: Details
        let streamingData: InnerTube.StreamingData?

        struct Details: Decodable {
            let videoId: String
            let title: String?
            let isLive: Bool?
            let isLiveContent: Bool?
        }
    }

    init?(html: String, videoID: String) {
        guard !videoID.isEmpty,
              let page = try? Extraction.initialPlayerResponse(Response.self, watchHTML: html),
              page.videoDetails.videoId == videoID,
              page.playabilityStatus.status == .ok,
              page.playabilityStatus.liveStreamability == nil,
              page.videoDetails.isLive != true, page.videoDetails.isLiveContent != true else { return nil }

        title = page.videoDetails.title
        let formats = (page.streamingData?.adaptiveFormats ?? []).filter { $0.mimeType.hasPrefix("audio/") }
        audio = Extraction.filterOutDubbedAudio(streamManifest: formats).compactMap { format in
            guard format.drmFamilies?.isEmpty != false,
                  let (type, codecs) = try? Extraction.mimeTypeCodec(format.mimeType),
                  codecs.count == 1, let codec = codecs.first else { return nil }
            return Audio(codec: AudioCodec(rawValue: codec), fileExtension: FileExtension(mimeType: type),
                         duration: format.approximateDuration)
        }
    }

    /// Seconds, including fractions. If matching tracks disagree or lack timing,
    /// let the caller check the selected stream instead of guessing a trim limit.
    public func audioDuration(matching accepts: (AudioCodec, FileExtension) -> Bool) -> TimeInterval? {
        let matches = audio.filter { accepts($0.codec, $0.fileExtension) }
        guard let seconds = matches.first?.duration,
              matches.allSatisfy({ $0.duration == seconds }) else { return nil }
        return seconds
    }
}
