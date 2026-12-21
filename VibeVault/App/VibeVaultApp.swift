import SwiftData
import SwiftUI

@main
struct VibeVaultApp: App {
    private let container: ModelContainer
    @State private var player: PlayerController
    @State private var importCenter: ImportCenter
    @State private var router = AppRouter()
    @Environment(\.scenePhase) private var scenePhase

    init() {
        FileStore.prepare()
        let container = LibraryStore.makeContainer()
        self.container = container
        let context = container.mainContext
        _player = State(initialValue: PlayerController(context: context))
        _importCenter = State(initialValue: ImportCenter(context: context))
        Self.configureAppearance()
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(player)
                .environment(importCenter)
                .environment(router)
                .preferredColorScheme(.dark)
                .tint(Theme.accent)
                .onOpenURL { url in
                    router.handle(url: url, importCenter: importCenter)
                }
        }
        .modelContainer(container)
        .onChange(of: scenePhase) { _, phase in
            if phase != .active {
                player.saveState()
                LibraryStore.save(container.mainContext)
            }
        }
    }

    private static func configureAppearance() {
        let tabAppearance = UITabBarAppearance()
        tabAppearance.configureWithDefaultBackground()
        tabAppearance.backgroundEffect = UIBlurEffect(style: .systemChromeMaterialDark)
        tabAppearance.backgroundColor = UIColor(red: 0.03, green: 0.03, blue: 0.04, alpha: 0.7)
        UITabBar.appearance().standardAppearance = tabAppearance
        UITabBar.appearance().scrollEdgeAppearance = tabAppearance
        UITabBar.appearance().unselectedItemTintColor = UIColor.white.withAlphaComponent(0.45)

        let navAppearance = UINavigationBarAppearance()
        navAppearance.configureWithTransparentBackground()
        navAppearance.largeTitleTextAttributes = [
            .foregroundColor: UIColor.white,
            .font: UIFont.systemFont(ofSize: 34, weight: .bold).rounded()
        ]
        navAppearance.titleTextAttributes = [
            .foregroundColor: UIColor.white,
            .font: UIFont.systemFont(ofSize: 17, weight: .semibold).rounded()
        ]
        let scrolled = UINavigationBarAppearance()
        scrolled.configureWithDefaultBackground()
        scrolled.backgroundEffect = UIBlurEffect(style: .systemChromeMaterialDark)
        scrolled.titleTextAttributes = navAppearance.titleTextAttributes
        scrolled.largeTitleTextAttributes = navAppearance.largeTitleTextAttributes
        UINavigationBar.appearance().standardAppearance = scrolled
        UINavigationBar.appearance().scrollEdgeAppearance = navAppearance
        UINavigationBar.appearance().compactAppearance = scrolled
    }
}

private extension UIFont {
    func rounded() -> UIFont {
        guard let descriptor = fontDescriptor.withDesign(.rounded) else { return self }
        return UIFont(descriptor: descriptor, size: pointSize)
    }
}
