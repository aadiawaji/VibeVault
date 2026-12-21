import PhotosUI
import SwiftData
import SwiftUI

/// Edit a sound: name, creator, artwork, and a non-destructive trim
/// (for example to cut the logo outro at the end of saved TikToks).
struct EditTrackView: View {
    let track: Track

    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss
    @Environment(PlayerController.self) private var player
    @Environment(AppRouter.self) private var router

    @State private var title = ""
    @State private var creator = ""
    @State private var trimStart: Double = 0
    @State private var trimEnd: Double = 0
    @State private var artworkItem: PhotosPickerItem?
    @State private var pendingArtwork: UIImage?
    @State private var removeArtwork = false
    @State private var loaded = false
    @State private var fileSize: String = ""
    @State private var originalTrimStart: Double = 0
    @State private var originalTrimEnd: Double?
    @State private var didPreview = false

    private var duration: Double { max(track.duration, 0.1) }

    var body: some View {
        NavigationStack {
            Form {
                artworkSection
                detailsSection
                trimSection
                infoSection
                Section {
                    Button(role: .destructive) {
                        dismiss()
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) {
                            router.requestDelete([track])
                        }
                    } label: {
                        Label("Delete Sound", systemImage: "trash")
                    }
                }
            }
            .scrollContentBackground(.hidden)
            .background(MusicBackground())
            .navigationTitle("Edit Sound")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel", action: cancel)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save", action: save)
                        .fontWeight(.semibold)
                        .disabled(title.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
            .onAppear(perform: load)
            .interactiveDismissDisabled(didPreview)
            .onChange(of: artworkItem) { _, item in
                guard let item else { return }
                Task {
                    if let data = try? await item.loadTransferable(type: Data.self),
                       let image = UIImage(data: data) {
                        pendingArtwork = image
                        removeArtwork = false
                    }
                    artworkItem = nil
                }
            }
        }
    }

    // MARK: Sections

    private var artworkSection: some View {
        Section {
            HStack {
                Spacer()
                Group {
                    if let pendingArtwork {
                        Image(uiImage: pendingArtwork)
                            .resizable()
                            .scaledToFill()
                            .clipShape(RoundedRectangle(cornerRadius: Theme.cornerMedium, style: .continuous))
                    } else {
                        ArtworkView(fileName: removeArtwork ? nil : track.artworkFileName,
                                    seed: track.id, cornerRadius: Theme.cornerMedium, maxPixel: 600)
                    }
                }
                .frame(width: 160, height: 160)
                .shadow(color: .black.opacity(0.4), radius: 14, y: 8)
                Spacer()
            }
            .listRowBackground(Color.clear)

            PhotosPicker(selection: $artworkItem, matching: .images) {
                Label("Choose Artwork from Photos", systemImage: "photo")
            }
            if pendingArtwork != nil || (track.artworkFileName != nil && !removeArtwork) {
                Button(role: .destructive) {
                    pendingArtwork = nil
                    removeArtwork = true
                } label: {
                    Label("Use Generated Artwork", systemImage: "sparkles")
                }
            }
        }
    }

    private var detailsSection: some View {
        Section("Details") {
            TextField("Title", text: $title)
                .font(.system(.body, design: .rounded).weight(.semibold))
            TextField("Creator (e.g. @gymedits)", text: $creator)
                .textInputAutocapitalization(.never)
        }
    }

    private var trimSection: some View {
        Section {
            VStack(alignment: .leading, spacing: 14) {
                TrimBar(duration: duration, start: trimStart, end: trimEnd)
                    .frame(height: 34)

                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        Text("Start")
                        Spacer()
                        Text(trimStart.mmss).monospacedDigit().foregroundStyle(Theme.textSecondary)
                    }
                    .font(.subheadline)
                    Slider(value: Binding(
                        get: { trimStart },
                        set: { trimStart = min($0, trimEnd - 1) }
                    ), in: 0...duration)
                }

                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        Text("End")
                        Spacer()
                        Text(trimEnd.mmss).monospacedDigit().foregroundStyle(Theme.textSecondary)
                    }
                    .font(.subheadline)
                    Slider(value: Binding(
                        get: { trimEnd },
                        set: { trimEnd = max($0, trimStart + 1) }
                    ), in: 0...duration)
                }

                HStack(spacing: 8) {
                    TrimChip(title: "Cut last 3s", symbol: "scissors") {
                        trimEnd = max(trimStart + 1, duration - 3)
                    }
                    TrimChip(title: "Cut last 5s", symbol: "scissors") {
                        trimEnd = max(trimStart + 1, duration - 5)
                    }
                    TrimChip(title: "Reset", symbol: "arrow.uturn.backward") {
                        trimStart = 0
                        trimEnd = duration
                    }
                }

                HStack(spacing: 8) {
                    PreviewButton(title: "Preview Start", symbol: "play.fill") {
                        applyTrim()
                        didPreview = true
                        player.preview(track, from: 0)
                    }
                    PreviewButton(title: "Preview End", symbol: "forward.end.fill") {
                        applyTrim()
                        didPreview = true
                        player.preview(track, from: max(0, (trimEnd - trimStart) - 6))
                    }
                }
            }
            .padding(.vertical, 6)
        } header: {
            Text("Trim")
        } footer: {
            Text("Trimming never changes the saved file, so you can undo it at any time. Videos imported with Remove TikTok ending on are already cut before the logo jingle. For older sounds, “Cut last 3s” or “Cut last 5s” removes it.")
        }
    }

    private var infoSection: some View {
        Section("Info") {
            infoRow("Length", track.duration.mmss)
            if track.isTrimmed || abs(trimEnd - trimStart - track.duration) > 0.05 {
                infoRow("Plays for", max(0, trimEnd - trimStart).mmss)
            }
            infoRow("Source", track.source.label)
            infoRow("Added", track.dateAdded.formatted(date: .abbreviated, time: .shortened))
            infoRow("Plays", "\(track.playCount)")
            infoRow("Format", track.audioFileName.split(separator: ".").last.map { String($0).uppercased() } ?? "—")
            if !fileSize.isEmpty { infoRow("File size", fileSize) }
            if let url = track.sourceURL {
                Link(destination: url) {
                    Label("Open original on TikTok", systemImage: "arrow.up.right.square")
                }
            }
        }
    }

    private func infoRow(_ label: String, _ value: String) -> some View {
        HStack {
            Text(label)
            Spacer()
            Text(value).foregroundStyle(Theme.textSecondary)
        }
    }

    // MARK: Actions

    private func load() {
        guard !loaded else { return }
        loaded = true
        title = track.title
        creator = track.creator
        trimStart = track.trimStart
        trimEnd = track.trimEnd ?? duration
        originalTrimStart = track.trimStart
        originalTrimEnd = track.trimEnd
        if let size = try? track.audioURL.resourceValues(forKeys: [.fileSizeKey]).fileSize {
            fileSize = ByteCountFormatter.string(fromByteCount: Int64(size), countStyle: .file)
        }
    }

    /// Writes the trim to the model (also used for previews).
    private func applyTrim() {
        track.trimStart = max(0, min(trimStart, duration - 1))
        track.trimEnd = trimEnd >= duration - 0.05 ? nil : trimEnd
        player.trackDidChange(track)
    }

    /// Undoes any trim that was applied for a preview.
    private func cancel() {
        if didPreview {
            track.trimStart = originalTrimStart
            track.trimEnd = originalTrimEnd
            player.trackDidChange(track)
        }
        dismiss()
    }

    private func save() {
        let newTitle = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !newTitle.isEmpty else { return }
        track.title = newTitle
        track.creator = creator.trimmingCharacters(in: .whitespacesAndNewlines)
        applyTrim()
        if let pendingArtwork {
            LibraryStore.setArtwork(pendingArtwork, for: track, context: modelContext)
        } else if removeArtwork {
            LibraryStore.removeArtwork(for: track, context: modelContext)
        }
        LibraryStore.save(modelContext)
        player.trackDidChange(track)
        dismiss()
    }
}

