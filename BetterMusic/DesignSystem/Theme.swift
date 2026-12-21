import SwiftUI

/// BetterMusic's visual language: warm charcoal surfaces with tangerine accents.
enum Theme {
    // MARK: Surfaces
    static let background = Color(hex: 0x151210)
    static let surface = Color(hex: 0x231F1D)
    static let surfaceElevated = Color(hex: 0x302A26)
    static let surfaceHighlight = Color(hex: 0x3F3630)
    static let stroke = Color.white.opacity(0.10)

    // MARK: Accent
    static let accent = Color(hex: 0xFF793F)
    static let accentSoft = Color(hex: 0xFF945C)
    static let accentPale = Color(hex: 0xFFD7B5)
    static let accentDeep = Color(hex: 0xA13F1E)

    static let mint = Color(hex: 0x76E8D1)

    // MARK: Text
    static let textPrimary = Color(hex: 0xFFF8F2)
    static let textSecondary = Color.white.opacity(0.68)
    static let textTertiary = Color.white.opacity(0.52)

    // MARK: Status
    static let danger = Color(hex: 0xF43F5E)
    static let success = Color(hex: 0x34D399)

    static let accentGradient = LinearGradient(
        colors: [Color(hex: 0xFFCD73), Color(hex: 0xFF793F), Color(hex: 0xF14E2A)],
        startPoint: .topLeading,
        endPoint: .bottomTrailing
    )

    static let backgroundGlow = RadialGradient(
        colors: [accentDeep.opacity(0.17), .clear],
        center: .top,
        startRadius: 0,
        endRadius: 520
    )

    // MARK: Metrics
    static let cornerLarge: CGFloat = 22
    static let cornerMedium: CGFloat = 14
    static let cornerSmall: CGFloat = 8
}

extension Font {
    static func musicDisplay(_ size: CGFloat, weight: Font.Weight = .bold) -> Font {
        .system(size: size, weight: weight, design: .rounded)
    }
}

extension Color {
    init(hex: UInt32, opacity: Double = 1) {
        self.init(
            .sRGB,
            red: Double((hex >> 16) & 0xFF) / 255,
            green: Double((hex >> 8) & 0xFF) / 255,
            blue: Double(hex & 0xFF) / 255,
            opacity: opacity
        )
    }
}

/// The app-wide dark background with a warm glow behind the header.
struct MusicBackground: View {
    var body: some View {
        ZStack {
            Theme.background
            Theme.backgroundGlow
        }
        .ignoresSafeArea()
    }
}

extension View {
    /// A rounded charcoal card.
    func musicCard(cornerRadius: CGFloat = Theme.cornerLarge, padding: CGFloat = 16) -> some View {
        self
            .padding(padding)
            .background(
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .fill(Theme.surface)
            )
            .overlay(
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .strokeBorder(Theme.stroke, lineWidth: 1)
            )
    }
}

/// A slight press-down effect for tappable cards.
struct PressableButtonStyle: ButtonStyle {
    var scale: CGFloat = 0.96
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? scale : 1)
            .opacity(configuration.isPressed ? 0.85 : 1)
            .animation(.spring(response: 0.25, dampingFraction: 0.7), value: configuration.isPressed)
    }
}

/// High-contrast action buttons shared by lists and sheets.
struct PrimaryButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(.headline, design: .rounded))
            .foregroundStyle(Theme.background)
            .padding(.horizontal, 16)
            .padding(.vertical, 14)
            .frame(maxWidth: .infinity)
            .background(Capsule().fill(Theme.accentSoft))
            .scaleEffect(configuration.isPressed ? 0.97 : 1)
            .animation(.spring(response: 0.25, dampingFraction: 0.7), value: configuration.isPressed)
    }
}

/// A subtle charcoal capsule for secondary actions.
struct SecondaryButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(.headline, design: .rounded))
            .foregroundStyle(Theme.textPrimary)
            .padding(.horizontal, 16)
            .padding(.vertical, 14)
            .frame(maxWidth: .infinity)
            .background(Capsule().fill(Theme.surfaceElevated))
            .overlay(Capsule().strokeBorder(Theme.stroke))
            .scaleEffect(configuration.isPressed ? 0.97 : 1)
            .animation(.spring(response: 0.25, dampingFraction: 0.7), value: configuration.isPressed)
    }
}

extension TimeInterval {
    /// "3:07" or "1:02:45".
    var mmss: String {
        guard isFinite, self >= 0 else { return "0:00" }
        let total = Int(self.rounded(.down))
        let h = total / 3600, m = (total % 3600) / 60, s = total % 60
        return h > 0 ? String(format: "%d:%02d:%02d", h, m, s) : String(format: "%d:%02d", m, s)
    }

    /// "12 min" / "1 hr 5 min".
    var friendlyLength: String {
        let minutes = Int((self / 60).rounded())
        if minutes < 1 { return "under 1 min" }
        if minutes < 60 { return "\(minutes) min" }
        return "\(minutes / 60) hr \(minutes % 60) min"
    }
}
