import SwiftData
import SwiftUI

/// Routes the library-style screens can push.
enum LibraryRoute: Hashable {
    case liked
    case recentlyAdded
    case recentlyPlayed
    case mostPlayed
}

struct HomeView: View {
    @Environment(PlayerController.self) private var player
    @Environment(AppRouter.self) private var router
    @Environment(ImportCenter.self) private var importCenter

    @Query(sort: \Track.dateAdded, order: .reverse) private var tracks: [Track]
    @Query(sort: \Playlist.updatedAt, order: .reverse) private var playlists: [Playlist]

    @State private var showNewPlaylist = false

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 30) {
                    header

                    if importCenter.hasActiveJobs {
                        ImportingBanner(count: importCenter.activeCount) { router.showAdd = true }
                    }

                    PasteLinkBanner()

                    if tracks.isEmpty {
                        WelcomeCard { router.showAdd = true }
                    } else {
                        quickGrid
                        vaultCard
                        recentlyAddedSection
                        if !favorites.isEmpty { likedSection }
                        playlistsSection
                        if mostPlayed.count >= 3 { mostPlayedSection }
                    }
                }
                .padding(.horizontal, 18)
                .padding(.top, 4)
                .padding(.bottom, 24)
            }
            .background(VaultBackground())
            .toolbar(.hidden, for: .navigationBar)
            .navigationDestination(for: Playlist.self) { PlaylistDetailView(playlist: $0) }
            .navigationDestination(for: LibraryRoute.self) { SmartListView(route: $0) }
            .sheet(isPresented: $showNewPlaylist) {
                PlaylistEditorSheet(mode: .create)
                    .presentationDetents([.medium])
                    .presentationBackground(Theme.background)
            }
        }
    }

    // MARK: Derived lists

    private var recentlyPlayed: [Track] {
        tracks.filter { $0.lastPlayedAt != nil }
            .sorted { ($0.lastPlayedAt ?? .distantPast) > ($1.lastPlayedAt ?? .distantPast) }
    }

    private var favorites: [Track] {
        tracks.filter(\.isFavorite)
            .sorted { ($0.favoritedAt ?? $0.dateAdded) > ($1.favoritedAt ?? $1.dateAdded) }
    }

    private var mostPlayed: [Track] {
        tracks.filter { $0.playCount > 0 }.sorted { $0.playCount > $1.playCount }
    }

    private var totalDuration: Double { tracks.reduce(0) { $0 + $1.playableDuration } }

    // MARK: Sections

    private var header: some View {
        HStack(alignment: .center) {
            VStack(alignment: .leading, spacing: 2) {
                Text(Self.greeting())
                    .font(.vvDisplay(30))
                    .foregroundStyle(Theme.textPrimary)
                Text(tracks.isEmpty ? "Your vault is ready" : "\(tracks.count) sound\(tracks.count == 1 ? "" : "s") in your vault")
                    .font(.subheadline)
                    .foregroundStyle(Theme.textSecondary)
            }
            Spacer()
            HStack(spacing: 10) {
                CircleIconButton(symbol: "gearshape.fill") { router.showSettings = true }
                CircleIconButton(symbol: "plus", prominent: true) { router.showAdd = true }
            }
        }
        .padding(.top, 8)
    }

    /// Quick picks: recently played, or recently added if nothing has played yet.
    private var quickGrid: some View {
        let source = recentlyPlayed.isEmpty ? Array(tracks.prefix(6)) : Array(recentlyPlayed.prefix(6))
        return LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)], spacing: 10) {
            ForEach(source) { track in
                QuickTile(track: track) {
                    player.play(track, in: source)
                }
            }
        }
    }

    private var vaultCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Your Vault")
                        .font(.vvDisplay(24))
                        .foregroundStyle(.white)
                    Text("\(tracks.count) sounds · \(totalDuration.friendlyLength) · offline")
                        .font(.footnote)
                        .foregroundStyle(.white.opacity(0.7))
                }
                Spacer()
                Image(systemName: "lock.shield.fill")
                    .font(.system(size: 26))
                    .foregroundStyle(.white.opacity(0.35))
            }
            HStack(spacing: 10) {
                Button {
                    player.play(tracks, startingAt: 0, shuffle: false)
                } label: {
                    Label("Play", systemImage: "play.fill")
                }
                .buttonStyle(VaultCardButtonStyle(filled: true))

                Button {
                    player.shufflePlay(tracks)
                } label: {
                    Label("Shuffle", systemImage: "shuffle")
                }
                .buttonStyle(VaultCardButtonStyle(filled: false))
            }
        }
        .padding(18)
        .background(
            ZStack {
                LinearGradient(colors: [Color(hex: 0x6D28D9), Color(hex: 0x3B0764), Color(hex: 0x14101F)],
                               startPoint: .topLeading, endPoint: .bottomTrailing)
                Circle()
                    .fill(Color(hex: 0xC4B5FD).opacity(0.25))
                    .frame(width: 180)
                    .blur(radius: 50)
                    .offset(x: 120, y: -60)
            }
        )
        .clipShape(RoundedRectangle(cornerRadius: Theme.cornerLarge, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: Theme.cornerLarge, style: .continuous)
                .strokeBorder(.white.opacity(0.1))
        )
    }

    private var recentlyAddedSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionHeader(title: "Recently Added") {
                NavigationLink(value: LibraryRoute.recentlyAdded) { SeeAllLabel() }
            }
            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(spacing: 14) {
                    let items = Array(tracks.prefix(12))
                    ForEach(items) { track in
                        TrackCard(track: track) { player.play(track, in: items) }
                    }
                }
                .scrollTargetLayout()
            }
            .scrollTargetBehavior(.viewAligned)
            .scrollClipDisabled()
        }
    }

    private var likedSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionHeader(title: "Liked Sounds", subtitle: "\(favorites.count) liked") {
                NavigationLink(value: LibraryRoute.liked) { SeeAllLabel() }
            }
            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(spacing: 14) {
                    let items = Array(favorites.prefix(12))
                    ForEach(items) { track in
                        TrackCard(track: track) { player.play(track, in: favorites) }
                    }
                }
                .scrollTargetLayout()
            }
            .scrollTargetBehavior(.viewAligned)
            .scrollClipDisabled()
        }
    }

    private var playlistsSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionHeader(title: "Your Playlists")
            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(alignment: .top, spacing: 14) {
                    Button { showNewPlaylist = true } label: { NewPlaylistTile() }
                        .buttonStyle(PressableButtonStyle())
                    ForEach(playlists) { playlist in
                        NavigationLink(value: playlist) {
                            PlaylistCard(playlist: playlist, allTracks: tracks)
                        }
                        .buttonStyle(PressableButtonStyle())
                    }
                }
            }
            .scrollClipDisabled()
        }
    }

    private var mostPlayedSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            SectionHeader(title: "On Repeat", subtitle: "Your most played sounds") {
                NavigationLink(value: LibraryRoute.mostPlayed) { SeeAllLabel() }
            }
            let items = Array(mostPlayed.prefix(5))
            VStack(spacing: 4) {
                ForEach(Array(items.enumerated()), id: \.element.id) { index, track in
                    HStack(spacing: 10) {
                        Text("\(index + 1)")
                            .font(.system(.subheadline, design: .rounded).weight(.bold))
                            .foregroundStyle(Theme.textTertiary)
                            .frame(width: 20)
                        TrackRow(track: track, artworkSize: 46) { player.play(track, in: items) }
                    }
                }
            }
        }
    }

    static func greeting(date: Date = Date()) -> String {
        switch Calendar.current.component(.hour, from: date) {
        case 5..<12: return "Good morning"
        case 12..<17: return "Good afternoon"
        case 17..<22: return "Good evening"
        default: return "Late night vibes"
        }
    }
}

