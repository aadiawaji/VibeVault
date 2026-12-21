import SwiftUI
import UIKit

/// Picks a background tint from a sound's artwork, so the player picks up its colors.
enum ArtworkTint {
    static func color(for track: Track) async -> Color {
        if let name = track.artworkFileName {
            let average = await Task.detached(priority: .utility) {
                ArtworkCache.shared.image(named: name, maxPixel: 64)?.musicAverageColor
            }.value
            if let average {
                return Color(average.musicBackgroundTint())
            }
        }
        return Color(GeneratedArtwork.palette(for: track.id).top.musicBackgroundTint())
    }
}

extension UIColor {
    /// Keeps a color rich but dark enough for white text on top of it.
    func musicBackgroundTint() -> UIColor {
        var h: CGFloat = 0, s: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        guard getHue(&h, saturation: &s, brightness: &b, alpha: &a) else { return self }
        // Greys look flat, so give them a warm tint.
        if s < 0.12 {
            return UIColor(hue: 0.06, saturation: 0.35, brightness: 0.38, alpha: 1)
        }
        return UIColor(hue: h, saturation: min(max(s, 0.4), 0.85), brightness: min(max(b, 0.3), 0.5), alpha: 1)
    }
}
