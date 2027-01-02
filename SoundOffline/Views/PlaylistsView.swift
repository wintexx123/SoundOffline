import SwiftUI

struct PlaylistsView: View {
    @EnvironmentObject var library: LibraryStore
    @EnvironmentObject var player: AudioPlayerService
    @EnvironmentObject var soundcloud: SoundCloudDownloader

    @State private var searchText = ""
    @State private var showCreateAlert = false
    @State private var newPlaylistName = ""
    @State private var showImportSheet = false
    @State private var showAuthSheet = false

    private var filteredPlaylists: [Playlist] {
        let q = searchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !q.isEmpty else { return library.playlists }
        return library.playlists.filter { $0.name.lowercased().contains(q) }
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
                            TextField("Поиск плейлистов", text: $searchText)
                                .foregroundColor(.white)
                                .autocorrectionDisabled()
                        }
                        .padding(10)
                        .background(SCTheme.surface)
                        .cornerRadius(8)
                        .padding(.horizontal, 16)
                        .padding(.top, 8)
                        .padding(.bottom, 10)

                        if soundcloud.isLoggedIn && !soundcloud.hasActiveOAuthSession && library.playlists.contains(where: { $0.soundcloudPlaylistID == nil && $0.trackIDs.count <= 5 && !$0.trackIDs.isEmpty }) {
                            Button {
                                showAuthSheet = true
                            } label: {
                                HStack(spacing: 10) {
                                    Image(systemName: "lock.open.rotation")
                                        .foregroundColor(SCTheme.orange)
                                        .font(.system(size: 16, weight: .semibold))
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text("Обновить закрытые плейлисты (например, «дота»)")
                                            .font(.system(size: 13, weight: .semibold))
                                            .foregroundColor(.white)
                                        Text("Нажми сюда, чтобы войти в SC или вставь ссылку на плейлист в «+»")
                                            .font(.system(size: 11.5))
                                            .foregroundColor(SCTheme.textSecondary)
                                    }
                                    Spacer()
                                    Image(systemName: "chevron.right")
                                        .font(.system(size: 12, weight: .bold))
                                        .foregroundColor(SCTheme.textMuted)
                                }
                                .padding(12)
                                .background(SCTheme.surfaceElevated)
                                .cornerRadius(10)
                            }
                            .buttonStyle(.plain)
                            .padding(.horizontal, 16)
                            .padding(.bottom, 12)
                        }

                        if filteredPlaylists.isEmpty {
                            VStack(spacing: 14) {
                                Image(systemName: "square.stack.3d.up")
                                    .font(.system(size: 52))
                                    .foregroundColor(SCTheme.orange.opacity(0.8))
                                Text("Нет плейлистов")
                                    .font(.system(size: 18, weight: .bold))
                                    .foregroundColor(.white)
                                Text("Создай плейлист или импортируй папку с треками")
                                    .font(.system(size: 14))
                                    .foregroundColor(SCTheme.textSecondary)
                                    .multilineTextAlignment(.center)
                                    .padding(.horizontal, 32)

                                Button {
                                    showCreateAlert = true
                                } label: {
                                    Text("Создать плейлист")
                                        .fontWeight(.semibold)
                                        .padding(.horizontal, 24)
                                        .padding(.vertical, 11)
                                        .background(SCTheme.orange)
                                        .foregroundColor(SCTheme.onAccent)
                                        .cornerRadius(24)
                                }
                                .padding(.top, 4)
                            }
                            .padding(.top, 70)
                        } else {
                            LazyVStack(spacing: 8) {
                                ForEach(filteredPlaylists) { playlist in
                                    NavigationLink {
                                        PlaylistDetailView(playlistID: playlist.id)
                                    } label: {
                                        PlaylistRowView(playlist: playlist)
                                    }
                                    .contextMenu {
                                        Button(role: .destructive) {
                                            library.deletePlaylist(playlist)
                                        } label: {
                                            Label("Удалить плейлист", systemImage: "trash")
                                        }
                                    }
                                }
                            }
                            .padding(.horizontal, 16)
                        }
                    }
                    .padding(.bottom, 24)
                }
            }
            .navigationTitle("Плейлисты")
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button {
                        if soundcloud.isLoggedIn {
                            Task {
                                await soundcloud.refreshLibrary(library: library)
                            }
                        } else {
                            showAuthSheet = true
                        }
                    } label: {
                        if soundcloud.isSyncingLibrary {
                            ProgressView().tint(SCTheme.orange)
                        } else {
                            Image(systemName: "arrow.clockwise")
                                .font(.system(size: 16, weight: .bold))
                                .foregroundColor(SCTheme.orange)
                        }
                    }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Menu {
                        Button {
                            showCreateAlert = true
                        } label: {
                            Label("Новый плейлист", systemImage: "plus.rectangle.on.folder")
                        }
                        Button {
                            showImportSheet = true
                        } label: {
                            Label("Импортировать папку", systemImage: "folder.badge.plus")
                        }
                    } label: {
                        Image(systemName: "plus")
                            .font(.system(size: 18, weight: .bold))
                            .foregroundColor(SCTheme.orange)
                    }
                }
            }
            .alert("Новый плейлист", isPresented: $showCreateAlert) {
                TextField("Название плейлиста", text: $newPlaylistName)
                Button("Отмена", role: .cancel) {
                    newPlaylistName = ""
                }
                Button("Создать") {
                    library.createPlaylist(name: newPlaylistName)
                    newPlaylistName = ""
                }
            }
            .sheet(isPresented: $showImportSheet) {
                ImportSheetView()
            }
            .sheet(isPresented: $showAuthSheet) {
                SoundCloudAuthView()
            }
        }
    }
}

