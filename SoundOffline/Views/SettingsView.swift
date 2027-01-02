import SwiftUI
import UIKit

struct SettingsView: View {
    @EnvironmentObject var themeManager: ThemeManager
    @EnvironmentObject var soundcloud: SoundCloudDownloader
    @EnvironmentObject var library: LibraryStore

    @State private var showTokenSheet = false

    private var offlineTracksCount: Int {
        library.tracks.filter { $0.isDownloadedOffline }.count
    }

    var body: some View {
        NavigationStack {
            ZStack {
                SCTheme.background.ignoresSafeArea()

                ScrollView {
                    VStack(alignment: .leading, spacing: 22) {
                        // Section 1: App Icons
                        VStack(alignment: .leading, spacing: 10) {
                            Text("ИКОНКА ПРИЛОЖЕНИЯ")
                                .font(.system(size: 12, weight: .bold))
                                .foregroundColor(SCTheme.textSecondary)
                                .padding(.horizontal, 4)

                            VStack(spacing: 8) {
                                ForEach(AppIconOption.allCases) { option in
                                    let isSelected = themeManager.currentIcon == option
                                    Button {
                                        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
                                        themeManager.selectIcon(option)
                                    } label: {
                                        HStack(spacing: 14) {
                                            IconPreviewTile(imageName: option.previewImageName)

                                            VStack(alignment: .leading, spacing: 3) {
                                                Text(option.title)
                                                    .font(.system(size: 15, weight: .semibold))
                                                    .foregroundColor(.white)
                                                Text(option.subtitle)
                                                    .font(.system(size: 12))
                                                    .foregroundColor(SCTheme.textSecondary)
                                                    .lineLimit(1)
                                            }

                                            Spacer()

                                            Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                                                .font(.system(size: 21))
                                                .foregroundColor(isSelected ? SCTheme.orange : SCTheme.textMuted)
                                        }
                                        .padding(12)
                                        .background(SCTheme.surface)
                                        .overlay(
                                            RoundedRectangle(cornerRadius: 12)
                                                .stroke(isSelected ? SCTheme.orange : Color.clear, lineWidth: 1.3)
                                        )
                                        .cornerRadius(12)
                                    }
                                    .buttonStyle(.plain)
                                }
                            }

                            if let iconErr = themeManager.iconErrorMessage {
                                Text(iconErr)
                                    .font(.system(size: 12))
                                    .foregroundColor(.red)
                                    .padding(.horizontal, 4)
                            }
                        }

                        // Section 2: Color Themes
                        VStack(alignment: .leading, spacing: 10) {
                            Text("ТЕМА ОФОРМЛЕНИЯ")
                                .font(.system(size: 12, weight: .bold))
                                .foregroundColor(SCTheme.textSecondary)
                                .padding(.horizontal, 4)

                            VStack(spacing: 8) {
                                ForEach(AppThemeID.allCases) { theme in
                                    let isSelected = themeManager.selectedTheme == theme
                                    let pal = theme.palette

                                    Button {
                                        UIImpactFeedbackGenerator(style: .light).impactOccurred()
                                        withAnimation(.easeInOut(duration: 0.18)) {
                                            themeManager.selectedTheme = theme
                                        }
                                    } label: {
                                        HStack(spacing: 14) {
                                            ThemeSwatchPreview(palette: pal)

                                            VStack(alignment: .leading, spacing: 3) {
                                                Text(theme.title)
                                                    .font(.system(size: 15, weight: .semibold))
                                                    .foregroundColor(.white)
                                                Text(theme.subtitle)
                                                    .font(.system(size: 12))
                                                    .foregroundColor(SCTheme.textSecondary)
                                                    .lineLimit(1)
                                            }

                                            Spacer()

                                            Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                                                .font(.system(size: 21))
                                                .foregroundColor(isSelected ? pal.accent : SCTheme.textMuted)
                                        }
                                        .padding(12)
                                        .background(SCTheme.surface)
                                        .overlay(
                                            RoundedRectangle(cornerRadius: 12)
                                                .stroke(isSelected ? pal.accent : Color.clear, lineWidth: 1.3)
                                        )
                                        .cornerRadius(12)
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                        }

                        // Section 3: SoundCloud Account & Library Status
                        VStack(alignment: .leading, spacing: 10) {
                            Text("SOUNDCLOUD И МЕДИАТЕКА")
                                .font(.system(size: 12, weight: .bold))
                                .foregroundColor(SCTheme.textSecondary)
                                .padding(.horizontal, 4)

                            VStack(spacing: 10) {
                                HStack {
                                    Image(systemName: "person.crop.circle.fill")
                                        .font(.system(size: 22))
                                        .foregroundColor(SCTheme.orange)
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(soundcloud.isLoggedIn
                                             ? (soundcloud.username.isEmpty ? "Аккаунт подключён" : soundcloud.username)
                                             : "Аккаунт не подключён")
                                            .font(.system(size: 15, weight: .semibold))
                                            .foregroundColor(.white)
                                        Text("Треков: \(library.tracks.count) • В оффлайне: \(offlineTracksCount)")
                                            .font(.system(size: 12))
                                            .foregroundColor(SCTheme.textSecondary)
                                    }
                                    Spacer()
                                    Button {
                                        showTokenSheet = true
                                    } label: {
                                        Text(soundcloud.isLoggedIn ? "Токен" : "Войти")
                                            .font(.system(size: 13, weight: .semibold))
                                            .padding(.horizontal, 14)
                                            .padding(.vertical, 7)
                                            .background(SCTheme.orange)
                                            .foregroundColor(SCTheme.onAccent)
                                            .cornerRadius(16)
                                    }
                                }
                            }
                            .padding(14)
                            .background(SCTheme.surface)
                            .cornerRadius(12)
                        }
                    }
                    .padding(.horizontal, 16)
                    .padding(.top, 10)
                    .padding(.bottom, 28)
                }
            }
            .navigationTitle("Настройки")
            .onAppear {
                themeManager.refreshCurrentIconState()
            }
            .sheet(isPresented: $showTokenSheet) {
                SoundCloudAuthView()
            }
        }
    }
}

private struct IconPreviewTile: View {
    let imageName: String

    var body: some View {
        Group {
            if let path = Bundle.main.path(forResource: imageName, ofType: nil),
               let uiImg = UIImage(contentsOfFile: path) {
                Image(uiImage: uiImg)
                    .resizable()
                    .scaledToFill()
            } else if let uiImg = UIImage(named: imageName) {
                Image(uiImage: uiImg)
                    .resizable()
                    .scaledToFill()
            } else {
                ZStack {
                    SCTheme.surfaceElevated
                    Image(systemName: "cloud.fill")
                        .foregroundColor(SCTheme.orange)
                }
            }
        }
        .frame(width: 52, height: 52)
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .stroke(Color.white.opacity(0.14), lineWidth: 0.8)
        )
    }
}

private struct ThemeSwatchPreview: View {
    let palette: AppThemePalette

    private let bars: [CGFloat] = [0.35, 0.70, 1.0, 0.62, 0.85, 0.45]

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(palette.background)
                .frame(width: 52, height: 44)
                .overlay(
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .stroke(Color.white.opacity(0.15), lineWidth: 0.8)
                )

            HStack(alignment: .center, spacing: 3) {
                ForEach(0..<bars.count, id: \.self) { idx in
                    Capsule()
                        .fill(idx < 4 ? palette.accent : palette.waveformUnplayedUpper)
                        .frame(width: 3.5, height: 24 * bars[idx])
                }
            }
        }
    }
}
