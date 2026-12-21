import SwiftData
import SwiftUI

enum LibrarySort: String, CaseIterable, Identifiable {
    case recentlyAdded = "Recently Added"
    case recentlyPlayed = "Recently Played"
    case title = "Title"
    case creator = "Creator"
    case mostPlayed = "Most Played"
    case length = "Length"

    var id: String { rawValue }

    var symbol: String {
        switch self {
        case .recentlyAdded: return "clock"
        case .recentlyPlayed: return "play.circle"
        case .title: return "textformat"
        case .creator: return "person"
        case .mostPlayed: return "flame"
        case .length: return "timer"
        }
    }

    func sorted(_ tracks: [Track]) -> [Track] {
        switch self {
        case .recentlyAdded:
            return tracks.sorted { $0.dateAdded > $1.dateAdded }
        case .recentlyPlayed:
            return tracks.sorted { ($0.lastPlayedAt ?? .distantPast) > ($1.lastPlayedAt ?? .distantPast) }
        case .title:
            return tracks.sorted { $0.title.localizedStandardCompare($1.title) == .orderedAscending }
        case .creator:
            return tracks.sorted {
                let order = $0.creator.localizedStandardCompare($1.creator)
                return order == .orderedSame
                    ? $0.title.localizedStandardCompare($1.title) == .orderedAscending
                    : order == .orderedAscending
            }
        case .mostPlayed:
            return tracks.sorted { $0.playCount > $1.playCount }
        case .length:
            return tracks.sorted { $0.playableDuration > $1.playableDuration }
        }
    }
}

struct LibraryView: View {
    enum Segment: String, CaseIterable, Identifiable {
        case sounds = "Sounds"
        case playlists = "Playlists"
        case liked = "Liked"
        var id: String { rawValue }
    }

    @Environment(AppRouter.self) private var router
    @Query(sort: \Track.dateAdded, order: .reverse) private var tracks: [Track]
    @Query(sort: Playlist.libraryOrder) private var playlists: [Playlist]

    @State private var segment: Segment = .sounds
    @AppStorage("vv.librarySort") private var sortRaw = LibrarySort.recentlyAdded.rawValue
    @State private var showNewPlaylist = false

