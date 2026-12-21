import PhotosUI
import SwiftData
import SwiftUI

// MARK: - Create / edit playlist

struct PlaylistEditorSheet: View {
    enum Mode {
        case create
        case edit(Playlist)
    }

    let mode: Mode
    /// Tracks to put in a newly created playlist.
    var initialTracks: [Track] = []
    var onCreated: ((Playlist) -> Void)? = nil

    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss
    @Environment(AppRouter.self) private var router

    @State private var name = ""
    @State private var details = ""
    @State private var coverItem: PhotosPickerItem?
    @State private var newCover: UIImage?
    @State private var removeCover = false
    @FocusState private var nameFocused: Bool

    private var existing: Playlist? {
        if case .edit(let playlist) = mode { return playlist }
        return nil
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    HStack {
                        Spacer()
                        coverPreview
                            .frame(width: 130, height: 130)
                        Spacer()
                    }
                    .listRowBackground(Color.clear)

                    PhotosPicker(selection: $coverItem, matching: .images) {
                        Label(hasCover ? "Change Cover" : "Choose Cover", systemImage: "photo")
                    }
                    if hasCover {
                        Button(role: .destructive) {
                            newCover = nil
                            removeCover = true
                        } label: {
                            Label("Use Automatic Cover", systemImage: "square.grid.2x2")
                        }
                    }
                }

                Section("Name") {
                    TextField("My Gym Mix", text: $name)
                        .focused($nameFocused)
                        .submitLabel(.done)
                        .onSubmit(save)
                }
                Section("Description") {
                    TextField("Optional", text: $details, axis: .vertical)
                        .lineLimit(1...4)
                }
            }
            .scrollContentBackground(.hidden)
            .navigationTitle(existing == nil ? "New Playlist" : "Edit Playlist")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(existing == nil ? "Create" : "Save", action: save)
                        .fontWeight(.semibold)
                        .disabled(name.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
            .onAppear {
                if let existing {
                    name = existing.name
                    details = existing.details
                } else {
                    nameFocused = true
                }
            }
            .onChange(of: coverItem) { _, item in
                guard let item else { return }
                Task {
                    if let data = try? await item.loadTransferable(type: Data.self),
                       let image = UIImage(data: data) {
                        newCover = image
                        removeCover = false
                    }
                    coverItem = nil
                }
            }
        }
    }

    private var hasCover: Bool {
        newCover != nil || (existing?.coverFileName != nil && !removeCover)
    }

    @ViewBuilder
    private var coverPreview: some View {
        if let newCover {
            Image(uiImage: newCover)
                .resizable()
                .scaledToFill()
                .clipShape(RoundedRectangle(cornerRadius: Theme.cornerMedium, style: .continuous))
        } else if let existing, !removeCover {
            PlaylistCoverView(playlist: existing, tracks: [])
        } else {
            ZStack {
                RoundedRectangle(cornerRadius: Theme.cornerMedium, style: .continuous)
                    .fill(LinearGradient(colors: [Theme.accentDeep, Theme.surfaceElevated],
                                         startPoint: .topLeading, endPoint: .bottomTrailing))
                Image(systemName: "music.note.list")
                    .font(.system(size: 40, weight: .semibold))
                    .foregroundStyle(Theme.accentPale)
            }
        }
    }

    private func save() {
        let trimmedName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedName.isEmpty else { return }
        let trimmedDetails = details.trimmingCharacters(in: .whitespacesAndNewlines)

        if let existing {
            existing.name = trimmedName
            existing.details = trimmedDetails
            existing.updatedAt = Date()
            if let newCover {
                LibraryStore.setCover(newCover, for: existing, context: modelContext)
            } else if removeCover {
                LibraryStore.removeCover(for: existing, context: modelContext)
            }
            LibraryStore.save(modelContext)
        } else {
            let playlist = LibraryStore.createPlaylist(named: trimmedName, with: initialTracks, context: modelContext)
            playlist.details = trimmedDetails
            if let newCover {
                LibraryStore.setCover(newCover, for: playlist, context: modelContext)
            }
            LibraryStore.save(modelContext)
            router.showToast("Created “\(playlist.name)”", symbol: "music.note.list")
            onCreated?(playlist)
        }
        dismiss()
    }
}

// MARK: - Add these tracks to playlists

/// Opened from "Add to Playlist…": tap a playlist to add or remove the sounds.
struct AddToPlaylistSheet: View {
    let tracks: [Track]

    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss
    @Query(sort: \Playlist.updatedAt, order: .reverse) private var playlists: [Playlist]
    @Query private var allTracks: [Track]
    @State private var showCreate = false

