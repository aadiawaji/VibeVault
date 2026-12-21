import Foundation
import SwiftData

/// Where a saved sound came from.
enum TrackSource: String, Codable, CaseIterable {
    case savedVideo      // a video picked from Photos (e.g. TikTok "Save video")
    case audioFile       // an audio file from Files / share sheet
    case videoFile       // a video file from Files / share sheet
    case tiktokLink      // retrieved from a pasted TikTok link
    case recovered       // re-added from an orphaned file on disk

    var label: String {
        switch self {
        case .savedVideo: return "Saved video"
        case .audioFile: return "Audio file"
        case .videoFile: return "Video file"
        case .tiktokLink: return "TikTok link"
        case .recovered: return "Recovered"
        }
    }

    var symbol: String {
        switch self {
        case .savedVideo: return "photo.on.rectangle"
        case .audioFile: return "waveform"
        case .videoFile: return "film"
        case .tiktokLink: return "link"
        case .recovered: return "arrow.counterclockwise"
        }
    }
}

/// A saved sound. The audio itself lives on disk in `FileStore.audioDirectory`;
/// only file *names* are stored, because the app container path changes between installs.
@Model
final class Track {
    @Attribute(.unique) var id: UUID = UUID()
    var title: String = ""
    var creator: String = ""
    var audioFileName: String = ""
    var artworkFileName: String?
    /// Full length of the audio file, in seconds.
    var duration: Double = 0
    /// Non-destructive trim: playback starts here...
    var trimStart: Double = 0
    /// ...and stops here (nil = play to the end).
    var trimEnd: Double?
    var dateAdded: Date = Date()
    var lastPlayedAt: Date?
    var playCount: Int = 0
    var isFavorite: Bool = false
    var favoritedAt: Date?
    var sourceRaw: String = TrackSource.audioFile.rawValue
    var sourceURLString: String?

    init(
        id: UUID = UUID(),
        title: String,
        creator: String = "",
        audioFileName: String,
        artworkFileName: String? = nil,
        duration: Double,
        source: TrackSource,
        sourceURL: String? = nil
    ) {
        self.id = id
        self.title = title
        self.creator = creator
        self.audioFileName = audioFileName
        self.artworkFileName = artworkFileName
        self.duration = duration
        self.sourceRaw = source.rawValue
        self.sourceURLString = sourceURL
        self.dateAdded = Date()
    }

    var source: TrackSource {
        get { TrackSource(rawValue: sourceRaw) ?? .audioFile }
        set { sourceRaw = newValue.rawValue }
    }

    var audioURL: URL { FileStore.audioURL(for: audioFileName) }

    var artworkURL: URL? { artworkFileName.map(FileStore.artworkURL(for:)) }

    var fileExists: Bool { FileManager.default.fileExists(atPath: audioURL.path) }

    /// The end point playback actually uses.
    var effectiveEnd: Double {
        guard let trimEnd, trimEnd > trimStart else { return duration }
        return min(trimEnd, duration > 0 ? duration : trimEnd)
    }

    /// Length after trimming.
    var playableDuration: Double { max(0, effectiveEnd - trimStart) }

    var isTrimmed: Bool { trimStart > 0.05 || (trimEnd != nil && effectiveEnd < duration - 0.05) }

    var displayCreator: String { creator.isEmpty ? "Unknown creator" : creator }

    var sourceURL: URL? { sourceURLString.flatMap(URL.init(string:)) }
}
