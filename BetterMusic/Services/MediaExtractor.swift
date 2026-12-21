import AVFoundation
import UIKit

/// Errors shown to the user, in plain language.
enum ImportError: LocalizedError, Equatable {
    case noAudioTrack
    case unreadable
    case exportFailed(String?)
    case emptyAudio
    case photoUnavailable
    case photoLoadFailed(String?)
    case fileAccessDenied
    case linkFailed(String)
    case cancelled

    var errorDescription: String? {
        switch self {
        case .noAudioTrack:
            return "This video has no sound."
        case .unreadable:
            return "This file isn't a supported audio or video format."
        case .exportFailed(let detail):
            return "Couldn't extract the audio" + (detail.map { " (\($0))" } ?? ".")
        case .emptyAudio:
            return "The extracted audio was empty, so nothing was saved."
        case .photoUnavailable:
            return "That item couldn't be read as a video."
        case .photoLoadFailed:
            return "Couldn't load this video from Photos. If it's stored in iCloud, check your connection and tap Retry."
        case .fileAccessDenied:
            return "BetterMusic wasn't given access to that file. Try choosing it again."
        case .linkFailed(let reason):
            return reason
        case .cancelled:
            return "Import cancelled."
        }
    }
}

/// Audio pulled out of a file, waiting in the work folder to be saved.
struct ExtractedAudio {
    let fileURL: URL
    let fileExtension: String
    let duration: Double
    let artwork: UIImage?
    let title: String?
    let artist: String?
    let hadVideo: Bool
    /// Where TikTok's end card (logo + "boop") starts, if the video has one.
    let outroStart: Double?
}

/// Pulls the exact audio out of videos and audio files, entirely on the iPhone.
enum MediaExtractor {
    /// Audio formats AVPlayer plays as-is. These are copied byte for byte, never re-encoded.
    static let passthroughAudioExtensions: Set<String> = ["m4a", "mp3", "aac", "wav", "aif", "aiff", "caf", "flac", "m4b"]

    static func extract(from source: URL) async throws -> ExtractedAudio {
        let asset = AVURLAsset(url: source, options: [AVURLAssetPreferPreciseDurationAndTimingKey: true])

        let durationTime: CMTime
        do {
            durationTime = try await asset.load(.duration)
        } catch {
            throw ImportError.unreadable
        }

        let audioTracks = (try? await asset.loadTracks(withMediaType: .audio)) ?? []
        guard let audioTrack = audioTracks.first else { throw ImportError.noAudioTrack }
        let videoTracks = (try? await asset.loadTracks(withMediaType: .video)) ?? []
        let hasVideo = !videoTracks.isEmpty

        let meta = await readMetadata(asset)
        let ext = source.pathExtension.lowercased()

        let outputURL: URL
        let outputExt: String

        if !hasVideo && passthroughAudioExtensions.contains(ext) {
            // Already an audio file: keep the original bytes.
            outputExt = ext
            outputURL = FileStore.newWorkURL(extension: ext)
            do {
                try FileManager.default.copyItem(at: source, to: outputURL)
            } catch {
                throw ImportError.exportFailed(error.localizedDescription)
            }
        } else {
            outputExt = "m4a"
            outputURL = FileStore.newWorkURL(extension: "m4a")
            try await exportAudioOnly(from: audioTrack, to: outputURL)
        }

        // Check the result really plays before reporting success.
        let verified = AVURLAsset(url: outputURL)
        let verifiedDuration = (try? await verified.load(.duration).seconds) ?? 0
        let verifiedAudio = (try? await verified.loadTracks(withMediaType: .audio)) ?? []
        guard verifiedDuration.isFinite, verifiedDuration > 0.1, !verifiedAudio.isEmpty else {
            try? FileManager.default.removeItem(at: outputURL)
            throw ImportError.emptyAudio
        }

        // Find TikTok's end card so the import can stop the audio before its jingle.
        var outroStart: Double?
        if hasVideo, let start = await OutroDetector.outroStart(in: asset),
           start > 1, start < verifiedDuration - 0.5 {
            outroStart = start
        }

        var artwork = meta.artwork
        if artwork == nil && hasVideo {
            artwork = await frame(from: asset, duration: durationTime.seconds)
        }

        return ExtractedAudio(
            fileURL: outputURL,
            fileExtension: outputExt,
            duration: verifiedDuration,
            artwork: artwork,
            title: meta.title,
            artist: meta.artist,
            hadVideo: hasVideo,
            outroStart: outroStart
        )
    }

