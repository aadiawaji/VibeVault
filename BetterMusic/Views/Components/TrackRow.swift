import SwiftData
import SwiftUI

/// A sound row with artwork, title, creator, length and an actions menu.
struct TrackRow: View {
    let track: Track
    var playlist: Playlist? = nil
    var artworkSize: CGFloat = 52
    let onTap: () -> Void

    @Environment(PlayerController.self) private var player
    @Environment(\.dynamicTypeSize) private var typeSize

    private var isCurrent: Bool { player.currentTrack?.id == track.id }

    var body: some View {
        HStack(spacing: 4) {
            Button(action: onTap) {
                HStack(spacing: 12) {
                    ArtworkView(track: track, cornerRadius: 10, maxPixel: 200)
                        .frame(width: artworkSize, height: artworkSize)
                        .overlay {
                            if isCurrent {
                                ZStack {
                                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                                        .fill(.black.opacity(0.45))
                                    NowPlayingBars(isAnimating: player.isPlaying)
                                        .frame(width: 18, height: 16)
                                }
                            }
                        }

                    VStack(alignment: .leading, spacing: 3) {
                        Text(track.title)
                            .font(.system(.body, design: .rounded).weight(.semibold))
                            .foregroundStyle(isCurrent ? Theme.accentSoft : Theme.textPrimary)
                            .lineLimit(1)
                        HStack(spacing: 5) {
                            if track.isFavorite {
                                Image(systemName: "heart.fill")
                                    .font(.system(size: 9))
                                    .foregroundStyle(Theme.accentSoft)
                            }
                            if track.isTrimmed {
                                Image(systemName: "scissors")
                                    .accessibilityLabel("Trimmed")
                            }
                            Text(track.creator.isEmpty ? track.source.label : track.creator)
                                .font(.footnote)
                                .foregroundStyle(Theme.textSecondary)
                                .lineLimit(1)
                        }
                        if typeSize.isAccessibilitySize {
                            Text(track.playableDuration.mmss)
                                .font(.caption.monospacedDigit())
                                .foregroundStyle(Theme.textSecondary)
                        }
                    }
                    Spacer(minLength: 0)
                    if !typeSize.isAccessibilitySize {
                        Text(track.playableDuration.mmss)
                            .font(.footnote.monospacedDigit())
                            .foregroundStyle(Theme.textSecondary)
                            .fixedSize()
                    }
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            Menu {
                TrackActions(track: track, playlist: playlist)
            } label: {
                Image(systemName: "ellipsis")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(Theme.textSecondary)
                    .frame(width: 44, height: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("More actions for \(track.title)")
        }
        .contextMenu {
            TrackActions(track: track, playlist: playlist)
        } preview: {
            TrackPreview(track: track)
        }
    }
}

private struct TrackPreview: View {
    let track: Track

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            ArtworkView(track: track, cornerRadius: 14, maxPixel: 600)
                .frame(width: 260, height: 260)
            Text(track.title)
                .font(.musicDisplay(18))
                .foregroundStyle(.white)
                .lineLimit(2)
            Text(track.displayCreator)
                .font(.subheadline)
                .foregroundStyle(Theme.textSecondary)
        }
        .padding(16)
        .frame(width: 292)
        .background(Theme.surface)
    }
}

/// The actions shared by context menus and "…" menus.
struct TrackActions: View {
    let track: Track
    var playlist: Playlist? = nil

    @Environment(PlayerController.self) private var player
    @Environment(AppRouter.self) private var router
    @Environment(\.modelContext) private var modelContext

    var body: some View {
        Button {
            player.playNext(track)
        } label: {
            Label("Play Next", systemImage: "text.line.first.and.arrowtriangle.forward")
        }
        Button {
            player.addToQueue(track)
        } label: {
            Label("Add to Queue", systemImage: "text.line.last.and.arrowtriangle.forward")
        }

        Divider()

        Button {
            router.addToPlaylist([track])
        } label: {
            Label("Add to Playlist…", systemImage: "text.badge.plus")
        }
        Button {
            LibraryStore.toggleFavorite(track, context: modelContext)
        } label: {
            Label(track.isFavorite ? "Remove from Liked" : "Like",
                  systemImage: track.isFavorite ? "heart.slash" : "heart")
        }
        Button {
            router.editingTrack = track
        } label: {
            Label("Edit Details & Trim…", systemImage: "pencil")
        }
        if track.fileExists {
            ShareLink(item: track.audioURL, preview: SharePreview(track.title)) {
                Label("Share Audio File", systemImage: "square.and.arrow.up")
            }
        }
        if let playlist {
            Button {
                withAnimation {
                    playlist.remove(track.id)
                    LibraryStore.save(modelContext)
                }
            } label: {
                Label("Remove from Playlist", systemImage: "minus.circle")
            }
        }

        Divider()

        Button(role: .destructive) {
            router.requestDelete([track])
        } label: {
            Label("Delete Sound", systemImage: "trash")
        }
    }
}

/// Animated equalizer bars for the playing sound.
struct NowPlayingBars: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    var isAnimating: Bool
    var color: Color = Theme.accentSoft

    var body: some View {
        let animate = isAnimating && !reduceMotion
        TimelineView(.animation(minimumInterval: 1 / 30, paused: !animate)) { context in
            let t = context.date.timeIntervalSinceReferenceDate
            GeometryReader { geo in
                HStack(alignment: .bottom, spacing: geo.size.width * 0.15) {
                    ForEach(0..<3, id: \.self) { i in
                        let phase = t * (5.5 + Double(i) * 1.7) + Double(i) * 1.3
                        let level = animate ? 0.3 + 0.7 * abs(sin(phase)) : [0.5, 0.9, 0.65][i]
                        Capsule()
                            .fill(color)
                            .frame(height: max(2, geo.size.height * level))
                    }
                }
                .frame(width: geo.size.width, height: geo.size.height, alignment: .bottom)
            }
        }
    }
}

/// A section title with an optional trailing action.
struct SectionHeader<Trailing: View>: View {
    let title: String
    var subtitle: String? = nil
    @ViewBuilder var trailing: () -> Trailing

