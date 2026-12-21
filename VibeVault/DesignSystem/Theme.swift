import SwiftUI

/// VibeVault's visual language: black and charcoal surfaces with violet accents.
enum Theme {
    // MARK: Surfaces
    static let background = Color(hex: 0x07070A)
    static let surface = Color(hex: 0x111116)
    static let surfaceElevated = Color(hex: 0x1A1A22)
    static let surfaceHighlight = Color(hex: 0x24242E)
    static let stroke = Color.white.opacity(0.07)

    // MARK: Accent
    static let accent = Color(hex: 0x8B5CF6)
    static let accentSoft = Color(hex: 0xA78BFA)
    static let accentPale = Color(hex: 0xDDD6FE)
    static let accentDeep = Color(hex: 0x5B21B6)

    // MARK: Text
    static let textPrimary = Color.white
    static let textSecondary = Color.white.opacity(0.62)
    static let textTertiary = Color.white.opacity(0.38)

    // MARK: Status
    static let danger = Color(hex: 0xF43F5E)
    static let success = Color(hex: 0x34D399)

    static let accentGradient = LinearGradient(
        colors: [Color(hex: 0xC4B5FD), Color(hex: 0x8B5CF6), Color(hex: 0x6D28D9)],
        startPoint: .topLeading,
        endPoint: .bottomTrailing
    )

    static let backgroundGlow = RadialGradient(
        colors: [accentDeep.opacity(0.35), .clear],
        center: .topLeading,
        startRadius: 0,
        endRadius: 520
    )

    // MARK: Metrics
    static let cornerLarge: CGFloat = 22
    static let cornerMedium: CGFloat = 14
    static let cornerSmall: CGFloat = 8
}

extension Font {
    static func vvDisplay(_ size: CGFloat, weight: Font.Weight = .bold) -> Font {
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

/// The app-wide dark background with a faint violet glow in the corner.
struct VaultBackground: View {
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
    func vvCard(cornerRadius: CGFloat = Theme.cornerLarge, padding: CGFloat = 16) -> some View {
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

/// The large violet capsule used for main actions.
struct PrimaryButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(.headline, design: .rounded))
            .foregroundStyle(.white)
            .padding(.horizontal, 22)
            .padding(.vertical, 14)
            .frame(maxWidth: .infinity)
            .background(Capsule().fill(Theme.accentGradient))
            .shadow(color: Theme.accent.opacity(0.45), radius: 16, y: 6)
            .scaleEffect(configuration.isPressed ? 0.97 : 1)
            .animation(.spring(response: 0.25, dampingFraction: 0.7), value: configuration.isPressed)
    }
}

/// A subtle charcoal capsule for secondary actions.
struct SecondaryButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(.subheadline, design: .rounded).weight(.semibold))
            .foregroundStyle(Theme.textPrimary)
            .padding(.horizontal, 18)
            .padding(.vertical, 12)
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
