import SwiftUI

struct TrackArtworkView: View {
    @EnvironmentObject var library: LibraryStore
    let track: Track
    var size: CGFloat = 52
    var cornerRadius: CGFloat = 4

    var body: some View {
        Group {
            if let image = library.artworkImage(for: track) {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFill()
            } else {
                ZStack {
                    LinearGradient(
                        colors: [SCTheme.surfaceElevated, SCTheme.surface],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                    Image(systemName: "waveform")
                        .font(.system(size: size * 0.38, weight: .semibold))
                        .foregroundColor(SCTheme.orange.opacity(0.85))
                }
            }
        }
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: cornerRadius))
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

    @State private var isDownloadingThis = false

    private var isCurrent: Bool {
        player.currentTrack?.id == track.id
    }

    var body: some View {
        HStack(spacing: 12) {
            ZStack {
                TrackArtworkView(track: track, size: 52, cornerRadius: 4)
                if isCurrent && player.isPlaying {
                    RoundedRectangle(cornerRadius: 4)
                        .fill(Color.black.opacity(0.45))
                        .frame(width: 52, height: 52)
                    Image(systemName: "waveform")
                        .font(.system(size: 18, weight: .bold))
                        .foregroundColor(SCTheme.orange)
                }
            }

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

            Spacer()

            // Кнопка скачивания конкретного трека в оффлайн (как в ВК)
            if track.isDownloadedOffline {
                Image(systemName: "arrow.down.circle.fill")
                    .font(.system(size: 18))
                    .foregroundColor(SCTheme.orange)
                    .frame(width: 32, height: 36)
            } else if isDownloadingThis {
                ProgressView()
                    .tint(SCTheme.orange)
                    .frame(width: 32, height: 36)
            } else if track.transcodingURL != nil {
                Button {
                    isDownloadingThis = true
                    Task {
                        try? await soundcloud.downloadSingleSyncedTrack(track, library: library)
                        isDownloadingThis = false
                    }
                } label: {
                    Image(systemName: "arrow.down.circle")
                        .font(.system(size: 18))
                        .foregroundColor(SCTheme.textSecondary)
                        .frame(width: 32, height: 36)
                }
            }

            Menu {
                Button {
                    onAddToPlaylist()
                } label: {
                    Label("Добавить в плейлист", systemImage: "text.badge.plus")
                }

                Button(role: .destructive) {
                    onDelete()
                } label: {
                    Label("Удалить", systemImage: "trash")
                }
            } label: {
                Image(systemName: "ellipsis")
                    .font(.system(size: 16))
                    .foregroundColor(SCTheme.textSecondary)
                    .frame(width: 36, height: 36)
            }
        }
        .padding(.vertical, 6)
        .padding(.horizontal, 16)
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
