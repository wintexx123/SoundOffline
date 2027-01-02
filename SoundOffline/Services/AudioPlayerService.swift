import Foundation
import AVFoundation
import MediaPlayer
import UIKit

enum RepeatMode: CaseIterable {
    case off
    case all
    case one

    var iconName: String {
        switch self {
        case .off: return "repeat"
        case .all: return "repeat"
        case .one: return "repeat.1"
        }
    }
}

@MainActor
final class PlaybackTimeTracker: ObservableObject {
    @Published var currentTime: TimeInterval = 0
    @Published var duration: TimeInterval = 0
}

@MainActor
final class AudioPlayerService: NSObject, ObservableObject, AVAudioPlayerDelegate {
    static let waveformBarCount = 140

    /// Dedicated high-frequency progress publisher so 600+ track list rows NEVER re-render on time ticks!
    let timeTracker = PlaybackTimeTracker()

    @Published var currentTrack: Track?
    @Published var isPlaying: Bool = false
    @Published var isBuffering: Bool = false
    @Published var isShuffleEnabled: Bool = false
    @Published var repeatMode: RepeatMode = .off
    @Published var queue: [Track] = []
    @Published var currentWaveform: [Float] = Array(repeating: 0.35, count: 140)
    @Published var showFullPlayer: Bool = false
    @Published var playbackError: String?

    var currentTime: TimeInterval {
        get { timeTracker.currentTime }
        set { timeTracker.currentTime = newValue }
    }

    var duration: TimeInterval {
        get { timeTracker.duration }
        set { timeTracker.duration = newValue }
    }

    weak var libraryStore: LibraryStore?
    weak var soundCloud: SoundCloudDownloader?

    // Primary offline engine (0ms synchronous seek, rock-solid local file playback)
    private var localAudioPlayer: AVAudioPlayer?
    private var localTimer: Timer?

    // Streaming / fallback engine (for live HLS online playback or exotic codecs)
    private var streamPlayer: AVPlayer?
    private var timeObserver: Any?
    private var endObserver: NSObjectProtocol?
    private var failObserver: NSObjectProtocol?

    private var originalQueue: [Track] = []
    private var isSeekingInFlight: Bool = false
    private var activeSeekID: Int = 0
    private var streamTask: Task<Void, Never>?

    var effectiveDuration: TimeInterval {
        if duration > 0 { return duration }
        return currentTrack?.duration ?? 0
    }

    override init() {
        super.init()
        setupAudioSession()
        setupRemoteCommands()
    }

    // MARK: - Audio Session & Lock Screen

    private func setupAudioSession() {
        do {
            let session = AVAudioSession.sharedInstance()
            try session.setCategory(.playback, mode: .default, options: [])
            try session.setActive(true)
        } catch {
            print("AudioSession error: \(error)")
        }
    }

    private func setupRemoteCommands() {
        let center = MPRemoteCommandCenter.shared()

        center.playCommand.addTarget { [weak self] _ in
            Task { @MainActor in self?.resume() }
            return .success
        }

        center.pauseCommand.addTarget { [weak self] _ in
            Task { @MainActor in self?.pause() }
            return .success
        }

        center.togglePlayPauseCommand.addTarget { [weak self] _ in
            Task { @MainActor in self?.togglePlayPause() }
            return .success
        }

        center.nextTrackCommand.addTarget { [weak self] _ in
            Task { @MainActor in self?.next() }
            return .success
        }

        center.previousTrackCommand.addTarget { [weak self] _ in
            Task { @MainActor in self?.previous() }
            return .success
        }

        center.changePlaybackPositionCommand.addTarget { [weak self] event in
            guard let posEvent = event as? MPChangePlaybackPositionCommandEvent else { return .commandFailed }
            Task { @MainActor in self?.seek(to: posEvent.positionTime) }
            return .success
        }
    }

    private func updateNowPlayingInfo() {
        guard let track = currentTrack else {
            MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
            return
        }

        var info: [String: Any] = [
            MPMediaItemPropertyTitle: track.title,
            MPMediaItemPropertyArtist: track.artist,
            MPMediaItemPropertyPlaybackDuration: effectiveDuration,
            MPNowPlayingInfoPropertyElapsedPlaybackTime: currentTime,
            MPNowPlayingInfoPropertyPlaybackRate: isPlaying ? 1.0 : 0.0
        ]

        if let art = libraryStore?.artworkImage(for: track) {
            let artwork = MPMediaItemArtwork(boundsSize: art.size) { _ in art }
            info[MPMediaItemPropertyArtwork] = artwork
        }

        MPNowPlayingInfoCenter.default().nowPlayingInfo = info
    }

