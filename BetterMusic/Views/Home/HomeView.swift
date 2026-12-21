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
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(AppRouter.self) private var router
    @Environment(ImportCenter.self) private var importCenter

    @Query(sort: \Track.dateAdded, order: .reverse) private var tracks: [Track]
    @Query(sort: Playlist.libraryOrder) private var playlists: [Playlist]

    @State private var showNewPlaylist = false

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    header

                    if importCenter.hasActiveJobs {
                        ImportingBanner(count: importCenter.activeCount) { router.showAdd = true }
                    }

                    PasteLinkBanner()

                    let pins = playlists.prefix(while: { $0.isPinned })
                    if !tracks.isEmpty { libraryCard }
                    if !pins.isEmpty { pinnedPlaylists(pins) }

                    if tracks.isEmpty {
                        welcome
                    } else {
                        shelf("Recently Added", route: .recentlyAdded, items: tracks)
                        let history = recentlyPlayed
                        if tracks.count > 1 && !history.isEmpty { recentGrid(history) }
                        let liked = favorites
                        if !liked.isEmpty { shelf("Liked Sounds", route: .liked, items: liked) }
                        playlistsSection(playlists.dropFirst(pins.count))
                        let top = mostPlayed
                        if top.count >= 3 { mostPlayedSection(top) }
                    }
                }
                .padding(.horizontal, 20)
                .padding(.top, 10)
                .padding(.bottom, 24)
            }
            .background(MusicBackground())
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
        HStack(spacing: 10) {
            Image("MusicMark")
                .resizable()
                .frame(width: 36, height: 36)
                .foregroundStyle(Theme.accentGradient)
                .accessibilityHidden(true)
            Text("BetterMusic")
                .foregroundStyle(Theme.textPrimary)
                .font(.musicDisplay(25, weight: .heavy))
                .tracking(-0.9)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
                .accessibilityAddTraits(.isHeader)
            Spacer(minLength: 0)
            Button { router.showSettings = true } label: {
                Image(systemName: "gearshape")
                    .font(.system(size: 19, weight: .medium))
                    .frame(width: 44, height: 44)
                    .background(.white.opacity(0.07), in: Circle())
            }
            .accessibilityLabel("Settings")
            if !tracks.isEmpty {
                Button { router.showAdd = true } label: {
                    Label("Add", systemImage: "plus")
                        .font(.system(.subheadline, design: .rounded, weight: .bold))
                        .foregroundStyle(Theme.background)
                        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
                        .padding(.horizontal, 16)
                        .frame(minHeight: 44)
                        .background(Theme.accentSoft, in: Capsule())
                }
                .accessibilityLabel("Add sounds")
            }
        }
        .foregroundStyle(.white)
        .buttonStyle(PressableButtonStyle())
    }

    private var welcome: some View {
        VStack(spacing: 26) {
            RecordSleeve()
                .frame(maxWidth: 295)
                .background {
                    RadialGradient(colors: [Theme.accent.opacity(0.35), .clear],
                                   center: .center, startRadius: 0, endRadius: 192)
                        .frame(width: 400, height: 400)
                }
                .overlay(alignment: .topTrailing) {
                    Image(systemName: "sparkle")
                        .font(.system(size: 23))
                        .foregroundStyle(Theme.accentPale)
                        .offset(x: -21, y: 2)
                }
            VStack(spacing: 9) {
                (Text("Your sounds, ") + Text("offline.").foregroundColor(Theme.accentSoft))
                    .font(.musicDisplay(34, weight: .heavy))
                    .tracking(-1.1)
                    .minimumScaleFactor(0.85)
                    .accessibilityAddTraits(.isHeader)
                Text("Save audio from videos and files to play anytime, even with your screen locked.")
                    .font(.system(.subheadline, design: .rounded))
                    .foregroundStyle(Theme.textSecondary)
                    .lineSpacing(3)
                    .frame(maxWidth: 310)
            }
            .multilineTextAlignment(.center)
            ImportSources(isHome: true)
        }
        .frame(maxWidth: .infinity)
    }

    private var libraryCard: some View {
        VStack(alignment: .leading, spacing: 18) {
            VStack(alignment: .leading, spacing: 5) {
                Text("All sounds")
                    .font(.musicDisplay(29, weight: .heavy))
                    .tracking(-0.8)
                Text("\(tracks.count) sound\(tracks.count == 1 ? "" : "s") · \(totalDuration.friendlyLength)")
                    .font(.footnote.weight(.medium))
                    .foregroundStyle(.white.opacity(0.76))
                    .frame(maxWidth: typeSize.isAccessibilitySize ? .infinity : 166, alignment: .leading)
            }
            HStack(spacing: 10) {
                Button {
                    player.play(tracks, startingAt: 0, shuffle: false)
                } label: {
                    Label("Play all", systemImage: "play.fill")
                        .font(.system(.subheadline, design: .rounded, weight: .bold))
                        .foregroundStyle(Theme.background)
                        .padding(.horizontal, 17)
                        .padding(.vertical, 9)
                        .frame(minHeight: 44)
                        .background(Theme.textPrimary, in: Capsule())
                        .dynamicTypeSize(...DynamicTypeSize.accessibility2)
                }
                Button { player.shufflePlay(tracks) } label: {
                    Image(systemName: "shuffle")
                        .font(.system(size: 18, weight: .bold))
                        .frame(width: 44, height: 44)
                        .background(.white.opacity(0.15), in: Circle())
                }
                .accessibilityLabel("Shuffle all sounds")
            }
            .buttonStyle(PressableButtonStyle())
        }
        .foregroundStyle(.white)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(20)
        .background {
            if !typeSize.isAccessibilitySize {
                GeometryReader { geo in
                    let space = max(0, geo.size.width - (typeSize > .large ? 218 : 194))
                    RecordSleeve()
                        .frame(width: min(194, space + 20))
                        .position(x: geo.size.width - space / 2 + 10, y: geo.size.height / 2 + 4)
                }
            }
        }
        .background(LinearGradient(colors: [Color(hex: 0x5F261B), Color(hex: 0xD35F28)],
                                   startPoint: .bottomLeading, endPoint: .topTrailing))
        .clipShape(.rect(cornerRadius: Theme.cornerLarge))
        .overlay(RoundedRectangle(cornerRadius: Theme.cornerLarge).strokeBorder(Theme.stroke))
    }

    private func recentGrid(_ items: [Track]) -> some View {
        VStack(spacing: 12) {
            SectionHeader(title: "Recently Played") {
                NavigationLink(value: LibraryRoute.recentlyPlayed) { SeeAllLabel() }
            }
            LazyVGrid(columns: [GridItem(.adaptive(minimum: typeSize > .xLarge ? 240 : 155), spacing: 10)], spacing: 10) {
                ForEach(items.prefix(6)) { track in
                    QuickTile(track: track) { player.play(track, in: items) }
                }
            }
        }
    }

    private func shelf(_ title: String, route: LibraryRoute, items: [Track]) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionHeader(title: title) {
                NavigationLink(value: route) { SeeAllLabel() }
            }
            if items.count == 1, let only = items.first {
                TrackRow(track: only) { player.play(only, in: items) }
            } else {
                ScrollView(.horizontal, showsIndicators: false) {
                    LazyHStack(spacing: 14) {
                        ForEach(items.prefix(12)) { track in
                            TrackCard(track: track) { player.play(track, in: items) }
                        }
                    }
                    .scrollTargetLayout()
                }
                .scrollTargetBehavior(.viewAligned)
                .scrollClipDisabled()
            }
        }
    }

    private func pinnedPlaylists(_ pins: ArraySlice<Playlist>) -> some View {
        ScrollView(.horizontal, showsIndicators: false) {
            LazyHStack(spacing: 12) {
                ForEach(pins) { playlist in
                    NavigationLink(value: playlist) {
                        HStack {
                            PlaylistRow(playlist: playlist, allTracks: tracks)
                            Spacer(minLength: 4)
                            Image(systemName: "chevron.right")
                                .font(.footnote.bold())
                                .foregroundStyle(Theme.textTertiary)
                                .padding(.trailing, 6)
                        }
                        .musicCard(cornerRadius: 18, padding: 10)
                        .containerRelativeFrame(.horizontal) { width, _ in
                            pins.count == 1 ? width : width * 0.82
                        }
                    }
                    .buttonStyle(PressableButtonStyle(scale: 0.98))
                    .contextMenu { PlaylistPinButton(playlist: playlist) }
                }
            }
            .scrollTargetLayout()
        }
        .scrollTargetBehavior(.viewAligned)
        .scrollClipDisabled()
    }

    private func playlistsSection(_ playlists: ArraySlice<Playlist>) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionHeader(title: playlists.isEmpty ? "Playlists" : "Your Playlists") {
                Button { showNewPlaylist = true } label: {
                    Label(playlists.isEmpty ? "New playlist" : "New", systemImage: "plus")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Theme.accentSoft)
                }
                .accessibilityLabel("New playlist")
            }
            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(alignment: .top, spacing: 14) {
                    ForEach(playlists) { playlist in
                        NavigationLink(value: playlist) {
                            PlaylistCard(playlist: playlist, allTracks: tracks)
                        }
                        .buttonStyle(PressableButtonStyle())
                        .contextMenu { PlaylistPinButton(playlist: playlist) }
                    }
                }
            }
            .scrollClipDisabled()
        }
    }

    private func mostPlayedSection(_ items: [Track]) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            SectionHeader(title: "On Repeat", subtitle: "Your most played sounds") {
                NavigationLink(value: LibraryRoute.mostPlayed) { SeeAllLabel() }
            }
            VStack(spacing: 4) {
                ForEach(Array(items.prefix(5).enumerated()), id: \.element.id) { index, track in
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
}

// MARK: - Home components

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
                        .padding(.trailing, 4)
                }
            }
            .padding(.trailing, 6)
            .frame(minHeight: 54)
            .background(Theme.surface)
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
                    Text(track.creator.isEmpty ? track.source.label : track.creator)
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
            .musicCard(cornerRadius: Theme.cornerMedium, padding: 14)
        }
        .buttonStyle(PressableButtonStyle(scale: 0.98))
    }
}

