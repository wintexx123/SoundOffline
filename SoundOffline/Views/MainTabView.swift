import SwiftUI

enum AppTab: Int {
    case myTracks = 0
    case playlists = 1
}

struct MainTabView: View {
    @EnvironmentObject var player: AudioPlayerService
    @State private var selectedTab: AppTab = .myTracks

    var body: some View {
        VStack(spacing: 0) {
            // Active tab content
            ZStack {
                MyTracksView()
                    .opacity(selectedTab == .myTracks ? 1 : 0)
                    .allowsHitTesting(selectedTab == .myTracks)

                PlaylistsView()
                    .opacity(selectedTab == .playlists ? 1 : 0)
                    .allowsHitTesting(selectedTab == .playlists)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)

            // Docked SoundCloud Mini Player right above Tab Bar
            MiniPlayerView()

            // Minimal 2-Tab SoundCloud Bottom Bar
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
            }
            .padding(.top, 8)
            .padding(.bottom, 4)
            .background(Color(red: 0.08, green: 0.08, blue: 0.08))
            .overlay(alignment: .top) {
                Rectangle()
                    .fill(SCTheme.divider)
                    .frame(height: 0.5)
            }
        }
        .background(SCTheme.background.ignoresSafeArea())
        .fullScreenCover(isPresented: $player.showFullPlayer) {
            FullPlayerView()
        }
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