// MARK: - Home components

struct CircleIconButton: View {
    let symbol: String
    var prominent = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 16, weight: .bold))
                .foregroundStyle(.white)
                .frame(width: 40, height: 40)
                .background {
                    if prominent {
                        Circle().fill(Theme.accentGradient)
                            .shadow(color: Theme.accent.opacity(0.5), radius: 10, y: 4)
                    } else {
                        Circle().fill(Theme.surfaceElevated)
                    }
                }
                .overlay(Circle().strokeBorder(Theme.stroke))
        }
        .buttonStyle(PressableButtonStyle(scale: 0.9))
    }
}

private struct SeeAllLabel: View {
    var body: some View {
        Text("See all")
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(Theme.accentSoft)
    }
}

private struct QuickTile: View {
    let track: Track
    let action: () -> Void
    @Environment(PlayerController.self) private var player

    var body: some View {
        let isCurrent = player.currentTrack?.id == track.id
        Button(action: action) {
            HStack(spacing: 10) {
                ArtworkView(track: track, cornerRadius: 0, maxPixel: 160)
                    .frame(width: 54, height: 54)
                Text(track.title)
                    .font(.system(.footnote, design: .rounded).weight(.bold))
                    .foregroundStyle(isCurrent ? Theme.accentSoft : Theme.textPrimary)
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)
                Spacer(minLength: 0)
                if isCurrent {
                    NowPlayingBars(isAnimating: player.isPlaying)
                        .frame(width: 14, height: 12)
                        .padding(.trailing, 10)
                }
            }
            .frame(height: 54)
            .background(Theme.surfaceElevated)
            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
        }
        .buttonStyle(PressableButtonStyle())
        .contextMenu { TrackActions(track: track) }
    }
}