    // MARK: - Playback Controls

    func play(track: Track, in contextQueue: [Track]) {
        let validQueue = contextQueue.isEmpty ? [track] : contextQueue
        originalQueue = validQueue
        if isShuffleEnabled {
            var remaining = validQueue.filter { $0.id != track.id }
            remaining.shuffle()
            queue = [track] + remaining
        } else {
            queue = validQueue
        }
        startTrack(track)
    }

    func playShuffled(tracks: [Track]) {
        guard !tracks.isEmpty else { return }
        originalQueue = tracks
        isShuffleEnabled = true
        queue = tracks.shuffled()
        if let first = queue.first {
            startTrack(first)
        }
    }

    private func startTrack(_ track: Track) {
        streamTask?.cancel()
        cleanupPlayers()
        setupAudioSession()
        playbackError = nil

        let latestTrack = libraryStore?.tracks.first(where: { $0.id == track.id }) ?? track

        currentTrack = latestTrack
        currentTime = 0
        duration = latestTrack.duration
        isSeekingInFlight = false

        if let cached = latestTrack.waveformSamples, cached.count == Self.waveformBarCount {
            currentWaveform = cached
        } else {
            currentWaveform = Self.placeholderWaveform(seed: latestTrack.id.uuidString, barCount: Self.waveformBarCount)
        }

        // 1. Offline local playback (verified >= 24KB valid audio file)
        if latestTrack.isDownloadedOffline,
           let library = libraryStore,
           let localURL = library.trackFileURL(for: latestTrack) {
            isBuffering = false
            startLocalFilePlayback(url: localURL, for: latestTrack)
            return
        }

        // 2. Online streaming via fresh SoundCloud track resolution
        guard let sc = soundCloud, (latestTrack.soundcloudID != nil || latestTrack.transcodingURL != nil) else {
            isPlaying = false
            isBuffering = false
            playbackError = "Трек не скачан для оффлайн-прослушивания."
            return
        }

        isBuffering = true
        isPlaying = true
        streamTask = Task {
            do {
                let remoteURL = try await sc.resolveStreamURL(for: latestTrack)
                guard !Task.isCancelled else { return }
                self.isBuffering = false
                self.launchAVPlayer(with: remoteURL, for: latestTrack, isLocalFile: false)
            } catch {
                guard !Task.isCancelled else { return }
                self.isBuffering = false
                self.isPlaying = false
                self.playbackError = error.localizedDescription
            }
        }
    }

    private func startLocalFilePlayback(url: URL, for track: Track) {
        if let library = libraryStore, (track.waveformSamples?.count != Self.waveformBarCount) {
            Task {
                let bars = await Self.generateWaveform(from: url, barCount: Self.waveformBarCount)
                if self.currentTrack?.id == track.id {
                    self.currentWaveform = bars
                }
                library.updateWaveform(bars, for: track.id)
            }
        }

        // Try native synchronous AVAudioPlayer first (best for local .m4a / .mp3 / .wav / .aac)
        do {
            let ap = try AVAudioPlayer(contentsOf: url)
            ap.delegate = self
            ap.prepareToPlay()
            if ap.duration > 0, ap.play() {
                self.localAudioPlayer = ap
                self.duration = ap.duration
                self.isPlaying = true
                startLocalTimer()
                updateNowPlayingInfo()
                return
            }
        } catch {
            // Fall through to AVPlayer (e.g. FLAC)
        }

        launchAVPlayer(with: url, for: track, isLocalFile: true)
    }

    private func startLocalTimer() {
        localTimer?.invalidate()
        localTimer = Timer.scheduledTimer(withTimeInterval: 0.08, repeats: true) { [weak self] _ in
            Task { @MainActor in
                guard let self, let ap = self.localAudioPlayer else { return }
                self.timeTracker.currentTime = ap.currentTime
                if ap.duration > 0 && abs(self.timeTracker.duration - ap.duration) > 0.05 {
                    self.timeTracker.duration = ap.duration
                }
            }
        }
    }

    nonisolated func audioPlayerDidFinishPlaying(_ player: AVAudioPlayer, successfully flag: Bool) {
        Task { @MainActor in
            self.handleTrackEnded()
        }
    }

