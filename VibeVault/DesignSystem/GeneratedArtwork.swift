import SwiftUI
import UIKit

/// Generated artwork for sounds without a cover. Every sound gets its own
/// stable gradient and waveform, based on its ID.
enum GeneratedArtwork {
    struct Palette {
        let top: UIColor
        let bottom: UIColor
        let bars: [CGFloat]
    }

    /// Violet, indigo, magenta and blue hues that suit the app's theme.
    private static let hues: [CGFloat] = [0.70, 0.74, 0.78, 0.82, 0.86, 0.66, 0.62, 0.90]

    static func palette(for seed: UUID) -> Palette {
        var hasher = StableHasher()
        withUnsafeBytes(of: seed.uuid) { raw in raw.forEach { hasher.combine($0) } }
        var rng = SplitMix64(seed: hasher.value)

        let hue = hues[Int(rng.next() % UInt64(hues.count))]
        let hue2 = (hue + CGFloat(Double(rng.next() % 100) / 1000.0) + 0.04).truncatingRemainder(dividingBy: 1)
        let top = UIColor(hue: hue, saturation: 0.62, brightness: 0.62, alpha: 1)
        let bottom = UIColor(hue: hue2, saturation: 0.78, brightness: 0.16, alpha: 1)
        let bars = (0..<9).map { _ in CGFloat(0.25 + Double(rng.next() % 750) / 1000.0) }
        return Palette(top: top, bottom: bottom, bars: bars)
    }

    /// A UIImage version, for the Lock Screen artwork.
    static func renderImage(seed: UUID, size: CGFloat) -> UIImage {
        let p = palette(for: seed)
        let format = UIGraphicsImageRendererFormat.default()
        format.scale = 1
        let rect = CGRect(x: 0, y: 0, width: size, height: size)
        return UIGraphicsImageRenderer(size: rect.size, format: format).image { ctx in
            let cg = ctx.cgContext
            let colors = [p.top.cgColor, p.bottom.cgColor] as CFArray
            if let gradient = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: colors, locations: [0, 1]) {
                cg.drawLinearGradient(gradient, start: .zero, end: CGPoint(x: size * 0.4, y: size), options: [])
            }
            let barCount = CGFloat(p.bars.count)
            let barWidth = size * 0.055
            let gap = size * 0.035
            let total = barCount * barWidth + (barCount - 1) * gap
            var x = (size - total) / 2
            UIColor.white.withAlphaComponent(0.85).setFill()
            for value in p.bars {
                let h = size * 0.5 * value
                let bar = CGRect(x: x, y: (size - h) / 2, width: barWidth, height: h)
                UIBezierPath(roundedRect: bar, cornerRadius: barWidth / 2).fill()
                x += barWidth + gap
            }
        }
    }
}

/// The SwiftUI version of the generated artwork.
struct GeneratedArtworkView: View {
    let seed: UUID

    var body: some View {
        let palette = GeneratedArtwork.palette(for: seed)
        GeometryReader { geo in
            let size = min(geo.size.width, geo.size.height)
            ZStack {
                LinearGradient(
                    colors: [Color(palette.top), Color(palette.bottom)],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
                HStack(alignment: .center, spacing: size * 0.035) {
                    ForEach(Array(palette.bars.enumerated()), id: \.offset) { _, value in
                        Capsule()
                            .fill(Color.white.opacity(0.85))
                            .frame(width: size * 0.055, height: size * 0.5 * value)
                    }
                }
            }
            .frame(width: geo.size.width, height: geo.size.height)
        }
    }
}

// MARK: - Deterministic hashing (Swift's Hasher is randomly seeded on every launch)

private struct StableHasher {
    private(set) var value: UInt64 = 0xcbf29ce484222325
    mutating func combine(_ byte: UInt8) {
        value ^= UInt64(byte)
        value = value &* 0x100000001b3
    }
}

private struct SplitMix64 {
    private var state: UInt64
    init(seed: UInt64) { state = seed }
    mutating func next() -> UInt64 {
        state &+= 0x9E3779B97F4A7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58476D1CE4E5B9
        z = (z ^ (z >> 27)) &* 0x94D049BB133111EB
        return z ^ (z >> 31)
    }
}
