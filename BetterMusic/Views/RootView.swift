import SwiftData
import SwiftUI

/// The tab structure, the floating mini-player, and the sheets shared by every screen.
struct RootView: View {
    @Environment(AppRouter.self) private var router
    @Environment(PlayerController.self) private var player
    @Environment(ImportCenter.self) private var importCenter
    @Environment(\.modelContext) private var modelContext

    @State private var didRunRecovery = false

    var body: some View {
        @Bindable var router = router

        TabView(selection: $router.selectedTab) {
            HomeView()
                .withMiniPlayer()
                .tabItem { Label("Home", systemImage: "house.fill") }
                .tag(AppRouter.Tab.home)

            SearchView()
                .withMiniPlayer()
                .tabItem { Label("Search", systemImage: "magnifyingglass") }
                .tag(AppRouter.Tab.search)

            LibraryView()
                .withMiniPlayer()
                .tabItem { Label("Library", systemImage: "square.stack.fill") }
                .tag(AppRouter.Tab.library)
        }
        .sheet(isPresented: $router.showAdd) {
            AddSoundView()
                .presentationDragIndicator(.visible)
                .presentationBackground(Theme.background)
        }
        .sheet(isPresented: $router.showSettings) {
            SettingsView()
                .presentationDragIndicator(.visible)
                .presentationBackground(Theme.background)
        }
        .fullScreenCover(isPresented: $router.showNowPlaying) {
            NowPlayingView()
        }
        .sheet(item: $router.editingTrack) { track in
            EditTrackView(track: track)
                .presentationBackground(Theme.background)
        }
        .sheet(item: $router.playlistPicker) { selection in
            AddToPlaylistSheet(tracks: selection.tracks)
                .presentationDetents([.medium, .large])
                .presentationDragIndicator(.visible)
                .presentationBackground(Theme.background)
        }
        .confirmationDialog(
            deleteTitle,
            isPresented: Binding(
                get: { router.pendingDelete != nil },
                set: { if !$0 { router.pendingDelete = nil } }
            ),
            titleVisibility: .visible,
            presenting: router.pendingDelete
        ) { selection in
            Button(selection.tracks.count == 1 ? "Delete Sound" : "Delete \(selection.tracks.count) Sounds", role: .destructive) {
                withAnimation {
                    LibraryStore.delete(selection.tracks, context: modelContext, player: player)
                }
                router.showToast(selection.tracks.count == 1 ? "Sound deleted" : "\(selection.tracks.count) sounds deleted", symbol: "trash.fill")
            }
            Button("Cancel", role: .cancel) {}
        } message: { _ in
            Text("The audio is removed from this iPhone and from every playlist. This can't be undone.")
        }
        .overlay(alignment: .top) {
            ToastOverlay()
        }
        .onChange(of: player.message) { _, message in
            guard let message else { return }
            router.showToast(message, symbol: "info.circle.fill")
            player.message = nil
        }
        .onChange(of: importCenter.savedCounter) { _, _ in
            // The Add sheet shows its own progress; only toast when it's closed.
            guard !router.showAdd, let title = importCenter.lastSavedTrackTitle else { return }
            router.showToast("Saved “\(title)”", symbol: "checkmark.circle.fill")
        }
        .task {
            guard !didRunRecovery else { return }
            didRunRecovery = true
            await LibraryStore.recoverOrphanedAudio(context: modelContext)
        }
    }

    private var deleteTitle: String {
        guard let selection = router.pendingDelete else { return "Delete?" }
        if selection.tracks.count == 1, let track = selection.tracks.first {
            return "Delete “\(track.title)”?"
        }
        return "Delete \(selection.tracks.count) sounds?"
    }
}

extension View {
    /// Puts the mini-player just above the tab bar. Scroll content insets itself to match.
    func withMiniPlayer() -> some View {
        safeAreaInset(edge: .bottom, spacing: 0) {
            MiniPlayerHost()
        }
    }
}

private struct MiniPlayerHost: View {
    @Environment(PlayerController.self) private var player

    var body: some View {
        if player.currentTrack != nil {
            MiniPlayerView()
                .padding(.horizontal, 12)
                .padding(.bottom, 6)
                .background {
                    LinearGradient(colors: [.clear, Theme.background, Theme.background],
                                   startPoint: .top, endPoint: .bottom)
                        .ignoresSafeArea(edges: .bottom)
                        .allowsHitTesting(false)
                }
                .transition(.move(edge: .bottom).combined(with: .opacity))
        }
    }
}

/// The toast banner at the top of the screen.
private struct ToastOverlay: View {
    @Environment(AppRouter.self) private var router

    var body: some View {
        ZStack {
            if let toast = router.toast {
                HStack(spacing: 10) {
                    Image(systemName: toast.symbol)
                        .foregroundStyle(Theme.accentSoft)
                    Text(toast.text)
                        .font(.system(.subheadline, design: .rounded).weight(.semibold))
                        .foregroundStyle(Theme.textPrimary)
                        .lineLimit(2)
                }
                .padding(.horizontal, 18)
                .padding(.vertical, 12)
                .background(.ultraThinMaterial, in: Capsule())
                .overlay(Capsule().strokeBorder(Theme.stroke))
                .shadow(color: .black.opacity(0.4), radius: 20, y: 8)
                .padding(.horizontal, 24)
                .padding(.top, 6)
                .transition(.move(edge: .top).combined(with: .opacity))
                .id(toast.id)
                .task(id: toast.id) {
                    try? await Task.sleep(for: .seconds(2.4))
                    withAnimation(.easeInOut(duration: 0.3)) {
                        if router.toast?.id == toast.id { router.toast = nil }
                    }
                }
                .onTapGesture {
                    withAnimation { router.toast = nil }
                }
            }
        }
        .animation(.spring(response: 0.35, dampingFraction: 0.8), value: router.toast)
    }
}
