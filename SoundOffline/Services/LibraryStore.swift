import Foundation
import AVFoundation
import UIKit

@MainActor
final class LibraryStore: ObservableObject {
    @Published var tracks: [Track] = []
    @Published var playlists: [Playlist] = []
    @Published var isImporting: Bool = false

    private let fileManager = FileManager.default
    private let artworkCache: NSCache<NSString, UIImage> = {
        let cache = NSCache<NSString, UIImage>()
        cache.countLimit = 350
        return cache
    }()
    private let saveQueue = DispatchQueue(label: "com.soundoffline.library.save", qos: .utility)

    var documentsURL: URL {
        fileManager.urls(for: .documentDirectory, in: .userDomainMask)[0]
    }

    var tracksDirectory: URL {
        documentsURL.appendingPathComponent("Tracks", isDirectory: true)
    }

    var artworksDirectory: URL {
        documentsURL.appendingPathComponent("Artworks", isDirectory: true)
    }

    private var tracksIndexURL: URL {
        documentsURL.appendingPathComponent("tracks.json")
    }

    private var playlistsIndexURL: URL {
        documentsURL.appendingPathComponent("playlists.json")
    }

    private static let supportedExtensions: Set<String> = [
        "mp3", "m4a", "mp4", "aac", "wav", "flac", "aiff", "caf"
    ]

    init() {
        ensureDirectories()
        load()
        sanitizeCorruptedDownloads()
        Task {
            await scanDocumentsRootForNewFiles()
        }
    }

    private func ensureDirectories() {
        try? fileManager.createDirectory(at: tracksDirectory, withIntermediateDirectories: true)
        try? fileManager.createDirectory(at: artworksDirectory, withIntermediateDirectories: true)
    }

    func trackFileURL(for track: Track) -> URL? {
        guard let fileName = track.fileName, !fileName.isEmpty else { return nil }
        return tracksDirectory.appendingPathComponent(fileName)
    }

    func artworkImage(for track: Track) -> UIImage? {
        if let artName = track.artworkFileName, !artName.isEmpty {
            let key = artName as NSString
            if let cached = artworkCache.object(forKey: key) {
                return cached
            }
            let url = artworksDirectory.appendingPathComponent(artName)
            if let data = try? Data(contentsOf: url), let img = UIImage(data: data) {
                artworkCache.setObject(img, forKey: key)
                return img
            }
        }
        if let urlStr = track.artworkURL, let cachedRemote = artworkCache.object(forKey: urlStr as NSString) {
            return cachedRemote
        }
        return nil
    }

    func cacheRemoteArtwork(_ image: UIImage, for urlString: String) {
        artworkCache.setObject(image, forKey: urlString as NSString)
    }

    func tracks(in playlist: Playlist) -> [Track] {
        let map = Dictionary(uniqueKeysWithValues: tracks.map { ($0.id, $0) })
        return playlist.trackIDs.compactMap { map[$0] }
    }

    // MARK: - Sanitize Corrupted v1/v2 Text/Broken Files

    func sanitizeCorruptedDownloads() {
        var modified = false
        for i in tracks.indices {
            guard let fileName = tracks[i].fileName, !fileName.isEmpty else { continue }
            let url = tracksDirectory.appendingPathComponent(fileName)
            guard fileManager.fileExists(atPath: url.path),
                  let attrs = try? fileManager.attributesOfItem(atPath: url.path),
                  let size = (attrs[.size] as? NSNumber)?.intValue else {
                tracks[i].fileName = nil
                modified = true
                continue
            }

            var isBad = size < 24_000
            if !isBad, let handle = try? FileHandle(forReadingFrom: url) {
                let headerData = (try? handle.read(upToCount: 32)) ?? Data()
                try? handle.close()
                if let text = String(data: headerData, encoding: .utf8) {
                    let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
                    if trimmed.hasPrefix("#EXTM3U") || trimmed.hasPrefix("{\"") || trimmed.hasPrefix("<!DOCTYPE") || trimmed.hasPrefix("<html") {
                        isBad = true
                    }
                }
            }

            if isBad {
                try? fileManager.removeItem(at: url)
                tracks[i].fileName = nil
                tracks[i].waveformSamples = nil
                modified = true
            }
        }
        if modified {
            save()
        }
    }