struct PlaylistRowView: View {
    @EnvironmentObject var library: LibraryStore
    let playlist: Playlist

    var body: some View {
        let playlistTracks = library.tracks(in: playlist)
        let totalDuration = playlistTracks.reduce(0) { $0 + $1.duration }

        HStack(spacing: 14) {
            PlaylistCollageArtwork(tracks: playlistTracks, size: 64)

            VStack(alignment: .leading, spacing: 4) {
                Text(playlist.name)
                    .font(.system(size: 16, weight: .bold))
                    .foregroundColor(.white)
                    .lineLimit(1)

                Text("\(playlistTracks.count) трек(ов) • \(Duration.formatSeconds(totalDuration))")
                    .font(.system(size: 13))
                    .foregroundColor(SCTheme.textSecondary)
            }

            Spacer()

            Image(systemName: "chevron.right")
                .font(.system(size: 14, weight: .semibold))
                .foregroundColor(SCTheme.textMuted)
        }
        .padding(.vertical, 6)
        .contentShape(Rectangle())
    }
}

struct PlaylistCollageArtwork: View {
    let tracks: [Track]
    var size: CGFloat = 64

    var body: some View {
        Group {
            if tracks.isEmpty {
                ZStack {
                    SCTheme.surfaceElevated
                    Image(systemName: "music.note.list")
                        .font(.system(size: size * 0.35))
                        .foregroundColor(SCTheme.orange)
                }
            } else if tracks.count < 4 {
                TrackArtworkView(track: tracks[0], size: size, cornerRadius: 6)
            } else {
                let half = size / 2
                VStack(spacing: 0) {
                    HStack(spacing: 0) {
                        TrackArtworkView(track: tracks[0], size: half, cornerRadius: 0)
                        TrackArtworkView(track: tracks[1], size: half, cornerRadius: 0)
                    }
                    HStack(spacing: 0) {
                        TrackArtworkView(track: tracks[2], size: half, cornerRadius: 0)
                        TrackArtworkView(track: tracks[3], size: half, cornerRadius: 0)
                    }
                }
                .frame(width: size, height: size)
                .clipShape(RoundedRectangle(cornerRadius: 6))
            }
        }
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: 6))
    }
}
