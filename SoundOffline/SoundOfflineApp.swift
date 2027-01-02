import SwiftUI

@main
struct SoundOfflineApp: App {
    @StateObject private var library = LibraryStore()
    @StateObject private var player = AudioPlayerService()
    @StateObject private var soundcloud = SoundCloudDownloader()
    @StateObject private var themeManager = ThemeManager.shared

    init() {
        let tabBarAppearance = UITabBarAppearance()
        tabBarAppearance.configureWithOpaqueBackground()
        tabBarAppearance.backgroundColor = UIColor(red: 0.08, green: 0.08, blue: 0.08, alpha: 1.0)
        UITabBar.appearance().standardAppearance = tabBarAppearance
        UITabBar.appearance().scrollEdgeAppearance = tabBarAppearance

        let navAppearance = UINavigationBarAppearance()
        navAppearance.configureWithOpaqueBackground()
        navAppearance.backgroundColor = UIColor(red: 0.06, green: 0.06, blue: 0.06, alpha: 1.0)
        navAppearance.titleTextAttributes = [.foregroundColor: UIColor.white]
        navAppearance.largeTitleTextAttributes = [.foregroundColor: UIColor.white]
        UINavigationBar.appearance().standardAppearance = navAppearance
        UINavigationBar.appearance().scrollEdgeAppearance = navAppearance
    }

    var body: some Scene {
        WindowGroup {
            MainTabView()
                .environmentObject(library)
                .environmentObject(player)
                .environmentObject(soundcloud)
                .environmentObject(themeManager)
                .preferredColorScheme(.dark)
                .onAppear {
                    player.libraryStore = library
                    player.soundCloud = soundcloud
                    if soundcloud.isLoggedIn {
                        Task {
                            await soundcloud.refreshLibrary(library: library)
                        }
                    }
                }
        }
    }
}