    // MARK: - Persistence

    func load() {
        if let data = try? Data(contentsOf: tracksIndexURL),
           let decoded = try? JSONDecoder().decode([Track].self, from: data) {
            self.tracks = decoded
        }
        if let data = try? Data(contentsOf: playlistsIndexURL),
           let decoded = try? JSONDecoder().decode([Playlist].self, from: data) {
            self.playlists = decoded
        }
    }

    func save() {
        let tracksSnapshot = tracks
        let playlistsSnapshot = playlists
        let tURL = tracksIndexURL
        let pURL = playlistsIndexURL
        saveQueue.async {
            if let data = try? JSONEncoder().encode(tracksSnapshot) {
                try? data.write(to: tURL, options: .atomic)
            }
            if let data = try? JSONEncoder().encode(playlistsSnapshot) {
                try? data.write(to: pURL, options: .atomic)
            }
        }
    }

    func updateWaveform(_ samples: [Float], for trackID: UUID) {
        guard let index = tracks.firstIndex(where: { $0.id == trackID }) else { return }
        tracks[index].waveformSamples = samples
        save()
    }

    // MARK: - SoundCloud Sync Merging

    /// Synchronizes and sorts liked tracks so `tracks` matches SoundCloud's exact newest-first order 1-to-1,
    /// preserving every local offline download, artwork, UUID, and keeping any local-only/playlist-only tracks after likes.
    @discardableResult
    func mergeSyncedLikes(_ incomingLikes: [Track]) -> (added: Int, reordered: Bool) {
        guard !incomingLikes.isEmpty else { return (0, false) }

        var bySCID: [Int: Track] = [:]
        for existing in tracks {
            if let scID = existing.soundcloudID, bySCID[scID] == nil {
                bySCID[scID] = existing
            }
        }

        var orderedLikes: [Track] = []
        var likedSCIDSet = Set<Int>()
        var brandNewCount = 0

        for incoming in incomingLikes {
            guard let scID = incoming.soundcloudID else { continue }
            if likedSCIDSet.contains(scID) { continue }
            likedSCIDSet.insert(scID)

            if var existing = bySCID[scID] {
                existing.title = incoming.title
                existing.artist = incoming.artist
                if incoming.duration > 0 { existing.duration = incoming.duration }
                existing.artworkURL = incoming.artworkURL ?? existing.artworkURL
                existing.transcodingURL = incoming.transcodingURL ?? existing.transcodingURL
                existing.trackAuthorization = incoming.trackAuthorization ?? existing.trackAuthorization
                existing.isDRMLocked = incoming.isDRMLocked
                orderedLikes.append(existing)
            } else {
                orderedLikes.append(incoming)
                brandNewCount += 1
            }
        }

        // Preserve local imported MP3/M4A files (no soundcloudID) at the very top ONLY if user imported local files,
        // and keep playlist-only SoundCloud tracks (not in likedSCIDSet) after the liked tracks so they never displace likes!
        let localImported = tracks.filter { $0.soundcloudID == nil }
        let playlistOnlySC = tracks.filter {
            guard let scID = $0.soundcloudID else { return false }
            return !likedSCIDSet.contains(scID)
        }

        let newList = orderedLikes + localImported + playlistOnlySC
        let orderChanged = newList.map(\.id) != tracks.map(\.id)
        tracks = newList
        save()
        return (brandNewCount, orderChanged)
    }

