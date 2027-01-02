import SwiftUI

struct TrackArtworkView: View {
    @EnvironmentObject var library: LibraryStore
    let track: Track
    var size: CGFloat = 52
    var cornerRadius: CGFloat = 4

    @State private var loadedRemoteImage: UIImage?

    var body: some View {
        Group {
            if let image = library.artworkImage(for: track) ?? loadedRemoteImage {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFill()
            } else {
                placeholderView
                    .task(id: track.artworkURL) {
                        await loadRemoteThumbnailIfNeeded()
                    }
            }
        }
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: cornerRadius))
    }

    private func loadRemoteThumbnailIfNeeded() async {
        guard track.artworkFileName == nil,
              let rawURLStr = track.artworkURL,
              !rawURLStr.isEmpty else { return }
        // Use official SoundCloud -t300x300 cover for list rows (<= 90pt) with fallback to rawURLStr
        let fastURLStr = size <= 90
            ? rawURLStr.replacingOccurrences(of: "-t500x500", with: "-t300x300")
            : rawURLStr
        if let existing = library.artworkImage(for: track) {
            loadedRemoteImage = existing
            return
        }

        var fetchedData: Data?
        if let fastURL = URL(string: fastURLStr),
           let (d, resp) = try? await URLSession.shared.data(from: fastURL),
           (resp as? HTTPURLResponse)?.statusCode == 200 {
            fetchedData = d
        } else if fastURLStr != rawURLStr,
                  let origURL = URL(string: rawURLStr),
                  let (d, resp) = try? await URLSession.shared.data(from: origURL),
                  (resp as? HTTPURLResponse)?.statusCode == 200 {
            fetchedData = d
        }
        guard let data = fetchedData, !Task.isCancelled else { return }

        let decoded: UIImage? = await Task.detached(priority: .utility) {
            guard let img = UIImage(data: data) else { return nil }
            let px = max(120, min(500, size * 2.5))
            return img.preparingThumbnail(of: CGSize(width: px, height: px)) ?? img
        }.value

        if let decoded, !Task.isCancelled {
            library.cacheRemoteArtwork(decoded, for: rawURLStr)
            loadedRemoteImage = decoded
        }
    }

    private var placeholderView: some View {
        ZStack {
            LinearGradient(
                colors: [SCTheme.surfaceElevated, SCTheme.surface],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
            Image(systemName: "waveform")
                .font(.system(size: size * 0.36, weight: .semibold))
                .foregroundColor(SCTheme.orange.opacity(0.85))
        }
    }
}

struct TrackRowView: View {
    @EnvironmentObject var player: AudioPlayerService
    @EnvironmentObject var library: LibraryStore
    @EnvironmentObject var soundcloud: SoundCloudDownloader

    let track: Track
    let onTap: () -> Void
    let onAddToPlaylist: () -> Void
    let onDelete: () -> Void

    private var isCurrent: Bool {
        player.currentTrack?.id == track.id
    }

    private var isDownloadingThis: Bool {
        soundcloud.downloadingTrackIDs.contains(track.id)
    }

