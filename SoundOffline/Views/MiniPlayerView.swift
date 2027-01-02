import SwiftUI

struct MiniPlayerView: View {
    @EnvironmentObject var player: AudioPlayerService
    @EnvironmentObject var library: LibraryStore

    private var activeTrack: Track? {
        guard let current = player.currentTrack else { return nil }
        return library.tracks.first(where: { $0.id == current.id }) ?? current
    }

    var body: some View {
        if let track = activeTrack {
            VStack(spacing: 0) {
                // SoundCloud thin progress line (isolated observer so row artwork/labels never re-render on ticks)
                MiniPlayerProgressLine(tracker: player.timeTracker, fallbackDuration: track.duration)

                HStack(spacing: 12) {
                    TrackArtworkView(track: track, size: 42, cornerRadius: 4)

                    VStack(alignment: .leading, spacing: 2) {
                        Text(track.title)
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundColor(.white)
                            .lineLimit(1)
                        HStack(spacing: 5) {
                            if track.isDownloadedOffline {
                                Circle()
                                    .fill(SCTheme.orange)
                                    .frame(width: 5, height: 5)
                            }
                            Text(track.artist)
                                .font(.system(size: 12))
                                .foregroundColor(SCTheme.textSecondary)
                                .lineLimit(1)
                        }
                    }

                    Spacer()

                    Button {
                        player.togglePlayPause()
                    } label: {
                        if player.isBuffering {
                            ProgressView()
                                .tint(SCTheme.orange)
                                .frame(width: 36, height: 36)
                        } else {
                            Image(systemName: player.isPlaying ? "pause.fill" : "play.fill")
                                .font(.system(size: 20))
                                .foregroundColor(.white)
                                .frame(width: 36, height: 36)
                        }
                    }

                    Button {
                        player.next()
                    } label: {
                        Image(systemName: "forward.end.fill")
                            .font(.system(size: 18))
                            .foregroundColor(.white)
                            .frame(width: 34, height: 36)
                    }
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
                .background(SCTheme.surface)
                .contentShape(Rectangle())
                .onTapGesture {
                    withAnimation(.spring(response: 0.34, dampingFraction: 0.86)) {
                        player.showFullPlayer = true
                    }
                }
                .gesture(
                    DragGesture(minimumDistance: 16)
                        .onEnded { val in
                            if val.translation.height < -25 {
                                withAnimation(.spring(response: 0.34, dampingFraction: 0.86)) {
                                    player.showFullPlayer = true
                                }
                            } else if val.translation.width < -50 {
                                player.next()
                            } else if val.translation.width > 50 {
                                player.previous()
                            }
                        }
                )
            }
        }
    }
}

private struct MiniPlayerProgressLine: View {
    @ObservedObject var tracker: PlaybackTimeTracker
    let fallbackDuration: TimeInterval

    var body: some View {
        GeometryReader { geo in
            let dur = tracker.duration > 0 ? tracker.duration : fallbackDuration
            let progress = dur > 0 ? min(1, max(0, tracker.currentTime / dur)) : 0
            ZStack(alignment: .leading) {
                Rectangle()
                    .fill(SCTheme.divider)
                Rectangle()
                    .fill(SCTheme.orange)
                    .frame(width: geo.size.width * progress)
            }
        }
        .frame(height: 2.5)
    }
}
