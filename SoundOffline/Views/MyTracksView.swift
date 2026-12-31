import SwiftUI

struct MyTracksView: View {
    @EnvironmentObject var library: LibraryStore
    @EnvironmentObject var player: AudioPlayerService
    @EnvironmentObject var soundcloud: SoundCloudDownloader

    @State private var searchText = ""
    @State private var showImportSheet = false
    @State private var showTokenSheet = false
    @State private var trackForPlaylist: Track?

    private var filteredTracks: [Track] {
        let q = searchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !q.isEmpty else { return library.tracks }
        return library.tracks.filter {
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
                        .padding(.bottom, 14)

                        // SoundCloud-style header action buttons
                        let playableTracks = filteredTracks.filter { $0.isDownloadedOffline }
                        if !playableTracks.isEmpty {
                            HStack(spacing: 12) {
                                Button {
                                    if let first = playableTracks.first {
                                        player.isShuffleEnabled = false
                                        player.play(track: first, in: playableTracks)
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
                                    .foregroundColor(.white)
                                    .cornerRadius(24)
                                }

                                Button {
                                    player.playShuffled(tracks: playableTracks)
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
                            .padding(.bottom, 16)
                        }

                        if filteredTracks.isEmpty {
                            VStack(spacing: 14) {
                                Image(systemName: "waveform.circle")
                                    .font(.system(size: 56))
                                    .foregroundColor(SCTheme.orange.opacity(0.8))
                                Text(library.tracks.isEmpty ? "Пока нет треков" : "Ничего не найдено")
                                    .font(.system(size: 18, weight: .bold))
                                    .foregroundColor(.white)
                                Text("Войди по SoundCloud токену, чтобы загрузить свои лайки и плейлисты в оффлайн")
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
                                            .foregroundColor(.white)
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
                                            if track.isDownloadedOffline {
                                                let offlineQueue = filteredTracks.filter { $0.isDownloadedOffline }
                                                player.play(track: track, in: offlineQueue)
                                            } else {
                                                Task {
                                                    try? await soundcloud.downloadSingleSyncedTrack(track, library: library)
                                                    if let updated = library.tracks.first(where: { $0.id == track.id }),
                                                       updated.isDownloadedOffline {
                                                        let offlineQueue = library.tracks.filter { $0.isDownloadedOffline }
                                                        player.play(track: updated, in: offlineQueue)
                                                    }
                                                }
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