/// The record sleeve stays local and scales with the available width.
private struct RecordSleeve: View {
    var body: some View {
        GeometryReader { geo in
            let side = geo.size.width * 0.6
            HStack(spacing: 0) {
                sleeve(side: side)
                    .frame(width: side, height: side)
                    .rotationEffect(.degrees(-10))
                    .shadow(color: .black.opacity(0.65), radius: side * 0.06, x: side * 0.03, y: side * 0.05)
                    .zIndex(1)
                disc
                    .frame(width: side * 0.98, height: side * 0.98)
                    .padding(.leading, -side * 0.4)
            }
            .position(x: geo.size.width * 0.52, y: geo.size.height * 0.5)
        }
        .aspectRatio(1.4, contentMode: .fit)
        .accessibilityHidden(true)
    }

    private func sleeve(side: CGFloat) -> some View {
        let shape = RoundedRectangle(cornerRadius: side * 0.045)
        return Image(uiImage: GeneratedArtwork.sleeve)
            .resizable()
            .overlay(alignment: .topLeading) {
                Image("MusicMark")
                    .resizable()
                    .frame(width: side * 0.15, height: side * 0.15)
                    .padding(side * 0.075)
            }
            .overlay(alignment: .bottomTrailing) {
                HStack(spacing: side * 0.008) {
                    ForEach(0..<15) { i in
                        Rectangle().frame(width: side * (i.isMultiple(of: 3) ? 0.012 : 0.005))
                    }
                }
                .frame(height: side * 0.06)
                .padding(side * 0.07)
            }
            .foregroundStyle(.white.opacity(0.88))
            .clipShape(shape)
            .overlay(shape.strokeBorder(.white.opacity(0.28), lineWidth: 1))
    }

