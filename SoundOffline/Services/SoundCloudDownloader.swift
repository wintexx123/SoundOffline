import Foundation

enum SoundCloudDownloadError: LocalizedError {
    case invalidURL
    case invalidToken
    case clientIDNotFound
    case trackNotStreamable
    case downloadFailed

    var errorDescription: String? {
        switch self {
        case .invalidURL:
            return "Неверная ссылка. Вставь ссылку на трек SoundCloud (soundcloud.com/...)."
        case .invalidToken:
            return "Неверный или устаревший oauth_token. Скопируй его заново из браузера."
        case .clientIDNotFound:
            return "Не удалось получить SoundCloud client_id."
        case .trackNotStreamable:
            return "Трек недоступен для скачивания (DRM / Go+)."
        case .downloadFailed:
            return "Ошибка скачивания аудиофайла."
        }
    }
}

@MainActor
final class SoundCloudDownloader: ObservableObject {
    @Published var isDownloading = false
    @Published var downloadingTrackIDs: Set<UUID> = []
    @Published var statusMessage = ""
    @Published var batchProgress: Double = 0
    @Published var username: String {
        didSet { UserDefaults.standard.set(username, forKey: "sc_username") }
    }
    @Published var oauthToken: String {
        didSet { UserDefaults.standard.set(oauthToken, forKey: "sc_oauth_token") }
    }
    @Published var clientID: String {
        didSet { UserDefaults.standard.set(clientID, forKey: "sc_client_id") }
    }

