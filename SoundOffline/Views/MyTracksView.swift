import SwiftUI
import UIKit

struct MyTracksView: View {
    @EnvironmentObject var library: LibraryStore
    @EnvironmentObject var player: AudioPlayerService
    @EnvironmentObject var soundcloud: SoundCloudDownloader

    @State private var searchText = ""
    @State private var onlyOffline = false
    @State private var showImportSheet = false
    @State private var showTokenSheet = false
    @State private var trackForPlaylist: Track?

    private var offlineCount: Int {
        library.tracks.filter { $0.isDownloadedOffline }.count
    }

    private var filteredTracks: [Track] {
        let base = onlyOffline ? library.tracks.filter { $0.isDownloadedOffline } : library.tracks
        let q = searchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !q.isEmpty else { return base }
        return base.filter {
            $0.title.lowercased().contains(q) || $0.artist.lowercased().contains(q)
        }
    }

    var body: some View {
        NavigationStack {
            ZStack {
                SCTheme.background.ignoresSafeArea()

                ScrollView {
                    VStack(spacing: 0) {
                        // Search bar
                        HStack(spacing: 8) {
                            Image(systemName: "magnifyingglass")
                                .foregroundColor(SCTheme.textSecondary)
                            TextField("Поиск в моих треках", text: $searchText)
                                .foregroundColor(.white)
                                .autocorrectionDisabled()
                            if !searchText.isEmpty {
                                Button {
                                    searchText = ""
                                } label: {
                                    Image(systemName: "xmark.circle.fill")
                                        .foregroundColor(SCTheme.textSecondary)
                                }
                            }
                        }
                        .padding(10)
                        .background(SCTheme.surface)
                        .cornerRadius(8)
                        .padding(.horizontal, 16)
                        .padding(.top, 8)
                        .padding(.bottom, 10)

                        if let err = player.playbackError ?? soundcloud.lastErrorMessage {
                            HStack(spacing: 8) {
                                Image(systemName: "exclamationmark.triangle.fill")
                                    .foregroundColor(SCTheme.orange)
                                Text(err)
                                    .font(.system(size: 12, weight: .medium))
                                    .foregroundColor(.white)
                                    .lineLimit(2)
                                Spacer()
                                Button {
                                    player.playbackError = nil
                                    soundcloud.lastErrorMessage = nil
                                } label: {
                                    Image(systemName: "xmark")
                                        .font(.system(size: 11, weight: .bold))
                                        .foregroundColor(SCTheme.textSecondary)
                                }
                            }
                            .padding(10)
                            .background(SCTheme.surfaceElevated)
                            .cornerRadius(8)
                            .padding(.horizontal, 16)
                            .padding(.bottom, 10)
                        }

                        if let syncMsg = soundcloud.syncFeedbackMessage {
                            HStack(spacing: 8) {
                                if soundcloud.isSyncingLibrary {
                                    ProgressView()
                                        .tint(SCTheme.orange)
                                        .scaleEffect(0.8)
                                } else {
                                    Image(systemName: "checkmark.circle.fill")
                                        .foregroundColor(SCTheme.orange)
                                        .font(.system(size: 13))
                                }
                                Text(syncMsg)
                                    .font(.system(size: 12, weight: .semibold))
                                    .foregroundColor(.white)
                                    .lineLimit(1)
                                Spacer()
                            }
                            .padding(.horizontal, 12)
                            .padding(.vertical, 8)
                            .background(SCTheme.surfaceElevated)
                            .cornerRadius(8)
                            .padding(.horizontal, 16)
                            .padding(.bottom, 10)
                        }

                        // Filter Chips on left + Circular Refresh/Sync Arrow right above "Перемешать"
                        if !library.tracks.isEmpty || soundcloud.isLoggedIn {
                            HStack(spacing: 8) {
                                if !library.tracks.isEmpty {
                                    FilterChipButton(
                                        title: "Все (\(library.tracks.count))",
                                        isSelected: !onlyOffline
                                    ) {
                                        onlyOffline = false
                                    }

                                    FilterChipButton(
                                        title: "Оффлайн (\(offlineCount))",
                                        icon: "arrow.down.circle.fill",
                                        isSelected: onlyOffline
                                    ) {
                                        onlyOffline = true
                                    }
                                }

                                Spacer()

                                RefreshLibraryButton(isSyncing: soundcloud.isSyncingLibrary) {
                                    UIImpactFeedbackGenerator(style: .medium).impactOccurred()
                                    if soundcloud.isLoggedIn {
                                        Task {
                                            await soundcloud.refreshLibrary(library: library)
                                        }
                                    } else {
                                        showTokenSheet = true
                                    }
                                }
                            }
                            .padding(.horizontal, 16)
                            .padding(.bottom, 12)
                        }

                        // SoundCloud-style header action buttons
                        if !filteredTracks.isEmpty {
                            HStack(spacing: 12) {
                                Button {
                                    if let first = filteredTracks.first {
                                        player.isShuffleEnabled = false
                                        player.play(track: first, in: filteredTracks)
                                    }
                                } label: {
                                    HStack(spacing: 8) {
                                        Image(systemName: "play.fill")
                                        Text("Слушать")
                                            .fontWeight(.semibold)
                                    }
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 11)
                                    .background(SCTheme.orange)
                                    .foregroundColor(SCTheme.onAccent)
                                    .cornerRadius(24)
                                }

                                Button {
                                    player.playShuffled(tracks: filteredTracks)
                                } label: {
                                    HStack(spacing: 8) {
                                        Image(systemName: "shuffle")
                                        Text("Перемешать")
                                            .fontWeight(.semibold)
                                    }
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 11)
                                    .background(SCTheme.surfaceElevated)
                                    .foregroundColor(.white)
                                    .cornerRadius(24)
                                }
                            }
                            .padding(.horizontal, 16)
                            .padding(.bottom, 14)
                        }

                        if filteredTracks.isEmpty {
                            VStack(spacing: 14) {
                                Image(systemName: onlyOffline ? "arrow.down.circle" : "waveform.circle")
                                    .font(.system(size: 56))
                                    .foregroundColor(SCTheme.orange.opacity(0.8))
                                Text(onlyOffline ? "Нет скачанных треков" : (library.tracks.isEmpty ? "Пока нет треков" : "Ничего не найдено"))
                                    .font(.system(size: 18, weight: .bold))
                                    .foregroundColor(.white)
                                Text(onlyOffline
                                     ? "Нажми стрелку справа от любого трека во вкладке «Все», чтобы сохранить его в оффлайн"
                                     : "Войди по SoundCloud токену, чтобы загрузить свои лайки и плейлисты")
                                    .font(.system(size: 14))
                                    .foregroundColor(SCTheme.textSecondary)
                                    .multilineTextAlignment(.center)
                                    .padding(.horizontal, 32)

                                if library.tracks.isEmpty {
                                    Button {
                                        showTokenSheet = true
                                    } label: {
                                        Text("Войти по токену SoundCloud")
                                            .fontWeight(.semibold)
                                            .padding(.horizontal, 24)
                                            .padding(.vertical, 11)
                                            .background(SCTheme.orange)
                                            .foregroundColor(SCTheme.onAccent)
                                            .cornerRadius(24)
                                    }
                                    .padding(.top, 4)
                                }
                            }
                            .padding(.top, 60)
                        } else {
                            LazyVStack(spacing: 0) {
                                ForEach(filteredTracks) { track in
                                    TrackRowView(
                                        track: track,
                                        onTap: {
                                            if player.currentTrack?.id == track.id {
                                                withAnimation(.spring(response: 0.34, dampingFraction: 0.86)) {
                                                    player.showFullPlayer = true
                                                }
                                            } else {
                                                player.play(track: track, in: filteredTracks)
                                            }
                                        },
                                        onAddToPlaylist: {
                                            trackForPlaylist = track
                                        },
                                        onDelete: {
                                            library.deleteTrack(track)
                                        }
                                    )
                                }
                            }
                        }
                    }
                    .padding(.bottom, 24)
                }
            }
            .navigationTitle("Мои треки")
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button {
                        showTokenSheet = true
                    } label: {
                        HStack(spacing: 4) {
                            Image(systemName: soundcloud.isLoggedIn ? "person.crop.circle.fill.badge.checkmark" : "person.crop.circle.badge.plus")
                            Text(soundcloud.isLoggedIn ? "Синк" : "Токен")
                                .font(.system(size: 14, weight: .semibold))
                        }
                        .foregroundColor(SCTheme.orange)
                    }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        showImportSheet = true
                    } label: {
                        Image(systemName: "plus")
                            .font(.system(size: 18, weight: .bold))
                            .foregroundColor(SCTheme.orange)
                    }
                }
            }
            .sheet(isPresented: $showImportSheet) {
                ImportSheetView()
            }
            .sheet(isPresented: $showTokenSheet) {
                SoundCloudAuthView()
            }
            .sheet(item: $trackForPlaylist) { track in
                AddToPlaylistSheet(track: track)
            }
        }
    }
}

