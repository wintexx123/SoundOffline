import SwiftUI
import UIKit

struct FullPlayerView: View {
    @EnvironmentObject var player: AudioPlayerService
    @EnvironmentObject var library: LibraryStore
    @EnvironmentObject var soundcloud: SoundCloudDownloader

    @State private var showPlaylistPicker = false
    @State private var dragOffsetY: CGFloat = 0
    @State private var showCenterPlayFlash = false

    private var currentTrackSnapshot: Track? {
        guard let current = player.currentTrack else { return nil }
        return library.tracks.first(where: { $0.id == current.id }) ?? current
    }

    private func collapsePlayer() {
        withAnimation(.spring(response: 0.32, dampingFraction: 0.86)) {
            dragOffsetY = 0
            player.showFullPlayer = false
        }
    }

    var body: some View {
        GeometryReader { screenGeo in
            let dismissProgress = min(1.0, Double(max(0, dragOffsetY) / 320.0))

            ZStack {
                // Dimmed backdrop behind dragging card
                Color.black
                    .opacity(0.65 * (1.0 - dismissProgress))
                    .ignoresSafeArea()
                    .onTapGesture {
                        collapsePlayer()
                    }

                if let track = currentTrackSnapshot {
                    // Main draggable full-screen SoundCloud player container
                    ZStack {
                        SCTheme.background.ignoresSafeArea()

                        // Full-bleed SoundCloud background artwork
                        Group {
                            if let art = library.artworkImage(for: track) {
                                Image(uiImage: art)
                                    .resizable()
                                    .scaledToFill()
                            } else if let urlStr = track.artworkURL, let url = URL(string: urlStr) {
                                AsyncImage(url: url) { phase in
                                    if case .success(let img) = phase {
                                        img.resizable().scaledToFill()
                                    } else {
                                        SCTheme.background
                                    }
                                }
                            }
                        }
                        .frame(width: screenGeo.size.width, height: screenGeo.size.height)
                        .clipped()
                        .blur(radius: 34)
                        .opacity(0.48)
                        .ignoresSafeArea()

                        LinearGradient(
                            colors: [
                                Color.black.opacity(0.62),
                                Color.black.opacity(0.28),
                                SCTheme.background.opacity(0.92),
                                SCTheme.background
                            ],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                        .ignoresSafeArea()

                        VStack(spacing: 0) {
                            // Top swipe grabber indicator
                            Capsule()
                                .fill(Color.white.opacity(0.38))
                                .frame(width: 40, height: 5)
                                .padding(.top, 10)
                                .padding(.bottom, 10)

                            // Top Bar: SoundCloud Black Title/Artist Pills on Left + Minimize Arrow on Top-Right
                            HStack(alignment: .top, spacing: 12) {
                                VStack(alignment: .leading, spacing: 6) {
                                    Text(track.title)
                                        .font(.system(size: 18, weight: .bold))
                                        .foregroundColor(.white)
                                        .lineLimit(2)
                                        .padding(.horizontal, 10)
                                        .padding(.vertical, 6)
                                        .background(Color.black.opacity(0.84))
                                        .cornerRadius(4)

                                    HStack(spacing: 6) {
                                        Text(track.artist)
                                            .font(.system(size: 14, weight: .medium))
                                            .foregroundColor(Color(white: 0.82))
                                            .lineLimit(1)
                                            .padding(.horizontal, 9)
                                            .padding(.vertical, 4)
                                            .background(Color.black.opacity(0.78))
                                            .cornerRadius(4)

                                        if track.isDownloadedOffline {
                                            HStack(spacing: 4) {
                                                Image(systemName: "arrow.down.circle.fill")
                                                    .font(.system(size: 11))
                                                Text("ОФФЛАЙН")
                                                    .font(.system(size: 10, weight: .bold))
                                            }
                                            .foregroundColor(SCTheme.orange)
                                            .padding(.horizontal, 8)
                                            .padding(.vertical, 4)
                                            .background(Color.black.opacity(0.82))
                                            .cornerRadius(4)
                                        }
                                    }
                                }

                                Spacer(minLength: 4)

                                // Top-Right Minimize Down-Arrow Button
                                Button {
                                    collapsePlayer()
                                } label: {
                                    ZStack {
                                        Circle()
                                            .fill(Color.black.opacity(0.78))
                                            .frame(width: 42, height: 42)
                                            .overlay(
                                                Circle()
                                                    .stroke(Color.white.opacity(0.18), lineWidth: 0.8)
                                            )
                                        Image(systemName: "chevron.down")
                                            .font(.system(size: 18, weight: .bold))
                                            .foregroundColor(.white)
                                            .offset(y: 1)
                                    }
                                }
                                .accessibilityLabel("Свернуть плеер")
                            }
                            .padding(.horizontal, 18)

                            Spacer(minLength: 12)

                            // Center Artwork (Tap to Play/Pause like SoundCloud)
                            let artSize = min(screenGeo.size.width - 56, screenGeo.size.height * 0.36)
                            ZStack {
                                TrackArtworkView(track: track, size: max(180, artSize), cornerRadius: 8)
                                    .shadow(color: .black.opacity(0.6), radius: 22, y: 10)
                                    .scaleEffect(player.isPlaying ? 1.0 : 0.95)
                                    .animation(.spring(response: 0.32, dampingFraction: 0.78), value: player.isPlaying)

                                if showCenterPlayFlash || player.isBuffering {
                                    Circle()
                                        .fill(Color.black.opacity(0.68))
                                        .frame(width: 68, height: 68)
                                    if player.isBuffering {
                                        ProgressView()
                                            .tint(SCTheme.orange)
                                            .scaleEffect(1.2)
                                    } else {
                                        Image(systemName: player.isPlaying ? "play.fill" : "pause.fill")
                                            .font(.system(size: 28, weight: .bold))
                                            .foregroundColor(.white)
                                    }
                                }
                            }
                            .onTapGesture {
                                player.togglePlayPause()
                                withAnimation(.easeOut(duration: 0.15)) {
                                    showCenterPlayFlash = true
                                }
                                DispatchQueue.main.asyncAfter(deadline: .now() + 0.45) {
                                    withAnimation(.easeIn(duration: 0.2)) {
                                        showCenterPlayFlash = false
                                    }
                                }
                            }

                            Spacer(minLength: 14)

                            // Quick Action Row (Save Offline & Add to Playlist)
                            HStack(spacing: 18) {
                                let isDownloading = soundcloud.downloadingTrackIDs.contains(track.id)
                                if track.isDownloadedOffline {
                                    Label("Сохранено", systemImage: "arrow.down.circle.fill")
                                        .font(.system(size: 13, weight: .semibold))
                                        .foregroundColor(SCTheme.orange)
                                        .padding(.horizontal, 12)
                                        .padding(.vertical, 7)
                                        .background(Color.white.opacity(0.08))
                                        .cornerRadius(18)
                                } else if isDownloading {
                                    HStack(spacing: 6) {
                                        ProgressView().tint(SCTheme.orange).scaleEffect(0.8)
                                        Text("Скачивание...")
                                            .font(.system(size: 13, weight: .semibold))
                                            .foregroundColor(SCTheme.orange)
                                    }
                                    .padding(.horizontal, 12)
                                    .padding(.vertical, 7)
                                    .background(Color.white.opacity(0.08))
                                    .cornerRadius(18)
                                } else if track.transcodingURL != nil || track.soundcloudID != nil {
                                    Button {
                                        Task {
                                            try? await soundcloud.downloadSingleSyncedTrack(track, library: library)
                                        }
                                    } label: {
                                        Label("Скачать оффлайн", systemImage: "arrow.down.circle")
                                            .font(.system(size: 13, weight: .semibold))
                                            .foregroundColor(.white)
                                            .padding(.horizontal, 12)
                                            .padding(.vertical, 7)
                                            .background(Color.white.opacity(0.10))
                                            .cornerRadius(18)
                                    }
                                }

                                Spacer()

                                Button {
                                    showPlaylistPicker = true
                                } label: {
                                    Label("В плейлист", systemImage: "text.badge.plus")
                                        .font(.system(size: 13, weight: .semibold))
                                        .foregroundColor(.white)
                                        .padding(.horizontal, 12)
                                        .padding(.vertical, 7)
                                        .background(Color.white.opacity(0.10))
                                        .cornerRadius(18)
                                }
                            }
                            .padding(.horizontal, 22)
                            .padding(.bottom, 14)

                            // SoundCloud Gliding Mirrored Waveform + Quick Scrubber (isolated high-FPS observer)
                            LiveWaveformContainer(
                                player: player,
                                tracker: player.timeTracker,
                                fallbackDuration: track.duration
                            )
                            .padding(.horizontal, 18)
                            .padding(.bottom, 20)

                            // Transport Controls
                            HStack(spacing: 0) {
                                Button {
                                    UIImpactFeedbackGenerator(style: .light).impactOccurred()
                                    withAnimation(.easeInOut(duration: 0.24)) {
                                        player.toggleShuffle()
                                    }
                                } label: {
                                    HStack(spacing: 5) {
                                        ZStack {
                                            Capsule()
                                                .fill(Color.white.opacity(player.isShuffleEnabled ? 0.14 : 0.04))
                                                .frame(width: 36, height: 30)
                                                .overlay(
                                                    Capsule()
                                                        .stroke(Color.white.opacity(player.isShuffleEnabled ? 0.95 : 0.68), lineWidth: 1.2)
                                                )

                                            Image(systemName: "shuffle")
                                                .font(.system(size: 15.5, weight: .semibold))
                                                .foregroundColor(player.isShuffleEnabled ? .white : SCTheme.textSecondary)
                                        }

                                        Circle()
                                            .fill(Color.white)
                                            .frame(width: 5.5, height: 5.5)
                                            .shadow(color: .white.opacity(player.isShuffleEnabled ? 0.85 : 0.0), radius: 3.5)
                                            .opacity(player.isShuffleEnabled ? 1.0 : 0.0)
                                            .scaleEffect(player.isShuffleEnabled ? 1.0 : 0.35)
                                    }
                                    .animation(.easeInOut(duration: 0.24), value: player.isShuffleEnabled)
                                    .frame(maxWidth: .infinity)
                                }

                                Button {
                                    player.previous()
                                } label: {
                                    Image(systemName: "backward.end.fill")
                                        .font(.system(size: 26))
                                        .foregroundColor(.white)
                                        .frame(maxWidth: .infinity)
                                }

                                Button {
                                    player.togglePlayPause()
                                } label: {
                                    ZStack {
                                        Circle()
                                            .fill(SCTheme.orange)
                                            .frame(width: 66, height: 66)
                                            .shadow(color: SCTheme.orange.opacity(0.35), radius: 10, y: 4)

                                        if player.isBuffering {
                                            ProgressView()
                                                .tint(SCTheme.onAccent)
                                        } else {
                                            Image(systemName: player.isPlaying ? "pause.fill" : "play.fill")
                                                .font(.system(size: 27, weight: .bold))
                                                .foregroundColor(SCTheme.onAccent)
                                                .offset(x: player.isPlaying ? 0 : 2)
                                        }
                                    }
                                    .frame(maxWidth: .infinity)
                                }

                                Button {
                                    player.next()
                                } label: {
                                    Image(systemName: "forward.end.fill")
                                        .font(.system(size: 26))
                                        .foregroundColor(.white)
                                        .frame(maxWidth: .infinity)
                                }

                                Button {
                                    player.cycleRepeatMode()
                                } label: {
                                    Image(systemName: player.repeatMode.iconName)
                                        .font(.system(size: 19, weight: .semibold))
                                        .foregroundColor(player.repeatMode == .off ? SCTheme.textSecondary : SCTheme.orange)
                                        .frame(maxWidth: .infinity)
                                }
                            }
                            .padding(.horizontal, 12)
                            .padding(.bottom, 26)
                        }
                    }
                    .clipShape(RoundedRectangle(cornerRadius: dragOffsetY > 4 ? 26 : 0, style: .continuous))
                    .offset(y: max(0, dragOffsetY))
                    .gesture(
                        DragGesture(minimumDistance: 12, coordinateSpace: .global)
                            .onChanged { value in
                                let dy = value.translation.height
                                let dx = value.translation.width
                                // Activate only on predominantly vertical downward swipe
                                if dy > 0 && dy > abs(dx) * 1.1 {
                                    dragOffsetY = dy
                                }
                            }
                            .onEnded { value in
                                let dy = value.translation.height
                                let predictedY = value.predictedEndTranslation.height
                                if dy > 95 || predictedY > 190 {
                                    collapsePlayer()
                                } else {
                                    withAnimation(.spring(response: 0.28, dampingFraction: 0.82)) {
                                        dragOffsetY = 0
                                    }
                                }
                            }
                    )
                    .sheet(isPresented: $showPlaylistPicker) {
                        AddToPlaylistSheet(track: track)
                    }
                }
            }
        }
    }
}

private struct LiveWaveformContainer: View {
    @ObservedObject var player: AudioPlayerService
    @ObservedObject var tracker: PlaybackTimeTracker
    let fallbackDuration: TimeInterval

    var body: some View {
        let effectiveDur = tracker.duration > 0 ? tracker.duration : fallbackDuration
        WaveformView(
            samples: player.currentWaveform,
            currentTime: tracker.currentTime,
            duration: effectiveDur
        ) { newProgress in
            player.seek(progress: newProgress)
        }
    }
}