    func upsertSoundCloudTrack(_ incoming: Track) -> Track {
        if let scID = incoming.soundcloudID,
           let idx = tracks.firstIndex(where: { $0.soundcloudID == scID }) {
            tracks[idx].title = incoming.title
            tracks[idx].artist = incoming.artist
            tracks[idx].duration = incoming.duration > 0 ? incoming.duration : tracks[idx].duration
            tracks[idx].artworkURL = incoming.artworkURL ?? tracks[idx].artworkURL
            tracks[idx].transcodingURL = incoming.transcodingURL ?? tracks[idx].transcodingURL
            tracks[idx].trackAuthorization = incoming.trackAuthorization ?? tracks[idx].trackAuthorization
            tracks[idx].isDRMLocked = incoming.isDRMLocked
            return tracks[idx]
        }
        tracks.append(incoming)
        return incoming
    }

    func markTrackDownloadedFromFile(
        _ trackID: UUID,
        tempFileURL: URL,
        fileExtension: String,
        verifiedDuration: TimeInterval?,
        artworkData: Data?
    ) throws {
        guard let idx = tracks.firstIndex(where: { $0.id == trackID }) else { return }

        // Remove any previous file
        if let oldName = tracks[idx].fileName {
            try? fileManager.removeItem(at: tracksDirectory.appendingPathComponent(oldName))
        }

        let fileName = "\(trackID.uuidString).\(fileExtension)"
        let destURL = tracksDirectory.appendingPathComponent(fileName)
        try? fileManager.removeItem(at: destURL)
        try fileManager.moveItem(at: tempFileURL, to: destURL)

        tracks[idx].fileName = fileName
        tracks[idx].waveformSamples = nil
        if let dur = verifiedDuration, dur > 0 {
            tracks[idx].duration = dur
        }

        if let artworkData, let image = UIImage(data: artworkData), let jpeg = image.jpegData(compressionQuality: 0.84) {
            let artName = "\(trackID.uuidString).jpg"
            let artURL = artworksDirectory.appendingPathComponent(artName)
            try? jpeg.write(to: artURL, options: .atomic)
            artworkCache.setObject(image, forKey: artName as NSString)
            tracks[idx].artworkFileName = artName
        }
        save()
    }

    @discardableResult
    func upsertSoundCloudPlaylist(
        name: String,
        soundcloudPlaylistID: Int? = nil,
        secretToken: String? = nil,
        tracks playlistTracks: [Track]
    ) -> Int {
        var brandNewFromPlaylist: [Track] = []
        var syncedIDs: [UUID] = []

        for incoming in playlistTracks {
            if let scID = incoming.soundcloudID,
               let idx = tracks.firstIndex(where: { $0.soundcloudID == scID }) {
                tracks[idx].title = incoming.title
                tracks[idx].artist = incoming.artist
                tracks[idx].duration = incoming.duration > 0 ? incoming.duration : tracks[idx].duration
                tracks[idx].artworkURL = incoming.artworkURL ?? tracks[idx].artworkURL
                tracks[idx].transcodingURL = incoming.transcodingURL ?? tracks[idx].transcodingURL
                tracks[idx].trackAuthorization = incoming.trackAuthorization ?? tracks[idx].trackAuthorization
                tracks[idx].isDRMLocked = incoming.isDRMLocked
                syncedIDs.append(tracks[idx].id)
            } else if let scID = incoming.soundcloudID,
                      let pending = brandNewFromPlaylist.first(where: { $0.soundcloudID == scID }) {
                syncedIDs.append(pending.id)
            } else {
                brandNewFromPlaylist.append(incoming)
                syncedIDs.append(incoming.id)
            }
        }

        // Append playlist-only tracks at the end so they NEVER push newer liked tracks down from #1!
        if !brandNewFromPlaylist.isEmpty {
            tracks.append(contentsOf: brandNewFromPlaylist)
        }

        let matchIdx = playlists.firstIndex { pl in
            if let scPID = soundcloudPlaylistID, let existingPID = pl.soundcloudPlaylistID {
                return scPID == existingPID
            }
            return pl.name.caseInsensitiveCompare(name) == .orderedSame
        }

        if let idx = matchIdx {
            playlists[idx].name = name
            playlists[idx].trackIDs = syncedIDs
            playlists[idx].soundcloudPlaylistID = soundcloudPlaylistID ?? playlists[idx].soundcloudPlaylistID
            playlists[idx].secretToken = secretToken ?? playlists[idx].secretToken
        } else {
            playlists.append(Playlist(
                name: name,
                trackIDs: syncedIDs,
                soundcloudPlaylistID: soundcloudPlaylistID,
                secretToken: secretToken
            ))
        }
        save()
        return brandNewFromPlaylist.count
    }