private struct FilterChipButton: View {
    let title: String
    var icon: String? = nil
    let isSelected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 5) {
                if let icon {
                    Image(systemName: icon)
                        .font(.system(size: 12))
                }
                Text(title)
                    .font(.system(size: 13, weight: .semibold))
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
            .background(isSelected ? SCTheme.orange : SCTheme.surface)
            .foregroundColor(isSelected ? SCTheme.onAccent : SCTheme.textSecondary)
            .cornerRadius(16)
        }
    }
}

private struct RefreshLibraryButton: View {
    let isSyncing: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            TimelineView(.animation(minimumInterval: 1.0 / 60.0, paused: !isSyncing)) { context in
                let angle = isSyncing
                    ? (context.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 0.9) / 0.9) * 360.0
                    : 0.0

                ZStack {
                    Circle()
                        .fill(isSyncing ? SCTheme.orange.opacity(0.22) : SCTheme.surfaceElevated)
                        .frame(width: 36, height: 36)
                        .overlay(
                            Circle()
                                .stroke(isSyncing ? SCTheme.orange : Color.white.opacity(0.14), lineWidth: 1)
                        )

                    Image(systemName: "arrow.clockwise")
                        .font(.system(size: 15, weight: .bold))
                        .foregroundColor(SCTheme.orange)
                        .rotationEffect(.degrees(angle))
                }
            }
        }
        .disabled(isSyncing)
        .accessibilityLabel("Обновить и синхронизировать треки с SoundCloud")
    }
}
