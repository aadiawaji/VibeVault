import PhotosUI
import SwiftUI
import UniformTypeIdentifiers

/// The Add screen. Importing a saved TikTok video is the main path; Files and
/// TikTok links are alternatives.
struct AddSoundView: View {
    @Environment(ImportCenter.self) private var importCenter
    @Environment(PlayerController.self) private var player
    @Environment(AppRouter.self) private var router
    @Environment(\.dismiss) private var dismiss

    @State private var photoSelection: [PhotosPickerItem] = []
    @State private var showPhotoPicker = false
    @State private var showFileImporter = false
    /// Metadata from a failed link import, applied to the saved-video import that follows.
    @State private var carriedPreset: PresetMetadata?
    @State private var fileError: String?

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    heroCard
                    alternativesRow
                    LinkImportSection(onImportSavedVideoInstead: { preset in
                        carriedPreset = preset
                        showPhotoPicker = true
                    })
                    if !importCenter.jobs.isEmpty {
                        jobsSection
                    }
                    howToCard
                }
                .padding(.horizontal, 18)
                .padding(.top, 8)
                .padding(.bottom, 40)
            }
            .scrollDismissesKeyboard(.interactively)
            .background(VaultBackground())
            .navigationTitle("Add Sounds")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                        .fontWeight(.semibold)
                }
            }
            .photosPicker(
                isPresented: $showPhotoPicker,
                selection: $photoSelection,
                maxSelectionCount: 20,
                selectionBehavior: .ordered,
                matching: .videos,
                preferredItemEncoding: .current
            )
            .fileImporter(
                isPresented: $showFileImporter,
                allowedContentTypes: [.audio, .movie, .audiovisualContent],
                allowsMultipleSelection: true
            ) { result in
                switch result {
                case .success(let urls):
                    importCenter.importFiles(urls)
                case .failure(let error):
                    fileError = error.localizedDescription
                }
            }
            .onChange(of: photoSelection) { _, items in
                guard !items.isEmpty else { return }
                importCenter.importPhotos(items, preset: carriedPreset)
                carriedPreset = nil
                photoSelection = []
            }
            .onChange(of: showPhotoPicker) { _, showing in
                // Picker closed without a selection: drop the carried metadata.
                if !showing && photoSelection.isEmpty {
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
                        if photoSelection.isEmpty { carriedPreset = nil }
                    }
                }
            }
            .sensoryFeedback(.success, trigger: importCenter.savedCounter)
            .alert("Couldn't open files", isPresented: Binding(
                get: { fileError != nil }, set: { if !$0 { fileError = nil } }
            )) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(fileError ?? "")
            }
        }
    }

    // MARK: Sections

    private var heroCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 12) {
                ZStack {
                    Circle().fill(.white.opacity(0.14))
                    Image(systemName: "waveform.badge.plus")
                        .font(.system(size: 22, weight: .semibold))
                        .foregroundStyle(.white)
                }
                .frame(width: 48, height: 48)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Import saved TikToks")
                        .font(.vvDisplay(21))
                        .foregroundStyle(.white)
                    Text("Exact audio, extracted on your iPhone")
                        .font(.subheadline)
                        .foregroundStyle(.white.opacity(0.75))
                }
            }

            Text("Pick one or more videos from Photos. VibeVault saves their audio for offline listening, and the videos stay where they are.")
                .font(.footnote)
                .foregroundStyle(.white.opacity(0.7))
                .fixedSize(horizontal: false, vertical: true)

            Button {
                carriedPreset = nil
                showPhotoPicker = true
            } label: {
                Label("Choose Videos", systemImage: "photo.on.rectangle.angled")
                    .font(.system(.headline, design: .rounded))
                    .foregroundStyle(Theme.accentDeep)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 14)
                    .background(Capsule().fill(.white))
            }
            .buttonStyle(PressableButtonStyle())
        }
        .padding(20)
        .background(
            RoundedRectangle(cornerRadius: Theme.cornerLarge, style: .continuous)
                .fill(LinearGradient(colors: [Color(hex: 0x7C3AED), Color(hex: 0x4C1D95), Color(hex: 0x1E1033)],
                                     startPoint: .topLeading, endPoint: .bottomTrailing))
        )
        .overlay(
            RoundedRectangle(cornerRadius: Theme.cornerLarge, style: .continuous)
                .strokeBorder(.white.opacity(0.12))
        )
        .shadow(color: Theme.accent.opacity(0.35), radius: 24, y: 10)
    }

    private var alternativesRow: some View {
        Button {
            showFileImporter = true
        } label: {
            HStack(spacing: 12) {
                Image(systemName: "folder.fill")
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundStyle(Theme.accentSoft)
                    .frame(width: 40, height: 40)
                    .background(Circle().fill(Theme.accent.opacity(0.15)))
                VStack(alignment: .leading, spacing: 2) {
                    Text("Import from Files")
                        .font(.system(.subheadline, design: .rounded).weight(.semibold))
                        .foregroundStyle(Theme.textPrimary)
                    Text("MP3, M4A, WAV, or any video file")
                        .font(.caption)
                        .foregroundStyle(Theme.textSecondary)
                }
                Spacer()
                Image(systemName: "chevron.right")
                    .font(.caption.weight(.bold))
                    .foregroundStyle(Theme.textTertiary)
            }
            .vvCard(cornerRadius: Theme.cornerMedium, padding: 14)
        }
        .buttonStyle(PressableButtonStyle(scale: 0.98))
    }

    private var jobsSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(importCenter.hasActiveJobs ? "Importing" : "Imported")
                    .font(.vvDisplay(18))
                    .foregroundStyle(Theme.textPrimary)
                if importCenter.hasActiveJobs {
                    ProgressView().controlSize(.small).tint(Theme.accentSoft)
                }
                Spacer()
                if importCenter.jobs.contains(where: \.isFinished) {
                    Button("Clear") {
                        withAnimation(.snappy) { importCenter.clearFinished() }
                    }
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Theme.accentSoft)
                }
            }

            VStack(spacing: 8) {
                ForEach(importCenter.jobs) { job in
                    ImportJobRow(
                        job: job,
                        track: job.state == .saved ? importCenter.track(for: job) : nil,
                        onRename: { importCenter.rename(job, to: $0) },
                        onPlay: { track in player.play([track]) },
                        onRetry: { importCenter.retry(job) },
                        onDismiss: { withAnimation(.snappy) { importCenter.dismiss(job) } }
                    )
                    .transition(.asymmetric(insertion: .move(edge: .top).combined(with: .opacity),
                                            removal: .opacity))
                }
            }
            .animation(.snappy, value: importCenter.jobs.map(\.id))
        }
    }

    private var howToCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            Label("How to save a TikTok", systemImage: "lightbulb.fill")
                .font(.system(.subheadline, design: .rounded).weight(.bold))
                .foregroundStyle(Theme.accentPale)

            HowToStep(number: 1, text: "In TikTok, tap **Share**, then **Save video**. It goes into Photos.")
            HowToStep(number: 2, text: "Come back here and tap **Choose Videos**. You can pick several at once.")
            HowToStep(number: 3, text: "Rename it if you like. It's now in your library, offline, forever.")

            Divider().overlay(Theme.stroke)

            Text("No **Save video** button? The creator turned off downloads. You can screen-record the TikTok with sound (Control Center → Screen Recording) and import the recording instead.")
                .font(.caption)
                .foregroundStyle(Theme.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .vvCard()
    }
}

private struct HowToStep: View {
    let number: Int
    let text: LocalizedStringKey

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Text("\(number)")
                .font(.system(.caption, design: .rounded).weight(.bold))
                .foregroundStyle(.white)
                .frame(width: 22, height: 22)
                .background(Circle().fill(Theme.accent))
            Text(text)
                .font(.footnote)
                .foregroundStyle(Theme.textPrimary.opacity(0.85))
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}