    // MARK: Export

    /// Builds an audio-only composition and writes it to .m4a. It first tries
    /// passthrough (no re-encoding, so the bytes are identical; TikTok videos use
    /// AAC) and falls back to high-quality AAC encoding.
    private static func exportAudioOnly(from track: AVAssetTrack, to url: URL) async throws {
        let composition = AVMutableComposition()
        guard let compositionTrack = composition.addMutableTrack(
            withMediaType: .audio, preferredTrackID: kCMPersistentTrackID_Invalid) else {
            throw ImportError.exportFailed(nil)
        }
        do {
            let range = try await track.load(.timeRange)
            try compositionTrack.insertTimeRange(range, of: track, at: .zero)
        } catch {
            throw ImportError.exportFailed(error.localizedDescription)
        }

        do {
            try await export(composition, preset: AVAssetExportPresetPassthrough, to: url)
            return
        } catch {
            try? FileManager.default.removeItem(at: url)
        }
        try await export(composition, preset: AVAssetExportPresetAppleM4A, to: url)
    }

    private static func export(_ asset: AVAsset, preset: String, to url: URL) async throws {
        guard let session = AVAssetExportSession(asset: asset, presetName: preset) else {
            throw ImportError.exportFailed(nil)
        }
        session.outputURL = url
        session.outputFileType = .m4a
        session.shouldOptimizeForNetworkUse = false

        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            session.exportAsynchronously {
                continuation.resume()
            }
        }

        switch session.status {
        case .completed:
            return
        case .cancelled:
            throw ImportError.cancelled
        default:
            throw ImportError.exportFailed(session.error?.localizedDescription)
        }
    }

    // MARK: Metadata & artwork

    private struct Metadata {
        var title: String?
        var artist: String?
        var artwork: UIImage?
    }

    private static func readMetadata(_ asset: AVAsset) async -> Metadata {
        var result = Metadata()
        guard let items = try? await asset.load(.commonMetadata) else { return result }

        if let item = AVMetadataItem.metadataItems(from: items, filteredByIdentifier: .commonIdentifierTitle).first,
           let value = try? await item.load(.stringValue) {
            let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmed.isEmpty { result.title = trimmed }
        }
        if let item = AVMetadataItem.metadataItems(from: items, filteredByIdentifier: .commonIdentifierArtist).first,
           let value = try? await item.load(.stringValue) {
            let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmed.isEmpty { result.artist = trimmed }
        }
        if let item = AVMetadataItem.metadataItems(from: items, filteredByIdentifier: .commonIdentifierArtwork).first,
           let data = try? await item.load(.dataValue),
           let image = UIImage(data: data) {
            result.artwork = image
        }
        return result
    }

    /// A frame from early in the video (TikToks often open on a black frame,
    /// so use ~1s in) to serve as the cover.
    private static func frame(from asset: AVAsset, duration: Double) async -> UIImage? {
        let generator = AVAssetImageGenerator(asset: asset)
        generator.appliesPreferredTrackTransform = true
        generator.maximumSize = CGSize(width: 1200, height: 1200)
        generator.requestedTimeToleranceBefore = CMTime(seconds: 0.5, preferredTimescale: 600)
        generator.requestedTimeToleranceAfter = CMTime(seconds: 0.5, preferredTimescale: 600)
        let seconds = duration.isFinite && duration > 0 ? min(1.0, duration * 0.3) : 0
        do {
            let (cgImage, _) = try await generator.image(at: CMTime(seconds: seconds, preferredTimescale: 600))
            return UIImage(cgImage: cgImage)
        } catch {
            return nil
        }
    }
}
