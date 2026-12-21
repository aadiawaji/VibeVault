import SwiftUI
import UIKit

/// The optional "Paste a TikTok link" card on the Add screen. On any failure it
/// says why in one line and puts "Import saved video instead" first.
struct LinkImportSection: View {
    let onImportSavedVideoInstead: (PresetMetadata?) -> Void

    @Environment(AppRouter.self) private var router
    @Environment(ImportCenter.self) private var importCenter
    @AppStorage("vv.linkImportEnabled") private var enabled = true
    @AppStorage("vv.linkPrefersSound") private var prefersSound = false

    private enum Phase: Equatable {
        case idle
        case working(String)
        case failed(String)
    }

    @State private var link = ""
    @State private var phase: Phase = .idle
    @State private var failureMetadata: PresetMetadata?
    @State private var task: Task<Void, Never>?
    @FocusState private var fieldFocused: Bool

    private var isWorking: Bool {
        if case .working = phase { return true }
        return false
    }

    var body: some View {
        Group {
            if enabled {
                card
            }
        }
        .onAppear(perform: consumePendingLink)
        .onChange(of: router.pendingLink) { _, _ in consumePendingLink() }
        .onDisappear {
            task?.cancel()
        }
    }

    private var card: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 10) {
                Image(systemName: "link")
                    .font(.system(size: 15, weight: .bold))
                    .foregroundStyle(Theme.accentSoft)
                    .frame(width: 32, height: 32)
                    .background(Circle().fill(Theme.accent.opacity(0.15)))
                VStack(alignment: .leading, spacing: 1) {
                    Text("Paste a TikTok link")
                        .font(.system(.subheadline, design: .rounded).weight(.semibold))
                        .foregroundStyle(Theme.textPrimary)
                    Text("Optional extra. It won't work for every video.")
                        .font(.caption)
                        .foregroundStyle(Theme.textTertiary)
                }
            }

            HStack(spacing: 8) {
                TextField("https://www.tiktok.com/…", text: $link)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .keyboardType(.URL)
                    .submitLabel(.go)
                    .focused($fieldFocused)
                    .onSubmit(start)
                    .font(.subheadline)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 10)
                    .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Theme.surfaceElevated))
                    .disabled(isWorking)

                // PasteButton reads the clipboard without iOS's "Allow Paste" prompt.
                PasteButton(payloadType: String.self) { strings in
                    guard let first = strings.first else { return }
                    link = first.trimmingCharacters(in: .whitespacesAndNewlines)
                }
                .labelStyle(.iconOnly)
                .buttonBorderShape(.roundedRectangle(radius: 10))
                .tint(Theme.surfaceHighlight)
                .disabled(isWorking)
            }

            Picker("Audio", selection: $prefersSound) {
                Text("Video's audio").tag(false)
                Text("Sound only").tag(true)
            }
            .pickerStyle(.segmented)
            .disabled(isWorking)

            switch phase {
            case .idle:
                Button(action: start) {
                    Text("Get Audio")
                }
                .buttonStyle(SecondaryButtonStyle())
                .disabled(link.trimmingCharacters(in: .whitespaces).isEmpty)
                .opacity(link.trimmingCharacters(in: .whitespaces).isEmpty ? 0.5 : 1)

            case .working(let status):
                HStack(spacing: 10) {
                    ProgressView().tint(Theme.accentSoft)
                    Text(status)
                        .font(.footnote)
                        .foregroundStyle(Theme.textSecondary)
                    Spacer()
                    Button("Cancel") {
                        task?.cancel()
                        phase = .idle
                    }
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(Theme.accentSoft)
                }
                .padding(.vertical, 6)

            case .failed(let message):
                VStack(alignment: .leading, spacing: 10) {
                    HStack(alignment: .top, spacing: 8) {
                        Image(systemName: "exclamationmark.circle.fill")
                            .foregroundStyle(Theme.danger)
                        Text(message)
                            .font(.footnote)
                            .foregroundStyle(Theme.textPrimary.opacity(0.9))
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    Button {
                        let metadata = failureMetadata
                        phase = .idle
                        onImportSavedVideoInstead(metadata)
                    } label: {
                        Label("Import Saved Video Instead", systemImage: "photo.on.rectangle.angled")
                    }
                    .buttonStyle(PrimaryButtonStyle())

                    if failureMetadata?.title != nil {
                        Text("The title, creator and cover from this link will be used.")
                            .font(.caption2)
                            .foregroundStyle(Theme.textTertiary)
                    }

                    Button("Try the link again", action: start)
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(Theme.accentSoft)
                        .frame(maxWidth: .infinity)
                }
                .padding(12)
                .background(
                    RoundedRectangle(cornerRadius: Theme.cornerMedium, style: .continuous)
                        .fill(Theme.danger.opacity(0.08))
                )
            }
        }
        .vvCard(cornerRadius: Theme.cornerMedium, padding: 14)
        .animation(.snappy, value: phase)
    }

    // MARK: Actions

    private func consumePendingLink() {
        guard let pending = router.pendingLink else { return }
        router.pendingLink = nil
        link = pending
        if router.autoStartPendingLink {
            router.autoStartPendingLink = false
            if enabled {
                start()
            } else {
                // Link import is switched off: go straight to the reliable path.
                onImportSavedVideoInstead(nil)
            }
        }
    }

    private func start() {
        let text = link.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, !isWorking else { return }
        fieldFocused = false
        failureMetadata = nil
        task?.cancel()
        phase = .working("Opening TikTok link…")
        let preference: TikTokResolver.Preference = prefersSound ? .soundOnly : .videoAudio

        task = Task { @MainActor in
            do {
                let result = try await TikTokResolver.fetch(from: text, preference: preference) { status in
                    if case .working = phase { phase = .working(status) }
                }
                guard !Task.isCancelled else { return }
                importCenter.importDownloaded(result.fileURL, kind: .tiktokLink, preset: result.metadata)
                link = ""
                phase = .idle
            } catch let failure as TikTokResolver.Failure {
                guard !Task.isCancelled else { return }
                failureMetadata = failure.metadata
                phase = .failed(failure.message)
            } catch {
                guard !Task.isCancelled else { return }
                phase = .failed("Something went wrong fetching that link.")
            }
        }
    }
}

