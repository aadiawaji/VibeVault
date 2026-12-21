import SwiftUI

/// One import in the Add screen: its progress, the result, and an inline rename field.
struct ImportJobRow: View {
    let job: ImportJob
    let track: Track?
    let onRename: (String) -> Void
    let onPlay: (Track) -> Void
    let onRetry: () -> Void
    let onDismiss: () -> Void

    @State private var draftTitle = ""
    @FocusState private var titleFocused: Bool

    var body: some View {
        HStack(spacing: 12) {
            thumbnail
                .frame(width: 52, height: 52)

            VStack(alignment: .leading, spacing: 3) {
                if job.state == .saved {
                    TextField("Name this sound", text: $draftTitle)
                        .font(.system(.subheadline, design: .rounded).weight(.semibold))
                        .foregroundStyle(Theme.textPrimary)
                        .submitLabel(.done)
                        .focused($titleFocused)
                        .onSubmit { commitRename() }
                        .onChange(of: titleFocused) { _, focused in
                            if !focused { commitRename() }
                        }
                } else {
                    Text(job.title)
                        .font(.system(.subheadline, design: .rounded).weight(.semibold))
                        .foregroundStyle(Theme.textPrimary)
                        .lineLimit(1)
                }
                statusLine
            }

            Spacer(minLength: 4)
            trailing
        }
        .padding(12)
        .background(
            RoundedRectangle(cornerRadius: Theme.cornerMedium, style: .continuous)
                .fill(Theme.surface)
        )
        .overlay(
            RoundedRectangle(cornerRadius: Theme.cornerMedium, style: .continuous)
                .strokeBorder(borderColor, lineWidth: 1)
        )
        .onAppear { draftTitle = job.title }
        .onChange(of: job.title) { _, newValue in
            if !titleFocused { draftTitle = newValue }
        }
    }

    private var borderColor: Color {
        switch job.state {
        case .failed: return Theme.danger.opacity(0.35)
        case .saved: return Theme.accent.opacity(0.25)
        default: return Theme.stroke
        }
    }

    @ViewBuilder
    private var thumbnail: some View {
        if let track {
            ArtworkView(track: track, cornerRadius: 10, maxPixel: 200)
        } else {
            ZStack {
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(Theme.surfaceElevated)
                switch job.state {
                case .failed:
                    Image(systemName: "exclamationmark.triangle.fill")
                        .foregroundStyle(Theme.danger)
                case .waiting:
                    Image(systemName: "clock")
                        .foregroundStyle(Theme.textTertiary)
                default:
                    if let progress = job.progress, progress > 0, progress < 1 {
                        ProgressRing(progress: progress)
                            .frame(width: 26, height: 26)
                    } else {
                        ProgressView().tint(Theme.accentSoft)
                    }
                }
            }
        }
    }

    @ViewBuilder
    private var statusLine: some View {
        switch job.state {
        case .waiting:
            status("Waiting…", color: Theme.textTertiary)
        case .loading:
            if let progress = job.progress, progress > 0, progress < 1 {
                status("Downloading from iCloud · \(Int(progress * 100))%", color: Theme.textSecondary)
            } else {
                status("Loading video…", color: Theme.textSecondary)
            }
        case .extracting:
            status("Extracting audio…", color: Theme.accentSoft)
        case .saved:
            HStack(spacing: 4) {
                Image(systemName: "checkmark.circle.fill").foregroundStyle(Theme.success)
                Text("Saved" + (track.map { " · \($0.playableDuration.mmss)" } ?? "")
                     + (job.removedOutroSeconds != nil ? " · TikTok ending removed" : " · tap the name to rename"))
                    .foregroundStyle(Theme.textSecondary)
                    .lineLimit(1)
            }
            .font(.caption)
        case .failed(let message):
            Text(message)
                .font(.caption)
                .foregroundStyle(Theme.danger.opacity(0.9))
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func status(_ text: String, color: Color) -> some View {
        Text(text)
            .font(.caption)
            .foregroundStyle(color)
            .lineLimit(1)
    }

    @ViewBuilder
    private var trailing: some View {
        switch job.state {
        case .saved:
            if let track {
                Button { onPlay(track) } label: {
                    Image(systemName: "play.fill")
                        .font(.system(size: 14, weight: .bold))
                        .foregroundStyle(.white)
                        .frame(width: 36, height: 36)
                        .background(Circle().fill(Theme.accent))
                }
                .buttonStyle(PressableButtonStyle())
            }
        case .failed:
            HStack(spacing: 6) {
                Button("Retry", action: onRetry)
                    .font(.caption.weight(.bold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 7)
                    .background(Capsule().fill(Theme.surfaceHighlight))
                Button(action: onDismiss) {
                    Image(systemName: "xmark")
                        .font(.caption.weight(.bold))
                        .foregroundStyle(Theme.textTertiary)
                        .frame(width: 28, height: 28)
                }
            }
        default:
            EmptyView()
        }
    }

    private func commitRename() {
        let trimmed = draftTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty {
            draftTitle = job.title
        } else if trimmed != job.title {
            onRename(trimmed)
        }
    }
}

/// A small circular progress indicator.
struct ProgressRing: View {
    let progress: Double

    var body: some View {
        ZStack {
            Circle().stroke(Theme.surfaceHighlight, lineWidth: 3)
            Circle()
                .trim(from: 0, to: progress)
                .stroke(Theme.accentSoft, style: StrokeStyle(lineWidth: 3, lineCap: .round))
                .rotationEffect(.degrees(-90))
                .animation(.linear(duration: 0.2), value: progress)
        }
    }
}