    private func launchAVPlayer(with url: URL, for track: Track, isLocalFile: Bool) {
        let item = AVPlayerItem(url: url)
        let newPlayer = AVPlayer(playerItem: item)
        newPlayer.automaticallyWaitsToMinimizeStalling = !isLocalFile
        self.streamPlayer = newPlayer

        let interval = CMTime(seconds: 0.08, preferredTimescale: 600)
        timeObserver = newPlayer.addPeriodicTimeObserver(forInterval: interval, queue: .main) { [weak self] cmTime in
            Task { @MainActor in
                guard let self, !self.isSeekingInFlight else { return }
                let sec = CMTimeGetSeconds(cmTime)
                if sec.isFinite && sec >= 0 {
                    self.timeTracker.currentTime = sec
                }
                if let itemDur = self.streamPlayer?.currentItem?.duration {
                    let durSec = CMTimeGetSeconds(itemDur)
                    if durSec.isFinite && durSec > 0 && abs(self.timeTracker.duration - durSec) > 0.05 {
                        self.timeTracker.duration = durSec
                    }
                }
                if self.streamPlayer?.currentItem?.status == .failed {
                    self.playbackError = self.streamPlayer?.currentItem?.error?.localizedDescription ?? "Не удалось воспроизвести поток."
                    self.isPlaying = false
                }
            }
        }

        endObserver = NotificationCenter.default.addObserver(
            forName: .AVPlayerItemDidPlayToEndTime,
            object: item,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                self?.handleTrackEnded()
            }
        }

