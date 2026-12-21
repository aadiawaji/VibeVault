import SwiftUI
import UIKit

/// Seeded cover prints for tracks without artwork, shared with the Lock Screen.
enum GeneratedArtwork {
    struct Palette {
        let top: UIColor
        let glow: UIColor
        let horizon: UIColor
        let shadow: UIColor

        init(_ sky: UInt32, _ glow: UInt32, _ horizon: UInt32, _ shadow: UInt32) {
            top = UIColor(Color(hex: sky))
            self.glow = UIColor(Color(hex: glow))
            self.horizon = UIColor(Color(hex: horizon))
            self.shadow = UIColor(Color(hex: shadow))
        }
    }

    private static let palettes = [
        Palette(0x321581, 0xAE78FF, 0xFF9B83, 0x110C36),
        Palette(0x17274B, 0x24B6BA, 0xFFDA99, 0x061A2F),
        Palette(0x5F1646, 0xF44461, 0xFFCA74, 0x230E2A),
        Palette(0x101454, 0x4476FF, 0xAEF4FF, 0x0B103B),
        Palette(0x2A1051, 0xB12DA7, 0xFF94C3, 0x210830),
        Palette(0x6C262F, 0xF67844, 0xFFE995, 0x311526)
    ]

    private static func generator(_ seed: UUID) -> SplitMix64 {
        var hasher = StableHasher()
        withUnsafeBytes(of: seed.uuid) { raw in raw.forEach { hasher.combine($0) } }
        return SplitMix64(seed: hasher.value)
    }

    static func palette(for seed: UUID) -> Palette {
        var rng = generator(seed)
        return palettes[Int(rng.next() % UInt64(palettes.count))]
    }

    static let sleeve = landscape(palettes[0], seed: 31, size: 640, sunX: 0.55)
    private static let cache: NSCache<NSString, UIImage> = {
        let cache = NSCache<NSString, UIImage>()
        cache.totalCostLimit = 32 * 1024 * 1024
        return cache
    }()

    static func renderImage(seed: UUID, size: CGFloat) -> UIImage {
        let key = "\(seed)-\(Int(size))" as NSString
        if let image = cache.object(forKey: key) { return image }
        let image = drawCover(seed: seed, size: size)
        cache.setObject(image, forKey: key, cost: Int(size * size * 4))
        return image
    }

    static func drawCover(seed: UUID, size: CGFloat) -> UIImage {
        var rng = generator(seed)
        let palette = palette(for: seed)
        let variation = rng.next()
        let motif = rng.next() % 3
        switch motif {
        case 0:
            return landscape(palette, seed: variation, size: size,
                              sunX: CGFloat.random(in: 0.28...0.72, using: &rng))
        default:
            return lines(palette, size: size, angle: .random(in: 0...6, using: &rng), rings: motif == 1)
        }
    }

    private static func render(size: CGFloat, draw: (CGContext) -> Void) -> UIImage {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        let renderer = UIGraphicsImageRenderer(size: CGSize(width: size, height: size), format: format)
        return renderer.image { context in
            let cg = context.cgContext
            cg.scaleBy(x: size, y: size)
            draw(cg)
        }
    }

    private static func lines(_ p: Palette, size: CGFloat, angle: CGFloat, rings: Bool) -> UIImage {
        render(size: size) { cg in
            cg.setFillColor(p.shadow.cgColor)
            cg.fill(CGRect(x: 0, y: 0, width: 1, height: 1))
            cg.translateBy(x: 0.5, y: 0.5)
            cg.rotate(by: angle)
            cg.setLineWidth(0.007)
            for i in 0...64 {
                let t = CGFloat(i) / 64
                let color = t < 0.5 ? p.glow : p.horizon
                cg.setStrokeColor(color.withAlphaComponent(0.2 + 0.8 * sin(.pi * t)).cgColor)
                if rings {
                    cg.rotate(by: 0.065)
                    cg.strokeEllipse(in: CGRect(x: -0.46, y: -0.2, width: 0.92, height: 0.48))
                } else {
                    cg.move(to: CGPoint(x: -0.8, y: t - 0.2))
                    cg.addCurve(to: CGPoint(x: 0.8, y: t - 0.85),
                                control1: CGPoint(x: -0.28, y: -1.5 + t),
                                control2: CGPoint(x: 0.28, y: 1.5 - t))
                    cg.strokePath()
                }
            }
        }
    }

    private static func landscape(_ p: Palette, seed: UInt64, size: CGFloat, sunX: CGFloat) -> UIImage {
        var rng = SplitMix64(seed: seed)
        return render(size: size) { cg in
            let colors = [p.top, p.glow, p.horizon, p.glow, p.shadow].map(\.cgColor) as CFArray
            if let sky = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: colors,
                                    locations: [0, 0.36, 0.62, 0.72, 1]) {
                cg.drawLinearGradient(sky, start: .zero, end: CGPoint(x: 0, y: 1), options: [])
            }

            for _ in 0..<90 {
                let r = CGFloat.random(in: 0.001...0.007, using: &rng)
                cg.setFillColor(UIColor.white.withAlphaComponent(r * 105).cgColor)
                cg.fillEllipse(in: CGRect(x: .random(in: 0...1, using: &rng),
                                          y: .random(in: 0...0.43, using: &rng), width: r, height: r))
            }
            let sun = CGPoint(x: sunX, y: 0.465)
            cg.saveGState()
            cg.setShadow(offset: .zero, blur: size * 0.12, color: p.horizon.cgColor)
            cg.setFillColor(UIColor(red: 1, green: 0.94, blue: 0.83, alpha: 1).cgColor)
            cg.fillEllipse(in: CGRect(x: sun.x - 0.135, y: sun.y - 0.135, width: 0.27, height: 0.27))
            cg.restoreGState()

            // Overlapping ridges fade into the light near the waterline.
            for layer in 0..<5 {
                let phase = CGFloat.random(in: 0...6, using: &rng)
                let path = CGMutablePath()
                let base = 0.62 + CGFloat(layer * layer) * 0.025
                path.move(to: CGPoint(x: 0, y: base))
                var noise: CGFloat = 0
                for step in 0...240 {
                    let x = CGFloat(step) / 240
                    noise = noise * 0.88 + CGFloat.random(in: -0.009...0.009, using: &rng)
                    let ridge = 0.048 * sin(10 * x + phase) + 0.019 * sin(27 * x + phase) + noise
                    let gap = CGFloat(layer) * 0.052
                    let y = base - 0.03 + (gap - abs(x - sunX)) * 0.62 + ridge
                    path.addLine(to: CGPoint(x: x, y: min(base, y)))
                }
                path.addLine(to: CGPoint(x: 1, y: base))
                path.closeSubpath()
                cg.setFillColor((layer < 2 ? p.top : p.shadow).withAlphaComponent(0.32 + CGFloat(layer) * 0.16).cgColor)
                cg.addPath(path)
                cg.fillPath()
            }
            for _ in 0..<95 {
                let y = CGFloat.random(in: 0.625...0.98, using: &rng)
                let spread = (y - 0.59) * 0.42
                let x = sunX + CGFloat.random(in: -spread...spread, using: &rng)
                cg.setFillColor(UIColor.white.withAlphaComponent((1 - y) * 1.3).cgColor)
                cg.fill(CGRect(x: x - 0.02, y: y, width: .random(in: 0.01...0.075, using: &rng), height: 0.0025))
            }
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

private struct SplitMix64: RandomNumberGenerator {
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