struct TrackCard: View {
    let track: Track
    var size: CGFloat = 150
    let action: () -> Void
    @Environment(PlayerController.self) private var player

    var body: some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 8) {
                ArtworkView(track: track, cornerRadius: Theme.cornerMedium, maxPixel: 450)
                    .frame(width: size, height: size)
                    .overlay(alignment: .bottomTrailing) {
                        if player.currentTrack?.id == track.id {
                            NowPlayingBars(isAnimating: player.isPlaying, color: .white)
                                .frame(width: 16, height: 14)
                                .padding(8)
                                .background(Circle().fill(Theme.accent))
                                .padding(8)
                        }
                    }
                    .shadow(color: .black.opacity(0.4), radius: 10, y: 6)
                VStack(alignment: .leading, spacing: 2) {
                    Text(track.title)
                        .font(.system(.subheadline, design: .rounded).weight(.semibold))
                        .foregroundStyle(Theme.textPrimary)
                        .lineLimit(1)
                    Text(track.displayCreator)
                        .font(.caption)
                        .foregroundStyle(Theme.textSecondary)
                        .lineLimit(1)
                }
                .frame(width: size, alignment: .leading)
            }
        }
        .buttonStyle(PressableButtonStyle())
        .contextMenu { TrackActions(track: track) }
    }
}

struct PlaylistCard: View {
    let playlist: Playlist
    let allTracks: [Track]
    var size: CGFloat = 150

    var body: some View {
        let tracks = playlist.tracks(from: allTracks)
        VStack(alignment: .leading, spacing: 8) {
            PlaylistCoverView(playlist: playlist, tracks: tracks)
                .frame(width: size, height: size)
                .shadow(color: .black.opacity(0.4), radius: 10, y: 6)
            VStack(alignment: .leading, spacing: 2) {
                Text(playlist.name)
                    .font(.system(.subheadline, design: .rounded).weight(.semibold))
                    .foregroundStyle(Theme.textPrimary)
                    .lineLimit(1)
                Text("\(tracks.count) sound\(tracks.count == 1 ? "" : "s")")
                    .font(.caption)
                    .foregroundStyle(Theme.textSecondary)
            }
            .frame(width: size, alignment: .leading)
        }
    }
}

