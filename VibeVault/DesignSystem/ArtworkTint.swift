import SwiftUI
import UIKit

/// Picks a background tint from a sound's artwork, so the player picks up its colors.
enum ArtworkTint {
    static func color(for track: Track) async -> Color {
        if let name = track.artworkFileName {
            let average = await Task.detached(priority: .utility) {
                ArtworkCache.shared.image(named: name, maxPixel: 64)?.vvAverageColor
            }.value
            if let average {
                return Color(average.vvBackgroundTint())
            }
        }
        return Color(GeneratedArtwork.palette(for: track.id).top.vvBackgroundTint())
    }
}

extension UIColor {
    /// Keeps a color rich but dark enough for white text on top of it.
    func vvBackgroundTint() -> UIColor {
        var h: CGFloat = 0, s: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        guard getHue(&h, saturation: &s, brightness: &b, alpha: &a) else { return self }
        // Greys look flat, so give them a little violet.
        if s < 0.12 {
            return UIColor(hue: 0.74, saturation: 0.35, brightness: 0.38, alpha: 1)
        }
        return UIColor(hue: h, saturation: min(max(s, 0.4), 0.85), brightness: min(max(b, 0.3), 0.5), alpha: 1)
    }
}