    var isLoggedIn: Bool {
        !oauthToken.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    init() {
        self.username = UserDefaults.standard.string(forKey: "sc_username") ?? ""
        self.oauthToken = UserDefaults.standard.string(forKey: "sc_oauth_token") ?? ""
        self.clientID = UserDefaults.standard.string(forKey: "sc_client_id") ?? ""
    }

    // MARK: - Login with oauth_token & Sync Library

    func loginAndSync(token: String, library: LibraryStore) async throws {
        let cleaned = token.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleaned.isEmpty else { throw SoundCloudDownloadError.invalidToken }

        isDownloading = true
        batchProgress = 0
        defer { isDownloading = false }

        statusMessage = "Проверяем токен SoundCloud..."
        let cid = try await ensureClientID()

        guard let meURL = URL(string: "https://api-v2.soundcloud.com/me?client_id=\(cid)") else {
            throw SoundCloudDownloadError.invalidToken
        }

        let meData = try await authorizedGet(url: meURL, token: cleaned)
        guard let meJSON = try JSONSerialization.jsonObject(with: meData) as? [String: Any],
              let userID = meJSON["id"] as? Int else {
            throw SoundCloudDownloadError.invalidToken
        }

        self.oauthToken = cleaned
        self.username = (meJSON["username"] as? String) ?? "SoundCloud User"

        // 1. Sync Likes (Мои треки) — preserve exact SoundCloud order
        statusMessage = "Загружаем «Мои треки»..."
        var nextLikesURL: String? = "https://api-v2.soundcloud.com/users/\(userID)/track_likes?limit=50&client_id=\(cid)"
        var page = 0
        var syncedLikeTracks: [Track] = []

        while let urlStr = nextLikesURL, let url = URL(string: appendClientID(urlStr, cid: cid)), page < 12 {
            page += 1
            guard let data = try? await authorizedGet(url: url, token: cleaned),
                  let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { break }
            let collection = (json["collection"] as? [[String: Any]]) ?? []
            for item in collection {
                let trackDict = (item["track"] as? [String: Any]) ?? item
                if let track = parseTrack(from: trackDict) {
                    syncedLikeTracks.append(track)
                }
            }
            nextLikesURL = json["next_href"] as? String
        }

        // Fallback to /likes if /track_likes returned empty
        if syncedLikeTracks.isEmpty {
            var fallbackURL: String? = "https://api-v2.soundcloud.com/users/\(userID)/likes?limit=50&client_id=\(cid)"
            var fbPage = 0
            while let urlStr = fallbackURL, let url = URL(string: appendClientID(urlStr, cid: cid)), fbPage < 10 {
                fbPage += 1
                guard let data = try? await authorizedGet(url: url, token: cleaned),
                      let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { break }
                let collection = (json["collection"] as? [[String: Any]]) ?? []
                for item in collection {
                    if let trackDict = item["track"] as? [String: Any],
                       let track = parseTrack(from: trackDict) {
                        syncedLikeTracks.append(track)
                    }
                }
                fallbackURL = json["next_href"] as? String
            }
        }

        for track in syncedLikeTracks {
            _ = library.upsertSoundCloudTrack(track)
        }

        // 2. Sync Created & Saved Playlists (Плейлисты)
        statusMessage = "Загружаем «Плейлисты»..."
        var rawPlaylists: [[String: Any]] = []

        if let playlistsURL = URL(string: "https://api-v2.soundcloud.com/users/\(userID)/playlists?limit=50&client_id=\(cid)"),
           let pData = try? await authorizedGet(url: playlistsURL, token: cleaned),
           let pJSON = try? JSONSerialization.jsonObject(with: pData) as? [String: Any],
           let collection = pJSON["collection"] as? [[String: Any]] {
            rawPlaylists.append(contentsOf: collection)
        }

        if let libURL = URL(string: "https://api-v2.soundcloud.com/me/library/all?limit=50&client_id=\(cid)"),
           let lData = try? await authorizedGet(url: libURL, token: cleaned),
           let lJSON = try? JSONSerialization.jsonObject(with: lData) as? [String: Any],
           let collection = lJSON["collection"] as? [[String: Any]] {
            for entry in collection {
                if let pl = (entry["playlist"] as? [String: Any]) {
                    rawPlaylists.append(pl)
                }
            }
        }

        var seenPlaylistIDs = Set<Int>()
        for pl in rawPlaylists {
            if let pid = pl["id"] as? Int {
                if seenPlaylistIDs.contains(pid) { continue }
                seenPlaylistIDs.insert(pid)
            }
            let title = (pl["title"] as? String) ?? "Плейлист"
            let rawTracks = (pl["tracks"] as? [[String: Any]]) ?? []
            let hydrated = await hydratePlaylistTracks(rawTracks: rawTracks, cid: cid, token: cleaned)
            if !hydrated.isEmpty {
                library.upsertSoundCloudPlaylist(name: title, tracks: hydrated)
            }
        }

        library.save()
        statusMessage = "Синхронизировано!"
    }

    private func hydratePlaylistTracks(rawTracks: [[String: Any]], cid: String, token: String) async -> [Track] {
        var parsedByID: [Int: Track] = [:]
        var orderedIDs: [Int] = []
        var missingIDs: [Int] = []

        for raw in rawTracks {
            guard let scID = raw["id"] as? Int else { continue }
            orderedIDs.append(scID)
            if let track = parseTrack(from: raw) {
                parsedByID[scID] = track
            } else {
                missingIDs.append(scID)
            }
        }

        // Batch-fetch stub track IDs in chunks of 40
        let chunkSize = 40
        for start in stride(from: 0, to: missingIDs.count, by: chunkSize) {
            let chunk = Array(missingIDs[start..<min(missingIDs.count, start + chunkSize)])
            let idsParam = chunk.map(String.init).joined(separator: ",")
            guard let url = URL(string: "https://api-v2.soundcloud.com/tracks?ids=\(idsParam)&client_id=\(cid)"),
                  let data = try? await authorizedGet(url: url, token: token),
                  let arr = try? JSONSerialization.jsonObject(with: data) as? [[String: Any]] else { continue }
            for dict in arr {
                if let track = parseTrack(from: dict), let scID = track.soundcloudID {
                    parsedByID[scID] = track
                }
            }
        }

        return orderedIDs.compactMap { parsedByID[$0] }
    }

    // MARK: - Resolve Live Stream URL (for instant online playback before offline download)

    func resolveStreamURL(for track: Track) async throws -> URL {
        guard let transcodingURLStr = track.transcodingURL else {
            throw SoundCloudDownloadError.trackNotStreamable
        }
        let cid = try await ensureClientID()
        let sep = transcodingURLStr.contains("?") ? "&" : "?"
        guard let metaURL = URL(string: "\(transcodingURLStr)\(sep)client_id=\(cid)") else {
            throw SoundCloudDownloadError.downloadFailed
        }
        let metaData = try await authorizedGet(url: metaURL, token: oauthToken)
        guard let metaJSON = try JSONSerialization.jsonObject(with: metaData) as? [String: Any],
              let streamStr = metaJSON["url"] as? String,
              let streamURL = URL(string: streamStr) else {
            throw SoundCloudDownloadError.downloadFailed
        }
        return streamURL
    }

    // MARK: - Download Single Track Offline (Supports both Progressive MP3 and HLS .m3u8!)

    func downloadSingleSyncedTrack(_ track: Track, library: LibraryStore) async throws {
        if downloadingTrackIDs.contains(track.id) { return }
        downloadingTrackIDs.insert(track.id)
        defer { downloadingTrackIDs.remove(track.id) }

        let streamURL = try await resolveStreamURL(for: track)
        let (firstData, response) = try await URLSession.shared.data(from: streamURL)

        let mimeType = (response as? HTTPURLResponse)?.mimeType?.lowercased() ?? ""
        let textPreview = String(data: firstData.prefix(64), encoding: .utf8) ?? ""
        let isHLS = textPreview.hasPrefix("#EXTM3U") || streamURL.pathExtension.lowercased() == "m3u8" || mimeType.contains("mpegurl")

        let finalAudioData: Data
        let fileExt: String

        if isHLS, let playlistText = String(data: firstData, encoding: .utf8) {
            let result = try await downloadHLSSegments(playlistText: playlistText, baseURL: streamURL)
            finalAudioData = result.data
            fileExt = result.ext
        } else {
            finalAudioData = firstData
            fileExt = mimeType.contains("mp4") ? "m4a" : "mp3"
        }

        guard finalAudioData.count > 1024 else {
            throw SoundCloudDownloadError.downloadFailed
        }

        var artData: Data?
        if let artStr = track.artworkURL, let artURL = URL(string: artStr) {
            artData = try? await URLSession.shared.data(from: artURL).0
        }

        library.markTrackDownloaded(track.id, audioData: finalAudioData, fileExtension: fileExt, artworkData: artData)
    }

    private func downloadHLSSegments(playlistText: String, baseURL: URL) async throws -> (data: Data, ext: String) {
        let lines = playlistText.components(separatedBy: .newlines).map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
        var initURL: URL?
        var segmentURLs: [URL] = []

        for line in lines {
            if line.isEmpty { continue }
            if line.hasPrefix("#EXT-X-MAP:") {
                if let uriRange = line.range(of: #"URI="([^"]+)""#, options: .regularExpression) {
                    let uriPart = String(line[uriRange])
                        .replacingOccurrences(of: "URI=\"", with: "")
                        .replacingOccurrences(of: "\"", with: "")
                    initURL = URL(string: uriPart, relativeTo: baseURL)?.absoluteURL
                }
            } else if !line.hasPrefix("#") {
                if let segURL = URL(string: line, relativeTo: baseURL)?.absoluteURL {
                    segmentURLs.append(segURL)
                }
            }
        }

        guard !segmentURLs.isEmpty else {
            throw SoundCloudDownloadError.downloadFailed
        }

        // Handle nested master playlist if first segment is another .m3u8
        if segmentURLs.count <= 4 && segmentURLs[0].path.lowercased().contains(".m3u8") {
            let (subData, _) = try await URLSession.shared.data(from: segmentURLs[0])
            if let subText = String(data: subData, encoding: .utf8), subText.hasPrefix("#EXTM3U") {
                return try await downloadHLSSegments(playlistText: subText, baseURL: segmentURLs[0])
            }
        }

        var combined = Data()
        var ext = "mp3"

        if let initURL {
            ext = "m4a"
            let (initData, _) = try await URLSession.shared.data(from: initURL)
            combined.append(initData)
        } else if segmentURLs[0].path.lowercased().contains(".m4s") || segmentURLs[0].path.lowercased().contains(".mp4") {
            ext = "m4a"
        }

        // Download segments concurrently in batches of 6 preserving exact order
        let batchSize = 6
        for start in stride(from: 0, to: segmentURLs.count, by: batchSize) {
            let end = min(segmentURLs.count, start + batchSize)
            let slice = Array(segmentURLs[start..<end])

            let chunks = try await withThrowingTaskGroup(of: (Int, Data).self) { group -> [Data] in
                for (offset, url) in slice.enumerated() {
                    group.addTask {
                        let (segData, _) = try await URLSession.shared.data(from: url)
                        return (offset, segData)
                    }
                }
                var ordered = Array(repeating: Data(), count: slice.count)
                for try await (idx, segData) in group {
                    ordered[idx] = segData
                }
                return ordered
            }

            for chunk in chunks {
                combined.append(chunk)
            }
        }

        return (combined, ext)
    }

    // MARK: - Download by Single SoundCloud URL

    func downloadTrack(from urlString: String, library: LibraryStore) async throws {
        guard let trackPageURL = URL(string: urlString.trimmingCharacters(in: .whitespacesAndNewlines)),
              trackPageURL.host?.contains("soundcloud.com") == true else {
            throw SoundCloudDownloadError.invalidURL
        }

        isDownloading = true
        defer { isDownloading = false }

        statusMessage = "Ищем трек..."
        let cid = try await ensureClientID()
        let encodedURL = trackPageURL.absoluteString.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? trackPageURL.absoluteString
        guard let resolveURL = URL(string: "https://api-v2.soundcloud.com/resolve?url=\(encodedURL)&client_id=\(cid)") else {
            throw SoundCloudDownloadError.invalidURL
        }

        let resolveData = try await authorizedGet(url: resolveURL, token: oauthToken)
        guard let json = try JSONSerialization.jsonObject(with: resolveData) as? [String: Any],
              let parsed = parseTrack(from: json) else {
            throw SoundCloudDownloadError.trackNotStreamable
        }

        let saved = library.upsertSoundCloudTrack(parsed)
        statusMessage = "Скачиваем «\(saved.title)»..."
        try await downloadSingleSyncedTrack(saved, library: library)
        statusMessage = "Готово! Трек сохранён оффлайн."
    }

    // MARK: - Helpers

    private func authorizedGet(url: URL, token: String) async throws -> Data {
        var req = URLRequest(url: url)
        if !token.isEmpty {
            req.setValue("OAuth \(token)", forHTTPHeaderField: "Authorization")
        }
        let (data, resp) = try await URLSession.shared.data(for: req)
        if let http = resp as? HTTPURLResponse, http.statusCode == 401 || http.statusCode == 403 {
            throw SoundCloudDownloadError.invalidToken
        }
        return data
    }

    private func appendClientID(_ urlString: String, cid: String) -> String {
        if urlString.contains("client_id=") { return urlString }
        let sep = urlString.contains("?") ? "&" : "?"
        return "\(urlString)\(sep)client_id=\(cid)"
    }

    private func parseTrack(from json: [String: Any]) -> Track? {
        guard let scID = json["id"] as? Int,
              let title = json["title"] as? String else { return nil }
        let user = json["user"] as? [String: Any]
        let artist = (user?["username"] as? String) ?? "SoundCloud"
        let durationMs = (json["duration"] as? Double) ?? 0
        let rawArt = (json["artwork_url"] as? String) ?? (user?["avatar_url"] as? String)
        let artworkURL = rawArt?.replacingOccurrences(of: "-large", with: "-t500x500")

        var transcodingURL: String?
        if let media = json["media"] as? [String: Any],
           let transcodings = media["transcodings"] as? [[String: Any]] {
            // 1. Progressive MP3
            let progressive = transcodings.first {
                let fmt = $0["format"] as? [String: Any]
                return (fmt?["protocol"] as? String) == "progressive"
            }
            // 2. HLS MP3 (audio/mpeg)
            let hlsMP3 = transcodings.first {
                let fmt = $0["format"] as? [String: Any]
                let proto = (fmt?["protocol"] as? String) ?? ""
                let mime = (fmt?["mime_type"] as? String) ?? ""
                return proto == "hls" && mime.contains("audio/mpeg")
            }
            // 3. Any non-encrypted stream
            let fallback = transcodings.first {
                let fmt = $0["format"] as? [String: Any]
                let proto = (fmt?["protocol"] as? String) ?? ""
                return !proto.contains("encrypted")
            }
            transcodingURL = (progressive?["url"] as? String)
                ?? (hlsMP3?["url"] as? String)
                ?? (fallback?["url"] as? String)
        }

        return Track(
            title: title,
            artist: artist,
            artworkURL: artworkURL,
            soundcloudID: scID,
            transcodingURL: transcodingURL,
            duration: durationMs / 1000.0
        )
    }

    private func ensureClientID() async throws -> String {
        if !clientID.isEmpty { return clientID }
        guard let homeURL = URL(string: "https://soundcloud.com") else {
            throw SoundCloudDownloadError.clientIDNotFound
        }
        let (htmlData, _) = try await URLSession.shared.data(from: homeURL)
        guard let html = String(data: htmlData, encoding: .utf8) else {
            throw SoundCloudDownloadError.clientIDNotFound
        }

        let scriptPattern = #"https://a-v2\.sndcdn\.com/assets/[a-zA-Z0-9\-]+\.js"#
        guard let regex = try? NSRegularExpression(pattern: scriptPattern) else {
            throw SoundCloudDownloadError.clientIDNotFound
        }
        let matches = regex.matches(in: html, range: NSRange(html.startIndex..., in: html))

        for match in matches.reversed() {
            guard let range = Range(match.range, in: html),
                  let jsURL = URL(string: String(html[range])),
                  let (jsData, _) = try? await URLSession.shared.data(from: jsURL),
                  let js = String(data: jsData, encoding: .utf8) else { continue }

            if let idRange = js.range(of: #"client_id:"([a-zA-Z0-9]{32})""#, options: .regularExpression) {
                let extracted = String(js[idRange])
                    .replacingOccurrences(of: "client_id:\"", with: "")
                    .replacingOccurrences(of: "\"", with: "")
                if extracted.count == 32 {
                    self.clientID = extracted
                    return extracted
                }
            }
        }
        throw SoundCloudDownloadError.clientIDNotFound
    }
}