    var body: some View {
        NavigationStack {
            List {
                Button {
                    showCreate = true
                } label: {
                    HStack(spacing: 14) {
                        ZStack {
                            RoundedRectangle(cornerRadius: 10, style: .continuous)
                                .fill(Theme.accent.opacity(0.18))
                            Image(systemName: "plus")
                                .font(.system(size: 20, weight: .bold))
                                .foregroundStyle(Theme.accentSoft)
                        }
                        .frame(width: 52, height: 52)
                        Text("New Playlist")
                            .font(.system(.body, design: .rounded).weight(.semibold))
                            .foregroundStyle(Theme.textPrimary)
                    }
                }
                .listRowBackground(Color.clear)

                ForEach(playlists) { playlist in
                    let containsAll = tracks.allSatisfy { playlist.contains($0) }
                    Button {
                        withAnimation(.snappy) {
                            if containsAll {
                                tracks.forEach { playlist.remove($0.id) }
                            } else {
                                playlist.add(tracks)
                            }
                            LibraryStore.save(modelContext)
                        }
                    } label: {
                        HStack {
                            PlaylistRow(playlist: playlist, allTracks: allTracks)
                            Spacer()
                            Image(systemName: containsAll ? "checkmark.circle.fill" : "circle")
                                .font(.system(size: 22))
                                .foregroundStyle(containsAll ? Theme.accent : Theme.textTertiary)
                                .contentTransition(.symbolEffect(.replace))
                        }
                    }
                    .buttonStyle(.plain)
                    .listRowBackground(Color.clear)
                    .sensoryFeedback(.selection, trigger: containsAll)
                }
            }
            .listStyle(.plain)
            .scrollContentBackground(.hidden)
            .navigationTitle(tracks.count == 1 ? "Add to Playlist" : "Add \(tracks.count) Sounds")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }.fontWeight(.semibold)
                }
            }
            .sheet(isPresented: $showCreate) {
                PlaylistEditorSheet(mode: .create, initialTracks: tracks) { _ in
                    dismiss()
                }
                .presentationDetents([.medium])
                .presentationBackground(Theme.background)
            }
        }
    }
}

// MARK: - Pick sounds to add to one playlist

struct AddSoundsToPlaylistSheet: View {
    let playlist: Playlist

    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss
    @Query(sort: \Track.dateAdded, order: .reverse) private var tracks: [Track]
    @State private var selection = Set<UUID>()
    @State private var query = ""

    private var filtered: [Track] {
        let q = query.trimmingCharacters(in: .whitespaces)
        guard !q.isEmpty else { return tracks }
        return tracks.filter { "\($0.title) \($0.creator)".localizedStandardContains(q) }
    }

    var body: some View {
        NavigationStack {
            List {
                if tracks.isEmpty {
                    EmptyStateView(symbol: "waveform", title: "No sounds yet",
                                   message: "Import some sounds first, then add them here.")
                        .listRowBackground(Color.clear)
                }
                ForEach(filtered) { track in
                    let already = playlist.contains(track)
                    let selected = selection.contains(track.id)
                    Button {
                        guard !already else { return }
                        if selected { selection.remove(track.id) } else { selection.insert(track.id) }
                    } label: {
                        HStack(spacing: 12) {
                            ArtworkView(track: track, cornerRadius: 8, maxPixel: 160)
                                .frame(width: 46, height: 46)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(track.title)
                                    .font(.system(.subheadline, design: .rounded).weight(.semibold))
                                    .foregroundStyle(Theme.textPrimary)
                                    .lineLimit(1)
                                Text(already ? "Already in playlist" : track.displayCreator)
                                    .font(.caption)
                                    .foregroundStyle(Theme.textSecondary)
                                    .lineLimit(1)
                            }
                            Spacer()
                            Image(systemName: already || selected ? "checkmark.circle.fill" : "circle")
                                .font(.system(size: 22))
                                .foregroundStyle(already ? Theme.textTertiary : (selected ? Theme.accent : Theme.textTertiary))
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .listRowBackground(Color.clear)
                }
            }
            .listStyle(.plain)
            .scrollContentBackground(.hidden)
            .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always), prompt: "Search your sounds")
            .navigationTitle("Add to \(playlist.name)")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(selection.isEmpty ? "Add" : "Add \(selection.count)") {
                        let chosen = tracks.filter { selection.contains($0.id) }
                        playlist.add(chosen)
                        LibraryStore.save(modelContext)
                        dismiss()
                    }
                    .fontWeight(.semibold)
                    .disabled(selection.isEmpty)
                }
            }
        }
    }
}