    private var disc: some View {
        ZStack {
            Circle()
                .fill(AngularGradient(colors: [
                    Color(hex: 0x0D0C0B), Color(hex: 0x544C46), .black,
                    Color(hex: 0x292727), .black, Color(hex: 0x656261),
                    .black, Color(hex: 0x1A1817), Color(hex: 0x837E7A),
                    Color(hex: 0x1A1917), .black, Color(hex: 0x0D0C0B)
                ], center: .center))
                .overlay(Circle().strokeBorder(.white.opacity(0.32)))
            Canvas { context, size in
                let bounds = CGRect(origin: .zero, size: size)
                for index in 1...29 {
                    let inset = size.width * CGFloat(index) * 0.01
                    let groove = Path(ellipseIn: bounds.insetBy(dx: inset, dy: inset))
                    let bright = index.isMultiple(of: 6)
                    context.stroke(groove, with: .color(.white.opacity(bright ? 0.21 : 0.09)),
                                   lineWidth: bright ? 0.8 : 0.45)
                }
            }
            Circle()
                .fill(LinearGradient(colors: [Theme.accentPale, Theme.accent, Theme.accentDeep],
                                     startPoint: .topLeading, endPoint: .bottomTrailing))
                .scaleEffect(0.37)
            Circle().stroke(.white.opacity(0.6), lineWidth: 2).scaleEffect(0.31)
            Circle().fill(Theme.background).scaleEffect(0.055)
        }
    }
}