        failObserver = NotificationCenter.default.addObserver(
            forName: .AVPlayerItemFailedToPlayToEndTime,
            object: item,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                self?.isPlaying = false
                self?.playbackError = "Поток прервался (нет сети)."
            }
        }

        newPlayer.play()
        isPlaying = true
        updateNowPlayingInfo()
    }

    private func cleanupPlayers() {
        localTimer?.invalidate()
        localTimer = nil
        localAudioPlayer?.stop()
        localAudioPlayer = nil

        if let obs = timeObserver {
            streamPlayer?.removeTimeObserver(obs)
            timeObserver = nil
        }
        if let endObs = endObserver {
            NotificationCenter.default.removeObserver(endObs)
            endObserver = nil
        }
        if let failObs = failObserver {
            NotificationCenter.default.removeObserver(failObs)
            failObserver = nil
        }
        streamPlayer?.pause()
        streamPlayer = nil
    }

    func togglePlayPause() {
        if isPlaying {
            pause()
        } else {
            resume()
        }
    }

    func pause() {
        streamTask?.cancel()
        isBuffering = false
        localAudioPlayer?.pause()
        streamPlayer?.pause()
        isPlaying = false
        updateNowPlayingInfo()
    }

    func resume() {
        setupAudioSession()
        if let ap = localAudioPlayer {
            ap.play()
            isPlaying = true
            startLocalTimer()
            updateNowPlayingInfo()
            return
        }
        if let sp = streamPlayer {
            sp.play()
            isPlaying = true
            updateNowPlayingInfo()
            return
        }
        if let track = currentTrack {
            startTrack(track)
        }
    }

    func seek(to seconds: TimeInterval) {
        let totalDur = effectiveDuration
        guard totalDur > 0 else { return }
        let clamped = max(0, min(seconds, totalDur))
        currentTime = clamped

        if let ap = localAudioPlayer {
            ap.currentTime = clamped
            updateNowPlayingInfo()
            return
        }

        guard let sp = streamPlayer else { return }
        activeSeekID += 1
        let thisSeekID = activeSeekID
        isSeekingInFlight = true

        let cmTime = CMTime(seconds: clamped, preferredTimescale: 600)
        sp.seek(to: cmTime, toleranceBefore: .zero, toleranceAfter: .zero) { [weak self] _ in
            Task { @MainActor in
                guard let self else { return }
                if self.activeSeekID == thisSeekID {
                    self.isSeekingInFlight = false
                    self.updateNowPlayingInfo()
                }
            }
        }
    }

    func seek(progress: Double) {
        let target = max(0, min(1, progress)) * effectiveDuration
        seek(to: target)
    }

    func next() {
        guard let current = currentTrack, !queue.isEmpty else { return }
        if let idx = queue.firstIndex(where: { $0.id == current.id }) {
            let nextIdx = idx + 1
            if nextIdx < queue.count {
                startTrack(queue[nextIdx])
            } else if repeatMode == .all {
                startTrack(queue[0])
            } else {
                pause()
                seek(to: 0)
            }
        }
    }

    func previous() {
        if currentTime > 3 {
            seek(to: 0)
            return
        }
        guard let current = currentTrack, !queue.isEmpty else { return }
        if let idx = queue.firstIndex(where: { $0.id == current.id }) {
            let prevIdx = idx - 1
            if prevIdx >= 0 {
                startTrack(queue[prevIdx])
            } else if repeatMode == .all, let last = queue.last {
                startTrack(last)
            } else {
                seek(to: 0)
            }
        }
    }

    func toggleShuffle() {
        isShuffleEnabled.toggle()
        guard let current = currentTrack else { return }
        if isShuffleEnabled {
            var rest = originalQueue.filter { $0.id != current.id }
            rest.shuffle()
            queue = [current] + rest
        } else {
            queue = originalQueue
        }
    }

    func cycleRepeatMode() {
        switch repeatMode {
        case .off: repeatMode = .all
        case .all: repeatMode = .one
        case .one: repeatMode = .off
        }
    }

    private func handleTrackEnded() {
        if repeatMode == .one, let current = currentTrack {
            startTrack(current)
        } else {
            next()
        }
    }

    // MARK: - Waveform Generation

    nonisolated static func placeholderWaveform(seed: String, barCount: Int = 140) -> [Float] {
        var state: UInt64 = 1469598103934665603
        for byte in seed.utf8 {
            state ^= UInt64(byte)
            state &*= 1099511628211
        }
        return (0..<barCount).map { i in
            state = state &* 6364136223846793005 &+ 1442695040888963407
            let rand = Float((state >> 33) % 100) / 100.0
            let pos = Float(i) / Float(max(1, barCount - 1))
            let envelope = sin(pos * .pi * 0.92 + 0.12) * 0.35 + 0.65
            let val = (0.28 + rand * 0.72) * envelope
            return min(1.0, max(0.14, val))
        }
    }

    nonisolated static func generateWaveform(from url: URL, barCount: Int = 140) async -> [Float] {
        await Task.detached(priority: .utility) {
            let asset = AVURLAsset(url: url)
            guard let audioTrack = try? await asset.loadTracks(withMediaType: .audio).first,
                  let reader = try? AVAssetReader(asset: asset) else {
                return placeholderWaveform(seed: url.lastPathComponent, barCount: barCount)
            }

            let outputSettings: [String: Any] = [
                AVFormatIDKey: kAudioFormatLinearPCM,
                AVLinearPCMIsBigEndianKey: false,
                AVLinearPCMIsFloatKey: false,
                AVLinearPCMBitDepthKey: 16,
                AVNumberOfChannelsKey: 1
            ]

            let output = AVAssetReaderTrackOutput(track: audioTrack, outputSettings: outputSettings)
            output.alwaysCopiesSampleData = false
            reader.add(output)
            guard reader.startReading() else {
                return placeholderWaveform(seed: url.lastPathComponent, barCount: barCount)
            }

            var downsampled: [Float] = []
            while let sampleBuffer = output.copyNextSampleBuffer(),
                  let blockBuffer = CMSampleBufferGetDataBuffer(sampleBuffer) {
                let length = CMBlockBufferGetDataLength(blockBuffer)
                var data = Data(count: length)
                data.withUnsafeMutableBytes { ptr in
                    if let baseAddress = ptr.baseAddress {
                        CMBlockBufferCopyDataBytes(blockBuffer, atOffset: 0, dataLength: length, destination: baseAddress)
                    }
                }
                let sampleCount = length / MemoryLayout<Int16>.size
                data.withUnsafeBytes { rawBuffer in
                    let samples = rawBuffer.bindMemory(to: Int16.self)
                    let strideSize = max(1, sampleCount / 24)
                    var peak: Float = 0
                    for i in stride(from: 0, to: sampleCount, by: strideSize) {
                        let amp = abs(Float(samples[i])) / Float(Int16.max)
                        if amp > peak { peak = amp }
                    }
                    downsampled.append(peak)
                }
            }

            guard !downsampled.isEmpty else {
                return placeholderWaveform(seed: url.lastPathComponent, barCount: barCount)
            }

            var bars = [Float](repeating: 0.15, count: barCount)
            let chunkSize = max(1, downsampled.count / barCount)
            for i in 0..<barCount {
                let start = i * chunkSize
                let end = min(downsampled.count, start + chunkSize)
                if start < end {
                    let slice = downsampled[start..<end]
                    let avg = slice.reduce(0, +) / Float(slice.count)
                    bars[i] = avg
                }
            }

            let maxBar = bars.max() ?? 1.0
            if maxBar > 0 {
                bars = bars.map { max(0.14, min(1.0, pow($0 / maxBar, 0.78))) }
            }
            return bars
        }.value
    }
}
