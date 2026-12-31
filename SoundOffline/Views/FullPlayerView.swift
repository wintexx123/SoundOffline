import SwiftUI

struct FullPlayerView: View {
    @EnvironmentObject var player: AudioPlayerService
    @EnvironmentObject var library: LibraryStore
    @Environment(\.dismiss) private var dismiss

    @State private var showPlaylistPicker = false

    var body: some View {
        ZStack {
            SCTheme.background.ignoresSafeArea()

            if let track = player.currentTrack {
                // Blurred artwork background like SoundCloud
                if let art = library.artworkImage(for: track) {
                    Image(uiImage: art)
                        .resizable()
                        .scaledToFill()
                        .ignoresSafeArea()
                        .blur(radius: 55)
                        .opacity(0.35)
                }

                LinearGradient(
                    colors: [Color.black.opacity(0.45), SCTheme.background.opacity(0.92), SCTheme.background],
                    startPoint: .top,
                    endPoint: .bottom
                )
                .ignoresSafeArea()

                VStack(spacing: 0) {
                    // Top bar
                    HStack {
                        Button {
                            dismiss()
                        } label: {
                            Image(systemName: "chevron.down")
                                .font(.system(size: 20, weight: .semibold))
                                .foregroundColor(.white)
                                .frame(width: 40, height: 40)
                        }

                        Spacer()

                        HStack(spacing: 6) {
                            Circle()
                                .fill(SCTheme.orange)
                                .frame(width: 6, height: 6)
                            Text("OFFLINE")
                                .font(.system(size: 11, weight: .bold))
                                .tracking(1.2)
                                .foregroundColor(SCTheme.textSecondary)
                        }

                        Spacer()

                        Button {
                            showPlaylistPicker = true
                        } label: {
                            Image(systemName: "text.badge.plus")
                                .font(.system(size: 18, weight: .semibold))
                                .foregroundColor(.white)
                                .frame(width: 40, height: 40)
                        }
                    }
                    .padding(.horizontal, 16)
                    .padding(.top, 8)

                    Spacer()

                    // Artwork
                    TrackArtworkView(track: track, size: 300, cornerRadius: 10)
                        .shadow(color: .black.opacity(0.55), radius: 24, y: 12)
                        .scaleEffect(player.isPlaying ? 1.0 : 0.94)
                        .animation(.spring(response: 0.35, dampingFraction: 0.75), value: player.isPlaying)

                    Spacer()

                    // Track title & artist
                    VStack(alignment: .leading, spacing: 6) {
                        Text(track.title)
                            .font(.system(size: 22, weight: .bold))
                            .foregroundColor(.white)
                            .lineLimit(2)

                        Text(track.artist)
                            .font(.system(size: 15, weight: .medium))
                            .foregroundColor(SCTheme.textSecondary)
                            .lineLimit(1)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 24)
                    .padding(.bottom, 20)

                    // SoundCloud Waveform + Time Badges
                    VStack(spacing: 8) {
                        let progress = player.duration > 0 ? player.currentTime / player.duration : 0
                        WaveformView(samples: player.currentWaveform, progress: progress) { newProgress in
                            player.seek(progress: newProgress)
                        }
                        .frame(height: 64)

                        HStack {
                            Text(Duration.formatSeconds(player.currentTime))
                                .font(.system(size: 11, weight: .bold, design: .monospaced))
                                .foregroundColor(SCTheme.orange)
                                .padding(.horizontal, 6)
                                .padding(.vertical, 3)
                                .background(Color.black.opacity(0.75))
                                .cornerRadius(4)

                            Spacer()

                            Text(Duration.formatSeconds(player.duration > 0 ? player.duration : track.duration))
                                .font(.system(size: 11, weight: .bold, design: .monospaced))
                                .foregroundColor(.white)
                                .padding(.horizontal, 6)
                                .padding(.vertical, 3)
                                .background(Color.black.opacity(0.75))
                                .cornerRadius(4)
                        }
                    }
                    .padding(.horizontal, 24)
                    .padding(.bottom, 28)

                    // Playback controls
                    HStack(spacing: 28) {
                        Button {
                            player.toggleShuffle()
                        } label: {
                            Image(systemName: "shuffle")
                                .font(.system(size: 20, weight: .semibold))
                                .foregroundColor(player.isShuffleEnabled ? SCTheme.orange : SCTheme.textSecondary)
                        }

                        Button {
                            player.previous()
                        } label: {
                            Image(systemName: "backward.end.fill")
                                .font(.system(size: 28))
                                .foregroundColor(.white)
                        }

                        Button {
                            player.togglePlayPause()
                        } label: {
                            ZStack {
                                Circle()
                                    .fill(SCTheme.orange)
                                    .frame(width: 68, height: 68)
                                Image(systemName: player.isPlaying ? "pause.fill" : "play.fill")
                                    .font(.system(size: 28))
                                    .foregroundColor(.white)
                                    .offset(x: player.isPlaying ? 0 : 2)
                            }
                        }

                        Button {
                            player.next()
                        } label: {
                            Image(systemName: "forward.end.fill")
                                .font(.system(size: 28))
                                .foregroundColor(.white)
                        }

                        Button {
                            player.cycleRepeatMode()
                        } label: {
                            Image(systemName: player.repeatMode.iconName)
                                .font(.system(size: 20, weight: .semibold))
                                .foregroundColor(player.repeatMode == .off ? SCTheme.textSecondary : SCTheme.orange)
                        }
                    }
                    .padding(.bottom, 36)
                }
                .sheet(isPresented: $showPlaylistPicker) {
                    AddToPlaylistSheet(track: track)
                }
            }
        }
    }
}
