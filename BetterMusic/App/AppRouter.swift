import Foundation
import Observation
import SwiftUI

/// A set of tracks for sheets like "Add to playlist".
struct TrackSelection: Identifiable {
    let id = UUID()
    let tracks: [Track]
}

struct ToastMessage: Identifiable, Equatable {
    let id = UUID()
    let text: String
    let symbol: String
}

/// App-wide navigation: the selected tab, sheets, toasts, and incoming URLs.
@MainActor
@Observable
final class AppRouter {
    enum Tab: Hashable {
        case home, search, library
    }

    var selectedTab: Tab = .home
    var showAdd = false
    var showNowPlaying = false
    var showSettings = false

    /// A TikTok link to prefill (from the Share Extension or the pasteboard banner).
    var pendingLink: String?
    /// Set to start importing `pendingLink` right away (Share Extension hand-off).
    var autoStartPendingLink = false

    var editingTrack: Track?
    var playlistPicker: TrackSelection?
    var pendingDelete: TrackSelection?
    var toast: ToastMessage?

    func showToast(_ text: String, symbol: String = "checkmark.circle.fill") {
        withAnimation(.spring(response: 0.35, dampingFraction: 0.8)) {
            toast = ToastMessage(text: text, symbol: symbol)
        }
    }

    func requestDelete(_ tracks: [Track]) {
        pendingDelete = TrackSelection(tracks: tracks)
    }

    func addToPlaylist(_ tracks: [Track]) {
        playlistPicker = TrackSelection(tracks: tracks)
    }

    /// Handles `bettermusic://import?url=…` from the Share Extension, and audio or video
    /// files opened with "Open in BetterMusic" or the share sheet.
    func handle(url: URL, importCenter: ImportCenter) {
        if url.isFileURL {
            importCenter.importFiles([url])
            showNowPlaying = false
            showAdd = true
            return
        }

        guard let scheme = url.scheme?.lowercased(), scheme == "bettermusic" || scheme == "vibevault" else { return }
        let components = URLComponents(url: url, resolvingAgainstBaseURL: false)
        switch url.host?.lowercased() {
        case "import":
            if let link = components?.queryItems?.first(where: { $0.name == "url" })?.value,
               !link.isEmpty {
                pendingLink = link
                autoStartPendingLink = true
            }
            showNowPlaying = false
            showAdd = true
        case "add":
            showNowPlaying = false
            showAdd = true
        default:
            break
        }
    }
}