/// Shows the kept range of the sound.
private struct TrimBar: View {
    let duration: Double
    let start: Double
    let end: Double

    var body: some View {
        GeometryReader { geo in
            let w = geo.size.width
            let s = CGFloat(start / duration) * w
            let e = CGFloat(end / duration) * w
            ZStack(alignment: .leading) {
                // A decorative waveform.
                HStack(alignment: .center, spacing: 2) {
                    ForEach(0..<48, id: \.self) { i in
                        Capsule()
                            .fill(Color.white.opacity(0.25))
                            .frame(height: geo.size.height * (0.25 + 0.75 * abs(sin(Double(i) * 0.7) * cos(Double(i) * 0.23))))
                    }
                }
                Rectangle()
                    .fill(Theme.accent.opacity(0.35))
                    .frame(width: max(0, e - s))
                    .offset(x: s)
                    .overlay(alignment: .leading) {
                        Rectangle().fill(Theme.accentPale).frame(width: 2).offset(x: s)
                    }
                    .overlay(alignment: .leading) {
                        Rectangle().fill(Theme.accentPale).frame(width: 2).offset(x: e - 2)
                    }
            }
            .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
        }
        .animation(.snappy, value: start)
        .animation(.snappy, value: end)
    }
}

/// Inside a Form row, buttons must be borderless, or a tap anywhere in the row triggers all of them.
private struct PreviewButton: View {
    let title: String
    let symbol: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Label(title, systemImage: symbol)
                .font(.system(.subheadline, design: .rounded).weight(.semibold))
                .foregroundStyle(Theme.textPrimary)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 11)
                .background(Capsule().fill(Theme.surfaceHighlight))
        }
        .buttonStyle(.borderless)
    }
}

private struct TrimChip: View {
    let title: String
    let symbol: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Label(title, systemImage: symbol)
                .font(.caption.weight(.semibold))
                .foregroundStyle(Theme.textPrimary)
                .padding(.horizontal, 10)
                .padding(.vertical, 7)
                .background(Capsule().fill(Theme.surfaceHighlight))
        }
        .buttonStyle(.borderless)
    }
}
