import SwiftData
import SwiftUI

/// Play and Shuffle buttons shown above a list of sounds.
struct PlayShuffleHeader: View {
    let tracks: [Track]
    @Environment(PlayerController.self) private var player

    var body: some View {
        HStack(spacing: 10) {
            Button {
                player.play(tracks, startingAt: 0, shuffle: false)
            } label: {
                Label("Play", systemImage: "play.fill")
            }
            .buttonStyle(PrimaryButtonStyle())

            Button {
                player.shufflePlay(tracks)
            } label: {
                Label("Shuffle", systemImage: "shuffle")
            }
            .buttonStyle(SecondaryButtonStyle())
        }
        .disabled(tracks.isEmpty)
        .opacity(tracks.isEmpty ? 0.5 : 1)
    }
}

/// Rows for a List: tap to play this list from that sound, swipe to like / queue / delete.
struct TrackListRows: View {
    let tracks: [Track]
    var playlist: Playlist? = nil
    /// Set to allow drag-to-reorder (playlists).
    var onMove: ((IndexSet, Int) -> Void)? = nil

    @Environment(PlayerController.self) private var player
    @Environment(AppRouter.self) private var router
    @Environment(\.modelContext) private var modelContext

    var body: some View {
        ForEach(tracks) { track in
            TrackRow(track: track, playlist: playlist) {
                player.play(track, in: tracks)
            }
            .listRowBackground(Color.clear)
            .listRowSeparator(.hidden)
            .listRowInsets(EdgeInsets(top: 7, leading: 18, bottom: 7, trailing: 6))
            .swipeActions(edge: .leading, allowsFullSwipe: true) {
                Button {
                    LibraryStore.toggleFavorite(track, context: modelContext)
                } label: {
                    Label(track.isFavorite ? "Unlike" : "Like",
                          systemImage: track.isFavorite ? "heart.slash.fill" : "heart.fill")
                }
                .tint(Theme.accent)

                Button {
                    player.playNext(track)
                } label: {
                    Label("Play Next", systemImage: "text.line.first.and.arrowtriangle.forward")
                }
                .tint(Color(hex: 0x4F46E5))
            }
            .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                if let playlist {
                    Button {
                        withAnimation {
                            playlist.remove(track.id)
                            LibraryStore.save(modelContext)
                        }
                    } label: {
                        Label("Remove", systemImage: "minus.circle.fill")
                    }
                    .tint(Theme.surfaceHighlight)
                } else {
                    Button(role: .destructive) {
                        router.requestDelete([track])
                    } label: {
                        Label("Delete", systemImage: "trash.fill")
                    }
                    .tint(Theme.danger)
                }
                Button {
                    router.addToPlaylist([track])
                } label: {
                    Label("Playlist", systemImage: "text.badge.plus")
                }
                .tint(Theme.accentDeep)
            }
        }
        .onMove(perform: onMove)
    }
}

/// "See all" lists from Home: Liked, Recently Added, Recently Played, On Repeat.
struct SmartListView: View {
    let route: LibraryRoute
    @Query(sort: \Track.dateAdded, order: .reverse) private var allTracks: [Track]

    private var title: String {
        switch route {
        case .liked: return "Liked Sounds"
        case .recentlyAdded: return "Recently Added"
        case .recentlyPlayed: return "Recently Played"
        case .mostPlayed: return "On Repeat"
        }
    }

    private var tracks: [Track] {
        switch route {
        case .liked:
            return allTracks.filter(\.isFavorite)
                .sorted { ($0.favoritedAt ?? $0.dateAdded) > ($1.favoritedAt ?? $1.dateAdded) }
        case .recentlyAdded:
            return allTracks
        case .recentlyPlayed:
            return allTracks.filter { $0.lastPlayedAt != nil }
                .sorted { ($0.lastPlayedAt ?? .distantPast) > ($1.lastPlayedAt ?? .distantPast) }
        case .mostPlayed:
            return allTracks.filter { $0.playCount > 0 }.sorted { $0.playCount > $1.playCount }
        }
    }

    var body: some View {
        let tracks = self.tracks
        List {
            Section {
                PlayShuffleHeader(tracks: tracks)
                    .listRowBackground(Color.clear)
                    .listRowSeparator(.hidden)
                    .listRowInsets(EdgeInsets(top: 8, leading: 16, bottom: 12, trailing: 16))
            }
            if tracks.isEmpty {
                EmptyStateView(symbol: route == .liked ? "heart" : "music.note",
                               title: "Nothing here yet",
                               message: route == .liked ? "Tap the heart on any sound to add it here." : "Play a few sounds and they'll show up here.")
                    .listRowBackground(Color.clear)
                    .listRowSeparator(.hidden)
            } else {
                TrackListRows(tracks: tracks)
            }
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .background(VaultBackground())
        .navigationTitle(title)
    }
}
