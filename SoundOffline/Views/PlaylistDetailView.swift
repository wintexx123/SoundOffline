import SwiftUI

struct PlaylistDetailView: View {
    @EnvironmentObject var library: LibraryStore
    @EnvironmentObject var player: AudioPlayerService
    let playlistID: UUID

    @State private var showTrackPicker = false
    @State private var trackForPlaylist: Track?

    private var playlist: Playlist? {
        library.playlists.first { $0.id == playlistID }
    }

    var body: some View {
        ZStack {
            SCTheme.background.ignoresSafeArea()

            if let playlist {
                let playlistTracks = library.tracks(in: playlist)

                ScrollView {
                    VStack(spacing: 16) {
                        // Header
                        VStack(spacing: 12) {
                            PlaylistCollageArtwork(tracks: playlistTracks, size: 170)
                                .shadow(color: .black.opacity(0.5), radius: 14, y: 6)

                            Text(playlist.name)
                                .font(.system(size: 22, weight: .bold))
                                .foregroundColor(.white)

                            Text("\(playlistTracks.count) трек(ов)")
                                .font(.system(size: 13))
                                .foregroundColor(SCTheme.textSecondary)
                        }
                        .padding(.top, 12)

                        // Play & Shuffle buttons
                        if !playlistTracks.isEmpty {
                            HStack(spacing: 12) {
                                Button {
                                    if let first = playlistTracks.first {
                                        player.isShuffleEnabled = false
                                        player.play(track: first, in: playlistTracks)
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
                                    player.playShuffled(tracks: playlistTracks)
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
                        }

                        // Tracks list
                        if playlistTracks.isEmpty {
                            VStack(spacing: 10) {
                                Text("Плейлист пуст")
                                    .font(.system(size: 16, weight: .semibold))
                                    .foregroundColor(.white)
                                Button {
                                    showTrackPicker = true
                                } label: {
                                    Text("Добавить треки из медиатеки")
                                        .font(.system(size: 14, weight: .semibold))
                                        .foregroundColor(SCTheme.orange)
                                }
                            }
                            .padding(.top, 40)
                        } else {
                            LazyVStack(spacing: 0) {
                                ForEach(Array(playlistTracks.enumerated()), id: \.element.id) { idx, track in
                                    TrackRowView(
                                        track: track,
                                        onTap: {
                                            if player.currentTrack?.id == track.id {
                                                withAnimation(.spring(response: 0.34, dampingFraction: 0.86)) {
                                                    player.showFullPlayer = true
                                                }
                                            } else {
                                                player.play(track: track, in: playlistTracks)
                                            }
                                        },
                                        onAddToPlaylist: {
                                            trackForPlaylist = track
                                        },
                                        onDelete: {
                                            library.removeTrack(at: IndexSet(integer: idx), from: playlist)
                                        }
                                    )
                                }
                            }
                        }
                    }
                    .padding(.bottom, 24)
                }
                .toolbar {
                    ToolbarItem(placement: .topBarTrailing) {
                        Button {
                            showTrackPicker = true
                        } label: {
                            Image(systemName: "plus")
                                .foregroundColor(SCTheme.orange)
                                .fontWeight(.bold)
                        }
                    }
                }
                .sheet(isPresented: $showTrackPicker) {
                    PickTracksForPlaylistSheet(playlist: playlist)
                }
                .sheet(item: $trackForPlaylist) { track in
                    AddToPlaylistSheet(track: track)
                }
            }
        }
        .navigationBarTitleDisplayMode(.inline)
    }
}

struct PickTracksForPlaylistSheet: View {
    @EnvironmentObject var library: LibraryStore
    @Environment(\.dismiss) private var dismiss
    let playlist: Playlist

    var body: some View {
        NavigationStack {
            ZStack {
                SCTheme.background.ignoresSafeArea()
                List {
                    ForEach(library.tracks) { track in
                        let inPlaylist = library.playlists.first(where: { $0.id == playlist.id })?.trackIDs.contains(track.id) ?? false
                        Button {
                            if !inPlaylist {
                                library.addTrack(track, to: playlist)
                            }
                        } label: {
                            HStack(spacing: 12) {
                                TrackArtworkView(track: track, size: 42, cornerRadius: 4)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(track.title)
                                        .foregroundColor(.white)
                                        .font(.system(size: 15, weight: .semibold))
                                        .lineLimit(1)
                                    Text(track.artist)
                                        .foregroundColor(SCTheme.textSecondary)
                                        .font(.system(size: 12))
                                        .lineLimit(1)
                                }
                                Spacer()
                                Image(systemName: inPlaylist ? "checkmark.circle.fill" : "plus.circle")
                                    .foregroundColor(inPlaylist ? SCTheme.orange : SCTheme.textSecondary)
                                    .font(.system(size: 20))
                            }
                        }
                        .listRowBackground(SCTheme.surface)
                    }
                }
                .scrollContentBackground(.hidden)
            }
            .navigationTitle("Добавить в плейлист")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Готово") { dismiss() }
                        .foregroundColor(SCTheme.orange)
                        .fontWeight(.semibold)
                }
            }
        }
    }
}