    var body: some View {
        HStack(alignment: .lastTextBaseline) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.system(.title2, design: .rounded, weight: .bold))
                    .accessibilityAddTraits(.isHeader)
                    .foregroundStyle(Theme.textPrimary)
                if let subtitle {
                    Text(subtitle)
                        .font(.caption)
                        .foregroundStyle(Theme.textTertiary)
                }
            }
            Spacer()
            trailing()
        }
    }
}

extension SectionHeader where Trailing == EmptyView {
    init(title: String, subtitle: String? = nil) {
        self.title = title
        self.subtitle = subtitle
        self.trailing = { EmptyView() }
    }
}

/// Shown when there's nothing in a list yet.
struct EmptyStateView: View {
    let symbol: String
    let title: String
    let message: String
    var actionTitle: String? = nil
    var action: (() -> Void)? = nil

    var body: some View {
        VStack(spacing: 14) {
            ZStack {
                Circle()
                    .fill(Theme.accent.opacity(0.14))
                    .frame(width: 88, height: 88)
                Image(systemName: symbol)
                    .font(.system(size: 34, weight: .semibold))
                    .foregroundStyle(Theme.accentGradient)
            }
            Text(title)
                .font(.musicDisplay(20))
                .foregroundStyle(Theme.textPrimary)
            Text(message)
                .font(.subheadline)
                .foregroundStyle(Theme.textSecondary)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
            if let actionTitle, let action {
                Button(actionTitle, action: action)
                    .buttonStyle(PrimaryButtonStyle())
                    .frame(maxWidth: 260)
                    .padding(.top, 6)
            }
        }
        .padding(.horizontal, 32)
        .padding(.vertical, 40)
        .frame(maxWidth: .infinity)
    }
}