    private var sort: LibrarySort { LibrarySort(rawValue: sortRaw) ?? .recentlyAdded }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Picker("Section", selection: $segment.animation(.snappy)) {
                        ForEach(Segment.allCases) { Text($0.rawValue).tag($0) }
                    }
                    .pickerStyle(.segmented)
                    .listRowBackground(Color.clear)
                    .listRowSeparator(.hidden)
                    .listRowInsets(EdgeInsets(top: 4, leading: 16, bottom: 8, trailing: 16))
                }

                switch segment {
                case .sounds: soundsContent
                case .playlists: playlistsContent
                case .liked: likedContent
                }
            }
            .listStyle(.plain)
            .scrollContentBackground(.hidden)
            .background(MusicBackground())
            .navigationTitle("Library")
            .toolbar {
                ToolbarItemGroup(placement: .topBarTrailing) {
                    if segment == .sounds && !tracks.isEmpty {
                        Menu {
                            Picker("Sort by", selection: $sortRaw) {
                                ForEach(LibrarySort.allCases) { option in
                                    Label(option.rawValue, systemImage: option.symbol).tag(option.rawValue)
                                }
                            }
                        } label: {
                            Image(systemName: "arrow.up.arrow.down")
                        }
                        .accessibilityLabel("Sort sounds")
                        .accessibilityValue(sort.rawValue)
                    }
                    Button {
                        if segment == .playlists { showNewPlaylist = true } else { router.showAdd = true }
                    } label: {
                        Image(systemName: "plus")
                    }
                    .accessibilityLabel(segment == .playlists ? "New playlist" : "Add sounds")
                }
            }
            .navigationDestination(for: Playlist.self) { PlaylistDetailView(playlist: $0) }
            .navigationDestination(for: LibraryRoute.self) { SmartListView(route: $0) }
            .sheet(isPresented: $showNewPlaylist) {
                PlaylistEditorSheet(mode: .create)
                    .presentationDetents([.medium])
                    .presentationBackground(Theme.background)
            }
        }
    }

    // MARK: Segments

    @ViewBuilder
    private var soundsContent: some View {
        if tracks.isEmpty {
            EmptyStateView(
                symbol: "waveform",
                title: "No sounds yet",
                message: "Import a TikTok you've saved, or an audio file, to start your library.",
                actionTitle: "Add Sounds",
                action: { router.showAdd = true }
            )
            .listRowBackground(Color.clear)
            .listRowSeparator(.hidden)
        } else {
            let sorted = sort.sorted(tracks)
            Section {
                PlayShuffleHeader(tracks: sorted)
                    .listRowBackground(Color.clear)
                    .listRowSeparator(.hidden)
                    .listRowInsets(EdgeInsets(top: 4, leading: 16, bottom: 10, trailing: 16))
                TrackListRows(tracks: sorted)
            } footer: {
                Text("\(tracks.count) sound\(tracks.count == 1 ? "" : "s") · sorted by \(sort.rawValue.lowercased())")
                    .font(.caption)
                    .foregroundStyle(Theme.textTertiary)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 12)
            }
        }
    }

    @ViewBuilder
    private var playlistsContent: some View {
        Button {
            showNewPlaylist = true
        } label: {
            HStack(spacing: 14) {
                ZStack {
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .fill(Theme.accent.opacity(0.18))
                    Image(systemName: "plus")
                        .font(.system(size: 20, weight: .bold))
                        .foregroundStyle(Theme.accentSoft)
                }
                .frame(width: 56, height: 56)
                Text("New Playlist")
                    .font(.system(.body, design: .rounded).weight(.semibold))
                    .foregroundStyle(Theme.textPrimary)
                Spacer()
            }
        }
        .buttonStyle(.plain)
        .listRowBackground(Color.clear)
        .listRowSeparator(.hidden)

        NavigationLink(value: LibraryRoute.liked) {
            HStack(spacing: 14) {
                ZStack {
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .fill(Theme.accentGradient)
                    Image(systemName: "heart.fill")
                        .font(.system(size: 20, weight: .bold))
                        .foregroundStyle(.white)
                }
                .frame(width: 56, height: 56)
                VStack(alignment: .leading, spacing: 3) {
                    Text("Liked Sounds")
                        .font(.system(.body, design: .rounded).weight(.semibold))
                        .foregroundStyle(Theme.textPrimary)
                    Text("\(tracks.filter(\.isFavorite).count) sounds")
                        .font(.footnote)
                        .foregroundStyle(Theme.textSecondary)
                }
            }
        }
        .listRowBackground(Color.clear)
        .listRowSeparator(.hidden)

        ForEach(playlists) { playlist in
            NavigationLink(value: playlist) {
                PlaylistRow(playlist: playlist, allTracks: tracks)
            }
            .listRowBackground(Color.clear)
            .listRowSeparator(.hidden)
            .swipeActions(edge: .leading) {
                PlaylistPinButton(playlist: playlist)
                    .tint(Theme.accentDeep)
            }
            .contextMenu { PlaylistPinButton(playlist: playlist) }
        }
    }

    @ViewBuilder
    private var likedContent: some View {
        let liked = tracks.filter(\.isFavorite)
            .sorted { ($0.favoritedAt ?? $0.dateAdded) > ($1.favoritedAt ?? $1.dateAdded) }
        if liked.isEmpty {
            EmptyStateView(symbol: "heart", title: "No liked sounds",
                           message: "Swipe right on a sound, or tap the heart in the player, to like it.")
                .listRowBackground(Color.clear)
                .listRowSeparator(.hidden)
        } else {
            Section {
                PlayShuffleHeader(tracks: liked)
                    .listRowBackground(Color.clear)
                    .listRowSeparator(.hidden)
                    .listRowInsets(EdgeInsets(top: 4, leading: 16, bottom: 10, trailing: 16))
                TrackListRows(tracks: liked)
            }
        }
    }
}

struct PlaylistRow: View {
    let playlist: Playlist
    let allTracks: [Track]

    var body: some View {
        let tracks = playlist.tracks(from: allTracks)
        HStack(spacing: 14) {
            PlaylistCoverView(playlist: playlist, tracks: tracks, cornerRadius: 10)
                .frame(width: 56, height: 56)
            VStack(alignment: .leading, spacing: 3) {
                Text(playlist.name)
                    .font(.system(.body, design: .rounded).weight(.semibold))
                    .foregroundStyle(Theme.textPrimary)
                    .lineLimit(1)
                HStack(spacing: 5) {
                    if playlist.isPinned {
                        Image(systemName: "pin.fill")
                            .foregroundStyle(Theme.accentSoft)
                            .accessibilityHidden(true)
                    }
                    Text("\(playlist.isPinned ? "Pinned" : "Playlist") · \(tracks.count) sound\(tracks.count == 1 ? "" : "s")")
                }
                .font(.footnote)
                .foregroundStyle(Theme.textSecondary)
            }
        }
        .contentShape(Rectangle())
    }
}
