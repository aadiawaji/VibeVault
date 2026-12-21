import SwiftData
import SwiftUI

/// The floating player above the tab bar. Tap or swipe up to open the full
/// player; swipe sideways to skip.
struct MiniPlayerView: View {
    @Environment(PlayerController.self) private var player
    @Environment(AppRouter.self) private var router
    @Environment(\.modelContext) private var modelContext

    @State private var tint: Color = Theme.surfaceElevated
    @State private var dragOffset: CGFloat = 0

    var body: some View {
        if let track = player.currentTrack {
            VStack(spacing: 0) {
                HStack(spacing: 4) {
                    Button { router.showNowPlaying = true } label: {
                        HStack(spacing: 12) {
                            ArtworkView(track: track, cornerRadius: 8, maxPixel: 160)
                                .frame(width: 44, height: 44)
                                .shadow(color: .black.opacity(0.3), radius: 4, y: 2)

                            VStack(alignment: .leading, spacing: 2) {
                                Text(track.title)
                                    .font(.system(.subheadline, design: .rounded).weight(.semibold))
                                    .foregroundStyle(.white)
                                    .lineLimit(1)
                                Text(track.displayCreator)
                                    .font(.caption)
                                    .foregroundStyle(.white.opacity(0.65))
                                    .lineLimit(1)
                            }
                            .id(track.id)
                            .transition(.asymmetric(insertion: .move(edge: .trailing).combined(with: .opacity),
                                                    removal: .opacity))
                            .offset(x: dragOffset * 0.4)

                            Spacer(minLength: 4)
                        }
                        .contentShape(Rectangle())
                    }
                    .accessibilityHint("Opens Now Playing")

                    Button {
                        LibraryStore.toggleFavorite(track, context: modelContext)
                    } label: {
                        Image(systemName: track.isFavorite ? "heart.fill" : "heart")
                            .font(.system(size: 18, weight: .semibold))
                            .foregroundStyle(track.isFavorite ? Theme.accentPale : .white.opacity(0.8))
                            .frame(width: 44, height: 44)
                            .contentTransition(.symbolEffect(.replace))
                    }
                    .accessibilityLabel(track.isFavorite ? "Unlike" : "Like")
                    .sensoryFeedback(.impact(weight: .light), trigger: track.isFavorite)

                    Button {
                        player.togglePlayPause()
                    } label: {
                        Image(systemName: player.isPlaying ? "pause.fill" : "play.fill")
                            .font(.system(size: 17, weight: .bold))
                            .foregroundStyle(Theme.background)
                            .offset(x: player.isPlaying ? 0 : 1)
                            .frame(width: 36, height: 36)
                            .background(.white, in: Circle())
                            .frame(width: 44, height: 44)
                            .contentShape(Rectangle())
                            .contentTransition(.symbolEffect(.replace))
                    }
                    .accessibilityLabel(player.isPlaying ? "Pause" : "Play")

                    Button {
                        player.next()
                    } label: {
                        Image(systemName: "forward.fill")
                            .font(.system(size: 17, weight: .bold))
                            .foregroundStyle(.white.opacity(0.85))
                            .frame(width: 44, height: 44)
                    }
                    .accessibilityLabel("Next sound")
                }
                .buttonStyle(PressableButtonStyle(scale: 0.85))
                .padding(.leading, 8)
                .padding(.trailing, 6)
                .padding(.vertical, 8)

                // Progress line along the bottom edge.
                GeometryReader { geo in
                    ZStack(alignment: .leading) {
                        Capsule().fill(.white.opacity(0.15))
                        Capsule().fill(.white)
                            .frame(width: geo.size.width * player.progress)
                    }
                }
                .frame(height: 2.5)
                .padding(.horizontal, 12)
                .padding(.bottom, 4)
            }
            .background {
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .fill(
                        LinearGradient(colors: [tint, Theme.surfaceElevated],
                                       startPoint: .leading, endPoint: .trailing)
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 16, style: .continuous)
                            .fill(Color.black.opacity(0.14))
                    )
            }
            .overlay(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .strokeBorder(.white.opacity(0.16))
            )
            .shadow(color: .black.opacity(0.45), radius: 16, y: 6)
            .contentShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
            .gesture(
                DragGesture(minimumDistance: 12)
                    .onChanged { value in
                        if abs(value.translation.width) > abs(value.translation.height) {
                            dragOffset = value.translation.width
                        }
                    }
                    .onEnded { value in
                        let dx = value.translation.width, dy = value.translation.height
                        withAnimation(.spring(response: 0.3, dampingFraction: 0.8)) { dragOffset = 0 }
                        if dy < -30 && abs(dy) > abs(dx) {
                            router.showNowPlaying = true
                        } else if dx < -60 {
                            player.next()
                        } else if dx > 60 {
                            player.previous()
                        }
                    }
            )
            .animation(.snappy, value: track.id)
            .task(id: "\(track.id)-\(track.artworkFileName ?? "")") {
                let color = await ArtworkTint.color(for: track)
                guard !Task.isCancelled else { return }
                withAnimation(.easeInOut(duration: 0.5)) { tint = color }
            }
        }
    }
}