    // MARK: - Import from Files / Folders / Finder

    func importURLs(_ urls: [URL], intoPlaylistNamed playlistName: String? = nil) async -> Int {
        isImporting = true
        defer { isImporting = false }

        var importedTrackIDs: [UUID] = []

        for url in urls {
            let scoped = url.startAccessingSecurityScopedResource()
            defer {
                if scoped { url.stopAccessingSecurityScopedResource() }
            }

            var isDir: ObjCBool = false
            if fileManager.fileExists(atPath: url.path, isDirectory: &isDir), isDir.boolValue {
                let folderTracks = await importDirectory(url)
                importedTrackIDs.append(contentsOf: folderTracks)
            } else if let trackID = await importSingleFile(url) {
                importedTrackIDs.append(trackID)
            }
        }

        if let name = playlistName, !importedTrackIDs.isEmpty {
            let playlist = Playlist(name: name, trackIDs: importedTrackIDs)
            playlists.insert(playlist, at: 0)
        }

        save()
        return importedTrackIDs.count
    }

    private func importDirectory(_ folderURL: URL) async -> [UUID] {
        guard let enumerator = fileManager.enumerator(
            at: folderURL,
            includingPropertiesForKeys: [.isRegularFileKey],
            options: [.skipsHiddenFiles]
        ) else { return [] }

        var fileURLs: [URL] = []
        while let item = enumerator.nextObject() as? URL {
            let ext = item.pathExtension.lowercased()
            if Self.supportedExtensions.contains(ext) {
                fileURLs.append(item)
            }
        }

        var ids: [UUID] = []
        for fileURL in fileURLs.sorted(by: { $0.lastPathComponent < $1.lastPathComponent }) {
            if let id = await importSingleFile(fileURL) {
                ids.append(id)
            }
        }
        return ids
    }

    func scanDocumentsRootForNewFiles() async {
        guard let contents = try? fileManager.contentsOfDirectory(
            at: documentsURL,
            includingPropertiesForKeys: [.isRegularFileKey],
            options: [.skipsHiddenFiles]
        ) else { return }

        let audioFiles = contents.filter { Self.supportedExtensions.contains($0.pathExtension.lowercased()) }
        guard !audioFiles.isEmpty else { return }

        for fileURL in audioFiles {
            _ = await importSingleFile(fileURL, moveInsteadOfCopy: true)
        }
        save()
    }

    @discardableResult
    func importSingleFile(
        _ sourceURL: URL,
        moveInsteadOfCopy: Bool = false,
        overrideTitle: String? = nil,
        overrideArtist: String? = nil,
        overrideArtworkData: Data? = nil
    ) async -> UUID? {
        let ext = sourceURL.pathExtension.lowercased()
        guard Self.supportedExtensions.contains(ext) else { return nil }

        let trackID = UUID()
        let destFileName = "\(trackID.uuidString).\(ext)"
        let destURL = tracksDirectory.appendingPathComponent(destFileName)

        do {
            if moveInsteadOfCopy {
                try fileManager.moveItem(at: sourceURL, to: destURL)
            } else {
                try fileManager.copyItem(at: sourceURL, to: destURL)
            }
        } catch {
            return nil
        }

        let extracted = await extractMetadata(from: destURL, fallbackName: sourceURL.deletingPathExtension().lastPathComponent)

        var artworkFileName: String?
        if let artData = overrideArtworkData ?? extracted.artworkData {
            let artName = "\(trackID.uuidString).jpg"
            let artURL = artworksDirectory.appendingPathComponent(artName)
            if let image = UIImage(data: artData), let jpeg = image.jpegData(compressionQuality: 0.84) {
                try? jpeg.write(to: artURL, options: .atomic)
                artworkFileName = artName
            }
        }

        let track = Track(
            id: trackID,
            title: (overrideTitle?.isEmpty == false ? overrideTitle! : extracted.title),
            artist: (overrideArtist?.isEmpty == false ? overrideArtist! : extracted.artist),
            fileName: destFileName,
            artworkFileName: artworkFileName,
            duration: extracted.duration
        )

        tracks.insert(track, at: 0)
        return trackID
    }

