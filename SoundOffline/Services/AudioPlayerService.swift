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
final class AudioPlayerService: ObservableObject {
    @Published var currentTrack: Track?
    @Published var isPlaying: Bool = false
    @Published var currentTime: TimeInterval = 0
    @Published var duration: TimeInterval = 0
    @Published var isShuffleEnabled: Bool = false
    @Published var repeatMode: RepeatMode = .off
    @Published var queue: [Track] = []
    @Published var currentWaveform: [Float] = Array(repeating: 0.35, count: 68)
    @Published var showFullPlayer: Bool = false

    weak var libraryStore: LibraryStore?

    private var player: AVPlayer?
    private var timeObserver: Any?
    private var endObserver: NSObjectProtocol?
    private var originalQueue: [Track] = []

    init() {
        setupAudioSession()
        setupRemoteCommands()
    }

    deinit {
        if let obs = timeObserver {
            player?.removeTimeObserver(obs)
        }
        if let endObs = endObserver {
            NotificationCenter.default.removeObserver(endObs)
        }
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
            MPMediaItemPropertyPlaybackDuration: duration > 0 ? duration : track.duration,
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
        originalQueue = contextQueue
        if isShuffleEnabled {
            var remaining = contextQueue.filter { $0.id != track.id }
            remaining.shuffle()
            queue = [track] + remaining
        } else {
            queue = contextQueue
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
        guard let library = libraryStore,
              let fileURL = library.trackFileURL(for: track),
              FileManager.default.fileExists(atPath: fileURL.path) else { return }

        cleanupPlayerObservers()

        currentTrack = track
        currentTime = 0
        duration = track.duration

        if let cached = track.waveformSamples, !cached.isEmpty {
            currentWaveform = cached
        } else {
            currentWaveform = Self.placeholderWaveform(seed: track.id.uuidString)
            Task {
                let bars = await Self.generateWaveform(from: fileURL, barCount: 68)
                self.currentWaveform = bars
                library.updateWaveform(bars, for: track.id)
            }
        }

        let item = AVPlayerItem(url: fileURL)
        let newPlayer = AVPlayer(playerItem: item)
        self.player = newPlayer

        let interval = CMTime(seconds: 0.1, preferredTimescale: CMTimeScale(NSEC_PER_SEC))
        timeObserver = newPlayer.addPeriodicTimeObserver(forInterval: interval, queue: .main) { [weak self] cmTime in
            Task { @MainActor in
                guard let self else { return }
                let sec = CMTimeGetSeconds(cmTime)
                if sec.isFinite {
                    self.currentTime = sec
                }
                if let itemDur = self.player?.currentItem?.duration {
                    let durSec = CMTimeGetSeconds(itemDur)
                    if durSec.isFinite && durSec > 0 {
                        self.duration = durSec
                    }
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

        newPlayer.play()
        isPlaying = true
        updateNowPlayingInfo()
    }

    private func cleanupPlayerObservers() {
        if let obs = timeObserver {
            player?.removeTimeObserver(obs)
            timeObserver = nil
        }
        if let endObs = endObserver {
            NotificationCenter.default.removeObserver(endObs)
            endObserver = nil
        }
        player?.pause()
    }

    func togglePlayPause() {
        if isPlaying {
            pause()
        } else {
            resume()
        }
    }

    func pause() {
        player?.pause()
        isPlaying = false
        updateNowPlayingInfo()
    }

    func resume() {
        guard player != nil else {
            if let track = currentTrack {
                startTrack(track)
            }
            return
        }
        player?.play()
        isPlaying = true
        updateNowPlayingInfo()
    }

    func seek(to seconds: TimeInterval) {
        let clamped = max(0, min(seconds, duration))
        let cmTime = CMTime(seconds: clamped, preferredTimescale: CMTimeScale(NSEC_PER_SEC))
        player?.seek(to: cmTime, toleranceBefore: .zero, toleranceAfter: .zero)
        currentTime = clamped
        updateNowPlayingInfo()
    }

    func seek(progress: Double) {
        let target = max(0, min(1, progress)) * duration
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

    nonisolated static func placeholderWaveform(seed: String, barCount: Int = 68) -> [Float] {
        var hash = seed.hashValue
        return (0..<barCount).map { i in
            hash = hash &* 6364136223846793005 &+ i
            let normalized = Float(abs(hash % 75) + 20) / 100.0
            return min(1.0, max(0.15, normalized))
        }
    }

    nonisolated static func generateWaveform(from url: URL, barCount: Int = 68) async -> [Float] {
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
                    let strideSize = max(1, sampleCount / 16)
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
                bars = bars.map { max(0.12, min(1.0, $0 / maxBar)) }
            }
            return bars
        }.value
    }
}