    var body: some View {
        HStack(spacing: 12) {
            // Track artwork + active playing indicator
            ZStack {
                TrackArtworkView(track: track, size: 52, cornerRadius: 4)
                if isCurrent {
                    RoundedRectangle(cornerRadius: 4)
                        .fill(Color.black.opacity(0.48))
                        .frame(width: 52, height: 52)
                    if player.isBuffering {
                        ProgressView()
                            .tint(SCTheme.orange)
                    } else {
                        Image(systemName: player.isPlaying ? "waveform" : "pause.fill")
                            .font(.system(size: 18, weight: .bold))
                            .foregroundColor(SCTheme.orange)
                    }
                }
            }

            // Track title, artist, duration
            VStack(alignment: .leading, spacing: 3) {
                Text(track.title)
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundColor(isCurrent ? SCTheme.orange : .white)
                    .lineLimit(1)

                HStack(spacing: 6) {
                    Text(track.artist)
                        .font(.system(size: 13))
                        .foregroundColor(SCTheme.textSecondary)
                        .lineLimit(1)

                    Text("•")
                        .font(.system(size: 10))
                        .foregroundColor(SCTheme.textMuted)

                    Text(Duration.formatSeconds(track.duration))
                        .font(.system(size: 12))
                        .foregroundColor(SCTheme.textMuted)
                }
            }

            Spacer(minLength: 4)

            // Кнопка скачивания конкретного трека в оффлайн
            if track.isDownloadedOffline {
                Image(systemName: "arrow.down.circle.fill")
                    .font(.system(size: 19))
                    .foregroundColor(SCTheme.orange)
                    .frame(width: 34, height: 36)
            } else if isDownloadingThis {
                ProgressView()
                    .tint(SCTheme.orange)
                    .frame(width: 34, height: 36)
            } else if track.transcodingURL != nil || track.soundcloudID != nil {
                Button {
                    Task {
                        try? await soundcloud.downloadSingleSyncedTrack(track, library: library)
                    }
                } label: {
                    Image(systemName: "arrow.down.circle")
                        .font(.system(size: 19))
                        .foregroundColor(SCTheme.textSecondary)
                        .frame(width: 34, height: 36)
                }
                .buttonStyle(.plain)
            }

            // Track menu
            Menu {
                if !track.isDownloadedOffline && (track.transcodingURL != nil || track.soundcloudID != nil) {
                    Button {
                        Task {
                            try? await soundcloud.downloadSingleSyncedTrack(track, library: library)
                        }
                    } label: {
                        Label("Скачать в оффлайн", systemImage: "arrow.down.circle")
                    }
                } else if track.isDownloadedOffline && track.soundcloudID != nil {
                    Button {
                        library.removeOfflineCopy(for: track)
                    } label: {
                        Label("Удалить оффлайн-копию", systemImage: "icloud.slash")
                    }
                }

                Button {
                    onAddToPlaylist()
                } label: {
                    Label("Добавить в плейлист", systemImage: "text.badge.plus")
                }

                Button(role: .destructive) {
                    onDelete()
                } label: {
                    Label("Удалить из списка", systemImage: "trash")
                }
            } label: {
                Image(systemName: "ellipsis")
                    .font(.system(size: 16))
                    .foregroundColor(SCTheme.textSecondary)
                    .frame(width: 34, height: 36)
            }
        }
        .padding(.vertical, 7)
        .padding(.horizontal, 16)
        .background(isCurrent ? Color.white.opacity(0.04) : Color.clear)
        .contentShape(Rectangle())
        .onTapGesture(perform: onTap)
    }
}

struct AddToPlaylistSheet: View {
    @EnvironmentObject var library: LibraryStore
    @Environment(\.dismiss) private var dismiss
    let track: Track

    @State private var newPlaylistName = ""

    var body: some View {
        NavigationStack {
            ZStack {
                SCTheme.background.ignoresSafeArea()

                List {
                    Section {
                        HStack {
                            TextField("Новый плейлист...", text: $newPlaylistName)
                                .foregroundColor(.white)
                            Button("Создать") {
                                library.createPlaylist(name: newPlaylistName, initialTrack: track)
                                newPlaylistName = ""
                                dismiss()
                            }
                            .disabled(newPlaylistName.trimmingCharacters(in: .whitespaces).isEmpty)
                            .foregroundColor(SCTheme.orange)
                            .fontWeight(.semibold)
                        }
                        .listRowBackground(SCTheme.surface)
                    }

                    Section("Мои плейлисты") {
                        if library.playlists.isEmpty {
                            Text("Плейлистов пока нет")
                                .foregroundColor(SCTheme.textSecondary)
                                .listRowBackground(SCTheme.surface)
                        } else {
                            ForEach(library.playlists) { playlist in
                                let alreadyIn = playlist.trackIDs.contains(track.id)
                                Button {
                                    library.addTrack(track, to: playlist)
                                    dismiss()
                                } label: {
                                    HStack {
                                        Text(playlist.name)
                                            .foregroundColor(.white)
                                        Spacer()
                                        if alreadyIn {
                                            Image(systemName: "checkmark")
                                                .foregroundColor(SCTheme.orange)
                                        }
                                    }
                                }
                                .listRowBackground(SCTheme.surface)
                            }
                        }
                    }
                }
                .scrollContentBackground(.hidden)
            }
            .navigationTitle("В плейлист")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Закрыть") { dismiss() }
                        .foregroundColor(SCTheme.orange)
                }
            }
        }
    }
}