    private func extractMetadata(from url: URL, fallbackName: String) async -> (title: String, artist: String, duration: TimeInterval, artworkData: Data?) {
        let asset = AVURLAsset(url: url)
        var title = fallbackName
        var artist = "SoundCloud / Local"
        var duration: TimeInterval = 0
        var artworkData: Data?

        if let cmDuration = try? await asset.load(.duration) {
            let sec = CMTimeGetSeconds(cmDuration)
            if sec.isFinite && sec > 0 {
                duration = sec
            }
        }

        if let metadata = try? await asset.load(.commonMetadata) {
            for item in metadata {
                guard let key = item.commonKey else { continue }
                switch key {
                case .commonKeyTitle:
                    if let val = try? await item.load(.stringValue), !val.isEmpty {
                        title = val
                    }
                case .commonKeyArtist:
                    if let val = try? await item.load(.stringValue), !val.isEmpty {
                        artist = val
                    }
                case .commonKeyArtwork:
                    if let data = try? await item.load(.dataValue) {
                        artworkData = data
                    }
                default:
                    break
                }
            }
        }

        if artist == "SoundCloud / Local", title.contains(" - ") {
            let parts = title.components(separatedBy: " - ")
            if parts.count >= 2 {
                artist = parts[0].trimmingCharacters(in: .whitespaces)
                title = parts.dropFirst().joined(separator: " - ").trimmingCharacters(in: .whitespaces)
            }
        }

        return (title, artist, duration, artworkData)
    }

    // MARK: - Track & Playlist Management

    func deleteTrack(_ track: Track) {
        if let fileURL = trackFileURL(for: track) {
            try? fileManager.removeItem(at: fileURL)
        }
        if let art = track.artworkFileName {
            artworkCache.removeObject(forKey: art as NSString)
            try? fileManager.removeItem(at: artworksDirectory.appendingPathComponent(art))
        }
        tracks.removeAll { $0.id == track.id }
        for i in playlists.indices {
            playlists[i].trackIDs.removeAll { $0 == track.id }
        }
        save()
    }

    func removeOfflineCopy(for track: Track) {
        if let fileURL = trackFileURL(for: track) {
            try? fileManager.removeItem(at: fileURL)
        }
        if let idx = tracks.firstIndex(where: { $0.id == track.id }) {
            tracks[idx].fileName = nil
            tracks[idx].waveformSamples = nil
            save()
        }
    }

    func createPlaylist(name: String, initialTrack: Track? = nil) {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        let ids = initialTrack.map { [$0.id] } ?? []
        let playlist = Playlist(name: trimmed, trackIDs: ids)
        playlists.insert(playlist, at: 0)
        save()
    }

    func deletePlaylist(_ playlist: Playlist) {
        playlists.removeAll { $0.id == playlist.id }
        save()
    }

    func addTrack(_ track: Track, to playlist: Playlist) {
        guard let idx = playlists.firstIndex(where: { $0.id == playlist.id }) else { return }
        if !playlists[idx].trackIDs.contains(track.id) {
            playlists[idx].trackIDs.append(track.id)
            save()
        }
    }

    func removeTrack(at offsets: IndexSet, from playlist: Playlist) {
        guard let idx = playlists.firstIndex(where: { $0.id == playlist.id }) else { return }
        playlists[idx].trackIDs.remove(atOffsets: offsets)
        save()
    }
}
