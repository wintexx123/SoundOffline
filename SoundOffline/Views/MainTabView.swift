import SwiftUI

enum AppTab: Int {
    case myTracks = 0
    case playlists = 1
    case settings = 2
}

struct MainTabView: View {
    @EnvironmentObject var player: AudioPlayerService
    @EnvironmentObject var themeManager: ThemeManager
    @State private var selectedTab: AppTab = .myTracks

    var body: some View {
        ZStack {
            VStack(spacing: 0) {
                // Active tab content
                ZStack {
                    MyTracksView()
                        .id(themeManager.selectedTheme)
                        .opacity(selectedTab == .myTracks ? 1 : 0)
                        .allowsHitTesting(selectedTab == .myTracks)

                    PlaylistsView()
                        .id(themeManager.selectedTheme)
                        .opacity(selectedTab == .playlists ? 1 : 0)
                        .allowsHitTesting(selectedTab == .playlists)

                    SettingsView()
                        .opacity(selectedTab == .settings ? 1 : 0)
                        .allowsHitTesting(selectedTab == .settings)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)

                // Docked SoundCloud Mini Player right above Tab Bar
                MiniPlayerView()
                    .id(themeManager.selectedTheme)

                // 3-Tab SoundCloud Bottom Bar
                HStack(spacing: 0) {
                    TabBarButton(
                        title: "Мои треки",
                        icon: "heart.fill",
                        isSelected: selectedTab == .myTracks
                    ) {
                        selectedTab = .myTracks
                    }

                    TabBarButton(
                        title: "Плейлисты",
                        icon: "square.stack.fill",
                        isSelected: selectedTab == .playlists
                    ) {
                        selectedTab = .playlists
                    }

                    TabBarButton(
                        title: "Настройки",
                        icon: "gearshape.fill",
                        isSelected: selectedTab == .settings
                    ) {
                        selectedTab = .settings
                    }
                }
                .padding(.top, 8)
                .padding(.bottom, 4)
                .background(SCTheme.tabBar)
                .overlay(alignment: .top) {
                    Rectangle()
                        .fill(SCTheme.divider)
                        .frame(height: 0.5)
                }
            }
            .background(SCTheme.background.ignoresSafeArea())

            // Interactive SoundCloud Full Player Overlay (supports live swipe-down reveal!)
            if player.showFullPlayer, player.currentTrack != nil {
                FullPlayerView()
                    .id(themeManager.selectedTheme)
                    .transition(.move(edge: .bottom))
                    .zIndex(10)
            }
        }
        .tint(SCTheme.orange)
        .animation(.spring(response: 0.34, dampingFraction: 0.86), value: player.showFullPlayer)
    }
}

private struct TabBarButton: View {
    let title: String
    let icon: String
    let isSelected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(spacing: 4) {
                Image(systemName: icon)
                    .font(.system(size: 20))
                Text(title)
                    .font(.system(size: 11, weight: isSelected ? .semibold : .regular))
            }
            .foregroundColor(isSelected ? SCTheme.orange : SCTheme.textSecondary)
            .frame(maxWidth: .infinity)
            .contentShape(Rectangle())
        }
    }
}
