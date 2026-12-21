import AVFoundation
import CoreVideo

/// Finds the end card TikTok adds to saved videos (the TikTok logo and @username on a
/// dark navy background, with the "boop" jingle) so the audio can stop right before it.
///
/// The card is 3–4 seconds long and its sound starts on the card's first frame, while
/// the song itself has already faded out. So the cut point is simply where the card
/// begins. It's found from the picture, not the sound: the navy background (about
/// RGB 12, 15, 24) is distinct from pure black, so videos that are black themselves,
/// such as lyric or audio edits, aren't mistaken for the card.
enum OutroDetector {
    /// How far back from the end to look.
    static let searchWindow: Double = 8
    /// The card must cover at least this much of the end...
    static let minCardLength: Double = 1.5
    /// ...and at most this much, or it's probably the video itself.
    static let maxCardLength: Double = 6.5
    /// Cut slightly before the first card frame so none of the jingle's attack is kept.
    static let safetyMargin: Double = 0.05

    /// Where the end card starts (the point to stop playback), or nil if there is none.
    static func outroStart(in asset: AVAsset) async -> Double? {
        guard let track = try? await asset.loadTracks(withMediaType: .video).first,
              let duration = try? await asset.load(.duration).seconds,
              duration.isFinite, duration > minCardLength + 1 else { return nil }
        guard let samples = try? await frameSamples(of: asset, track: track, duration: duration),
              !samples.isEmpty else { return nil }
        return cutPoint(samples: samples, videoEnd: duration)
    }

    // MARK: Decision

    struct FrameSample: Equatable {
        let time: Double
        let isEndCard: Bool
    }

    /// Given frames from the end of a video (in any order), returns where to cut:
    /// the start of the run of end-card frames that finishes the video.
    static func cutPoint(samples: [FrameSample], videoEnd: Double) -> Double? {
        let sorted = samples.sorted { $0.time < $1.time }
        guard let last = sorted.last, last.isEndCard, videoEnd - last.time < 0.5 else { return nil }

        var firstCardIndex = sorted.count - 1
        while firstCardIndex > 0 && sorted[firstCardIndex - 1].isEndCard {
            firstCardIndex -= 1
        }
        // If every frame looked is card-like, there is no visible switch to the card: don't guess.
        guard firstCardIndex > 0 else { return nil }

        let cardStart = sorted[firstCardIndex].time
        let cardLength = videoEnd - cardStart
        guard cardLength >= minCardLength, cardLength <= maxCardLength else { return nil }
        return max(0, cardStart - safetyMargin)
    }

    /// TikTok's end-card navy, allowing for compression and colour-conversion drift.
    /// Pure black (content) fails the red/green floor; other dark colours fail the blue tint.
    static func isEndCardColor(red r: Int, green g: Int, blue b: Int) -> Bool {
        (3...26).contains(r) && (5...28).contains(g) && (13...38).contains(b)
            && b - r >= 5 && b - g >= 3
    }

    /// A frame is the card when nearly all of its outer border is the card navy.
    /// (The logo and username sit in the middle, so the border is plain background.)
    /// Checking all four edges works whatever the video's rotation.
    static let requiredBorderFraction = 0.9

    // MARK: Frame reading

    private static func frameSamples(of asset: AVAsset, track: AVAssetTrack, duration: Double) async throws -> [FrameSample] {
        let reader = try AVAssetReader(asset: asset)
        let start = max(0, duration - searchWindow)
        reader.timeRange = CMTimeRange(
            start: CMTime(seconds: start, preferredTimescale: 600),
            end: CMTime(seconds: duration, preferredTimescale: 600)
        )
        let output = AVAssetReaderTrackOutput(track: track, outputSettings: [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA
        ])
        guard reader.canAdd(output) else { return [] }
        reader.add(output)
        guard reader.startReading() else { return [] }
        defer { reader.cancelReading() }

        var samples: [FrameSample] = []
        while let buffer = output.copyNextSampleBuffer() {
            guard let pixels = CMSampleBufferGetImageBuffer(buffer) else { continue }
            let time = CMSampleBufferGetPresentationTimeStamp(buffer).seconds
            guard time.isFinite else { continue }
            samples.append(FrameSample(time: time, isEndCard: isEndCardFrame(pixels)))
        }
        return samples
    }

    private static func isEndCardFrame(_ pixels: CVPixelBuffer) -> Bool {
        CVPixelBufferLockBaseAddress(pixels, .readOnly)
        defer { CVPixelBufferUnlockBaseAddress(pixels, .readOnly) }
        guard let base = CVPixelBufferGetBaseAddress(pixels) else { return false }

        let width = CVPixelBufferGetWidth(pixels)
        let height = CVPixelBufferGetHeight(pixels)
        let rowBytes = CVPixelBufferGetBytesPerRow(pixels)
        guard width >= 16, height >= 16 else { return false }
        let bytes = base.assumingMemoryBound(to: UInt8.self)

        // Outer ring: 12% of each side.
        let bandX = max(1, width * 12 / 100)
        let bandY = max(1, height * 12 / 100)
        let step = max(2, min(width, height) / 48)

        var matched = 0
        var total = 0
        var y = 0
        while y < height {
            let inBandY = y < bandY || y >= height - bandY
            var x = 0
            while x < width {
                if inBandY || x < bandX || x >= width - bandX {
                    let p = bytes + y * rowBytes + x * 4   // BGRA
                    if isEndCardColor(red: Int(p[2]), green: Int(p[1]), blue: Int(p[0])) { matched += 1 }
                    total += 1
                }
                x += step
            }
            y += step
        }
        return total > 0 && Double(matched) / Double(total) >= requiredBorderFraction
    }
}
