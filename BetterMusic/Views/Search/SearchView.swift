import SwiftData
import SwiftUI

/// Instant, offline search across sound titles, creators and playlists.
struct SearchView: View {
    @Environment(PlayerController.self) private var player
    @Environment(AppRouter.self) private var router
    @Query(sort: \Track.dateAdded, order: .reverse) private var tracks: [Track]
    @Query(sort: \Playlist.name) private var playlists: [Playlist]

    @State private var query = ""

    private var trimmedQuery: String { query.trimmingCharacters(in: .whitespacesAndNewlines) }

    private var matchingTracks: [Track] {
        guard !trimmedQuery.isEmpty else { return [] }
        let terms = trimmedQuery.split(separator: " ").map(String.init)
        return tracks.filter { track in
            let haystack = "\(track.title) \(track.creator)"
            return terms.allSatisfy { haystack.localizedStandardContains($0) }
        }
        .sorted { lhs, rhs in
            // Title matches first, then most played.
            let l = lhs.title.localizedStandardContains(trimmedQuery)
            let r = rhs.title.localizedStandardContains(trimmedQuery)
            if l != r { return l }
            return lhs.playCount > rhs.playCount
        }
    }

    private var matchingPlaylists: [Playlist] {
        guard !trimmedQuery.isEmpty else { return [] }
        return playlists.filter { $0.name.localizedStandardContains(trimmedQuery) }
    }

    private var creators: [String] {
        var seen = Set<String>()
        return tracks.compactMap { track in
            let name = track.creator.trimmingCharacters(in: .whitespaces)
            guard !name.isEmpty, seen.insert(name.lowercased()).inserted else { return nil }
            return name
        }
    }

    var body: some View {
        NavigationStack {
            List {
                if trimmedQuery.isEmpty {
                    browseContent
                } else if matchingTracks.isEmpty && matchingPlaylists.isEmpty {
                    EmptyStateView(symbol: "magnifyingglass",
                                   title: "No results",
                                   message: "Nothing in your library matches “\(trimmedQuery)”.")
                        .listRowBackground(Color.clear)
                        .listRowSeparator(.hidden)
                } else {
                    if !matchingPlaylists.isEmpty {
                        Section {
                            ForEach(matchingPlaylists) { playlist in
                                NavigationLink(value: playlist) {
                                    PlaylistRow(playlist: playlist, allTracks: tracks)
                                }
                                .listRowBackground(Color.clear)
                                .listRowSeparator(.hidden)
                            }
                        } header: {
                            ListSectionTitle("Playlists")
                        }
                    }
                    if !matchingTracks.isEmpty {
                        Section {
                            TrackListRows(tracks: matchingTracks)
                        } header: {
                            ListSectionTitle("Sounds")
                        }
                    }
                }
            }
            .listStyle(.plain)
            .scrollContentBackground(.hidden)
            .background(MusicBackground())
            .navigationTitle("Search")
            .searchable(text: $query,
                        placement: .navigationBarDrawer(displayMode: .always),
                        prompt: "Sounds, creators, playlists")
            .autocorrectionDisabled()
            .navigationDestination(for: Playlist.self) { PlaylistDetailView(playlist: $0) }
            .navigationDestination(for: LibraryRoute.self) { SmartListView(route: $0) }
        }
    }

    @ViewBuilder
    private var browseContent: some View {
        if tracks.isEmpty {
            EmptyStateView(symbol: "magnifyingglass",
                           title: "Search your library",
                           message: "Once you've saved some sounds, find them here by name or creator, even offline.",
                           actionTitle: "Add Sounds",
                           action: { router.showAdd = true })
                .listRowBackground(Color.clear)
                .listRowSeparator(.hidden)
        } else {
            if !creators.isEmpty {
                Section {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            ForEach(creators.prefix(20), id: \.self) { creator in
                                Button {
                                    query = creator
                                } label: {
                                    Text(creator)
                                        .font(.system(.subheadline, design: .rounded).weight(.semibold))
                                        .foregroundStyle(Theme.textPrimary)
                                        .padding(.horizontal, 14)
                                        .padding(.vertical, 8)
                                        .background(Capsule().fill(Theme.surfaceElevated))
                                        .overlay(Capsule().strokeBorder(Theme.stroke))
                                }
                                .buttonStyle(PressableButtonStyle())
                            }
                        }
                        .padding(.horizontal, 16)
                    }
                    .listRowInsets(EdgeInsets())
                    .listRowBackground(Color.clear)
                    .listRowSeparator(.hidden)
                } header: {
                    ListSectionTitle("Creators")
                }
            }
            Section {
                TrackListRows(tracks: Array(tracks.prefix(8)))
            } header: {
                ListSectionTitle("Recently Added")
            }
        }
    }
}

struct ListSectionTitle: View {
    let title: String
    init(_ title: String) { self.title = title }

    var body: some View {
        Text(title)
            .font(.musicDisplay(19))
            .foregroundStyle(Theme.textPrimary)
            .textCase(nil)
            .padding(.vertical, 4)
    }
}
