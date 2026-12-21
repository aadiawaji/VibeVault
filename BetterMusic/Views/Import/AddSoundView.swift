import PhotosUI
import SwiftUI
import UniformTypeIdentifiers

struct AddSoundView: View {
    @Environment(ImportCenter.self) private var importCenter
    @Environment(PlayerController.self) private var player
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    ImportSources()
                    if !importCenter.jobs.isEmpty {
                        jobsSection
                    }
                    DisclosureGroup("How to save a TikTok") {
                        Text("In TikTok, tap **Share**, then **Save video**. In BetterMusic, tap **Choose Videos** to extract the audio. The original stays in Photos.")
                            .font(.subheadline)
                            .foregroundStyle(Theme.textSecondary)
                            .padding(.top, 8)
                    }
                    .font(.subheadline.weight(.semibold))
                    .tint(Theme.accentSoft)
                    .musicCard(cornerRadius: Theme.cornerMedium)
                }
                .padding(.horizontal, 20)
                .padding(.top, 10)
                .padding(.bottom, 36)
            }
            .scrollDismissesKeyboard(.interactively)
            .background(MusicBackground())
            .navigationTitle("Add Sounds")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                        .fontWeight(.semibold)
                }
            }
            .sensoryFeedback(.success, trigger: importCenter.savedCounter)
        }
    }

    private var jobsSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(importCenter.hasActiveJobs ? "Importing" : "Recent imports")
                    .font(.musicDisplay(18))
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
}

/// Home opens the same pickers directly and hands off to the sheet for progress and renaming.
struct ImportSources: View {
    var isHome = false
    @Environment(ImportCenter.self) private var importCenter
    @Environment(AppRouter.self) private var router
    @AppStorage("vv.linkImportEnabled") private var linkEnabled = true
    @State private var photoSelection: [PhotosPickerItem] = []
    @State private var showPhotoPicker = false
    @State private var showFileImporter = false
    /// Metadata from a failed link import, applied to the saved-video import that follows.
    @State private var carriedPreset: PresetMetadata?
    @State private var fileError: String?

    var body: some View {
        VStack(spacing: 14) {
            VStack(spacing: 0) {
                source("Choose Videos", detail: "Extract audio from Photos", icon: "play.rectangle.fill",
                       color: Theme.accentSoft) {
                    carriedPreset = nil
                    showPhotoPicker = true
                }
                divider
                source("Import from Files", detail: "Audio and video files", icon: "folder.fill",
                       color: Color(hex: 0x86BFFF)) {
                    showFileImporter = true
                }
                if isHome && linkEnabled {
                    divider
                    source("Paste a TikTok link", detail: "Try importing from a shared URL", icon: "link",
                           color: Theme.mint) {
                        router.showAdd = true
                    }
                }
            }
            .background(Theme.surface, in: .rect(cornerRadius: Theme.cornerLarge))
            .overlay(RoundedRectangle(cornerRadius: Theme.cornerLarge).strokeBorder(Theme.stroke))

            if !isHome {
                LinkImportSection { preset in
                    carriedPreset = preset
                    showPhotoPicker = true
                }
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
                if isHome { router.showAdd = true }
            case .failure(let error):
                fileError = error.localizedDescription
            }
        }
        .onChange(of: photoSelection) { _, items in
            guard !items.isEmpty else { return }
            importCenter.importPhotos(items, preset: carriedPreset)
            carriedPreset = nil
            photoSelection = []
            if isHome { router.showAdd = true }
        }
        .alert("Couldn't open files", isPresented: Binding(
            get: { fileError != nil }, set: { if !$0 { fileError = nil } }
        )) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(fileError ?? "")
        }
    }

    private var divider: some View {
        Rectangle().fill(Theme.stroke).frame(height: 1).padding(.leading, 74)
    }

    private func source(_ title: String, detail: String, icon: String, color: Color,
                        action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 14) {
                Image(systemName: icon)
                    .font(.system(size: 19, weight: .semibold))
                    .foregroundStyle(color)
                    .frame(width: 44, height: 44)
                    .background(color.opacity(0.13), in: .rect(cornerRadius: 14))
                VStack(alignment: .leading, spacing: 3) {
                    Text(title)
                        .font(.system(.body, design: .rounded, weight: .semibold))
                        .foregroundStyle(Theme.textPrimary)
                    Text(detail)
                        .font(.footnote)
                        .foregroundStyle(Theme.textSecondary)
                }
                .multilineTextAlignment(.leading)
                Spacer(minLength: 0)
                Image(systemName: "chevron.right")
                    .font(.footnote.weight(.bold))
                    .foregroundStyle(Theme.textTertiary)
            }
            .padding(16)
            .contentShape(Rectangle())
        }
        .buttonStyle(PressableButtonStyle(scale: 0.98))
    }
}