private struct NewPlaylistTile: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            ZStack {
                RoundedRectangle(cornerRadius: Theme.cornerMedium, style: .continuous)
                    .fill(Theme.surface)
                RoundedRectangle(cornerRadius: Theme.cornerMedium, style: .continuous)
                    .strokeBorder(style: StrokeStyle(lineWidth: 1.5, dash: [6, 5]))
                    .foregroundStyle(Theme.accent.opacity(0.5))
                Image(systemName: "plus")
                    .font(.system(size: 30, weight: .semibold))
                    .foregroundStyle(Theme.accentSoft)
            }
            .frame(width: 150, height: 150)
            Text("New Playlist")
                .font(.system(.subheadline, design: .rounded).weight(.semibold))
                .foregroundStyle(Theme.textPrimary)
            Text(" ").font(.caption)
        }
    }
}

private struct VaultCardButtonStyle: ButtonStyle {
    let filled: Bool

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(.subheadline, design: .rounded).weight(.bold))
            .foregroundStyle(filled ? Theme.accentDeep : .white)
            .padding(.vertical, 11)
            .frame(maxWidth: .infinity)
            .background(Capsule().fill(filled ? Color.white : Color.white.opacity(0.15)))
            .scaleEffect(configuration.isPressed ? 0.96 : 1)
            .animation(.spring(response: 0.25, dampingFraction: 0.7), value: configuration.isPressed)
    }
}

private struct ImportingBanner: View {
    let count: Int
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 12) {
                ProgressView().tint(Theme.accentSoft)
                Text("Importing \(count) sound\(count == 1 ? "" : "s")…")
                    .font(.system(.subheadline, design: .rounded).weight(.semibold))
                    .foregroundStyle(Theme.textPrimary)
                Spacer()
                Image(systemName: "chevron.right")
                    .font(.caption.weight(.bold))
                    .foregroundStyle(Theme.textTertiary)
            }
            .vvCard(cornerRadius: Theme.cornerMedium, padding: 14)
        }
        .buttonStyle(PressableButtonStyle(scale: 0.98))
    }
}

/// The first-run card: explains the flow and starts an import.
private struct WelcomeCard: View {
    let action: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            ZStack {
                Circle().fill(Theme.accent.opacity(0.18)).frame(width: 72, height: 72)
                Image(systemName: "waveform")
                    .font(.system(size: 30, weight: .bold))
                    .foregroundStyle(Theme.accentGradient)
            }
            VStack(alignment: .leading, spacing: 6) {
                Text("Save your first sound")
                    .font(.vvDisplay(26))
                    .foregroundStyle(Theme.textPrimary)
                Text("Found a gym edit or a sped-up song that isn't on Spotify? Keep the exact audio here, and play it offline with your phone locked.")
                    .font(.subheadline)
                    .foregroundStyle(Theme.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            VStack(alignment: .leading, spacing: 10) {
                WelcomeStep(symbol: "square.and.arrow.down", text: "In TikTok: Share → Save video")
                WelcomeStep(symbol: "photo.on.rectangle.angled", text: "In VibeVault: tap + and choose the video")
                WelcomeStep(symbol: "airpodspro", text: "Lock your phone and enjoy")
            }
            Button("Import a Saved TikTok", action: action)
                .buttonStyle(PrimaryButtonStyle())
        }
        .vvCard(padding: 22)
    }
}

private struct WelcomeStep: View {
    let symbol: String
    let text: String

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: symbol)
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(Theme.accentSoft)
                .frame(width: 30, height: 30)
                .background(Circle().fill(Theme.surfaceElevated))
            Text(text)
                .font(.footnote.weight(.medium))
                .foregroundStyle(Theme.textPrimary.opacity(0.85))
        }
    }
}