/// On Home: if the clipboard holds a link, offer to import it. Detecting a link
/// doesn't trigger iOS's paste prompt; the system PasteButton reads it only when tapped.
struct PasteLinkBanner: View {
    @Environment(AppRouter.self) private var router
    @Environment(\.scenePhase) private var scenePhase
    @AppStorage("vv.pasteBannerEnabled") private var bannerEnabled = true
    @AppStorage("vv.linkImportEnabled") private var linkImportEnabled = true
    @AppStorage("vv.dismissedPasteboardChange") private var dismissedChangeCount = -1

    @State private var hasLink = false

    var body: some View {
        Group {
            if hasLink && bannerEnabled && linkImportEnabled {
                HStack(spacing: 12) {
                    Image(systemName: "doc.on.clipboard.fill")
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(Theme.accentSoft)
                        .frame(width: 36, height: 36)
                        .background(Circle().fill(Theme.accent.opacity(0.15)))
                    VStack(alignment: .leading, spacing: 1) {
                        Text("Copied a TikTok link?")
                            .font(.system(.subheadline, design: .rounded).weight(.semibold))
                            .foregroundStyle(Theme.textPrimary)
                        Text("Paste to try importing its audio")
                            .font(.caption)
                            .foregroundStyle(Theme.textSecondary)
                    }
                    Spacer(minLength: 4)
                    PasteButton(payloadType: String.self) { strings in
                        handlePaste(strings.first ?? "")
                    }
                    .labelStyle(.iconOnly)
                    .buttonBorderShape(.capsule)
                    .tint(Theme.accent)
                    Button {
                        dismissedChangeCount = UIPasteboard.general.changeCount
                        withAnimation(.snappy) { hasLink = false }
                    } label: {
                        Image(systemName: "xmark")
                            .font(.caption.weight(.bold))
                            .foregroundStyle(Theme.textTertiary)
                            .frame(width: 26, height: 26)
                    }
                }
                .vvCard(cornerRadius: Theme.cornerMedium, padding: 12)
                .transition(.move(edge: .top).combined(with: .opacity))
            }
        }
        .onAppear(perform: check)
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { check() }
        }
    }

    private func check() {
        guard bannerEnabled, linkImportEnabled else { return }
        let pasteboard = UIPasteboard.general
        guard pasteboard.changeCount != dismissedChangeCount else {
            hasLink = false
            return
        }
        pasteboard.detectPatterns(for: [.probableWebURL]) { result in
            let found = (try? result.get())?.contains(.probableWebURL) ?? false
            DispatchQueue.main.async {
                withAnimation(.snappy) { hasLink = found }
            }
        }
    }

    private func handlePaste(_ text: String) {
        dismissedChangeCount = UIPasteboard.general.changeCount
        withAnimation(.snappy) { hasLink = false }
        guard TikTokResolver.extractTikTokURL(from: text) != nil else {
            router.showToast("That link isn't from TikTok", symbol: "link.badge.plus")
            return
        }
        router.pendingLink = text
        router.autoStartPendingLink = true
        router.showAdd = true
    }
}
