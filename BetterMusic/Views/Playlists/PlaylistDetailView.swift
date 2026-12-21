import SwiftData
import SwiftUI

struct PlaylistDetailView: View {
    let playlist: Playlist

    @Environment(PlayerController.self) private var player
    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss
    @Query(sort: \Track.dateAdded, order: .reverse) private var allTracks: [Track]

    @State private var showEditor = false
    @State private var showAddSounds = false
    @State private var confirmDelete = false
    @State private var editMode: EditMode = .inactive

    private var tracks: [Track] { playlist.tracks(from: allTracks) }

    var body: some View {
        let tracks = self.tracks
        List {
            Section {
                header(tracks: tracks)
                    .listRowBackground(Color.clear)
                    .listRowSeparator(.hidden)
                    .listRowInsets(EdgeInsets(top: 0, leading: 16, bottom: 12, trailing: 16))
            }

            if tracks.isEmpty {
                EmptyStateView(symbol: "music.note.list",
                               title: "This playlist is empty",
                               message: "Add sounds from your library to start listening.",
                               actionTitle: "Add Sounds",
                               action: { showAddSounds = true })
                    .listRowBackground(Color.clear)
                    .listRowSeparator(.hidden)
            } else {
                TrackListRows(tracks: tracks, playlist: playlist) { source, destination in
                    playlist.move(fromOffsets: source, toOffset: destination)
                    LibraryStore.save(modelContext)
                }

                Button {
                    showAddSounds = true
                } label: {
                    Label("Add Sounds", systemImage: "plus.circle.fill")
                        .font(.system(.subheadline, design: .rounded).weight(.semibold))
                        .foregroundStyle(Theme.accentSoft)
                }
                .listRowBackground(Color.clear)
                .listRowSeparator(.hidden)
                .padding(.vertical, 6)
            }
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .background(MusicBackground())
        .environment(\.editMode, $editMode)
        .navigationTitle(editMode.isEditing ? "Reorder" : "")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItemGroup(placement: .topBarTrailing) {
                if editMode.isEditing {
                    Button("Done") { withAnimation { editMode = .inactive } }
                        .fontWeight(.semibold)
                } else {
                    PlaylistPinButton(playlist: playlist)
                        .labelStyle(.iconOnly)
                    Menu {
                        Button { showAddSounds = true } label: {
                            Label("Add Sounds", systemImage: "plus")
                        }
                        Button { showEditor = true } label: {
                            Label("Edit Details", systemImage: "pencil")
                        }
                        if tracks.count > 1 {
                            Button { withAnimation { editMode = .active } } label: {
                                Label("Reorder", systemImage: "arrow.up.arrow.down")
                            }
                        }
                        Divider()
                        Button(role: .destructive) { confirmDelete = true } label: {
                            Label("Delete Playlist", systemImage: "trash")
                        }
                    } label: {
                        Image(systemName: "ellipsis.circle")
                    }
                }
            }
        }
        .sheet(isPresented: $showEditor) {
            PlaylistEditorSheet(mode: .edit(playlist))
                .presentationDetents([.medium, .large])
                .presentationBackground(Theme.background)
        }
        .sheet(isPresented: $showAddSounds) {
            AddSoundsToPlaylistSheet(playlist: playlist)
                .presentationBackground(Theme.background)
        }
        .confirmationDialog("Delete “\(playlist.name)”?", isPresented: $confirmDelete, titleVisibility: .visible) {
            Button("Delete Playlist", role: .destructive) {
                dismiss()
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) {
                    LibraryStore.deletePlaylist(playlist, context: modelContext)
                }
            }
        } message: {
            Text("The sounds stay in your library.")
        }
    }

    private func header(tracks: [Track]) -> some View {
        VStack(spacing: 14) {
            PlaylistCoverView(playlist: playlist, tracks: tracks, cornerRadius: Theme.cornerLarge)
                .frame(width: 210, height: 210)
                .shadow(color: .black.opacity(0.5), radius: 24, y: 14)
                .padding(.top, 8)

            VStack(spacing: 6) {
                Text(playlist.name)
                    .font(.musicDisplay(26))
                    .foregroundStyle(Theme.textPrimary)
                    .multilineTextAlignment(.center)
                if !playlist.details.isEmpty {
                    Text(playlist.details)
                        .font(.subheadline)
                        .foregroundStyle(Theme.textSecondary)
                        .multilineTextAlignment(.center)
                }
                Text("\(tracks.count) sound\(tracks.count == 1 ? "" : "s") · \(tracks.reduce(0) { $0 + $1.playableDuration }.friendlyLength)")
                    .font(.caption)
                    .foregroundStyle(Theme.textTertiary)
            }

            PlayShuffleHeader(tracks: tracks)
                .padding(.top, 4)
        }
        .frame(maxWidth: .infinity)
    }
}

struct PlaylistPinButton: View {
    let playlist: Playlist
    @Environment(\.modelContext) private var modelContext
    @Environment(AppRouter.self) private var router

    var body: some View {
        Button {
            let previous = playlist.pinnedAt
            playlist.pinnedAt = previous == nil ? Date() : nil
            do {
                try modelContext.save()
                router.showToast(playlist.isPinned ? "Pinned to Home" : "Playlist unpinned",
                                 symbol: playlist.isPinned ? "pin.fill" : "pin.slash")
            } catch {
                playlist.pinnedAt = previous
                router.showToast("Couldn’t save pin changes", symbol: "exclamationmark.circle")
            }
        } label: {
            Label(playlist.isPinned ? "Unpin playlist" : "Pin playlist",
                  systemImage: playlist.isPinned ? "pin.fill" : "pin")
        }
    }
}
