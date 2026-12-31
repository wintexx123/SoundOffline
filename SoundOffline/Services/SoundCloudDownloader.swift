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

        // 1. Sync Likes (Мои треки)
        statusMessage = "Загружаем «Мои треки»..."
        var nextLikesURL: String? = "https://api-v2.soundcloud.com/users/\(userID)/likes?limit=50&client_id=\(cid)"
        var page = 0
        while let urlStr = nextLikesURL, let url = URL(string: appendClientID(urlStr, cid: cid)), page < 10 {
            page += 1
            let data = try await authorizedGet(url: url, token: cleaned)
            guard let json = try JSONSerialization.jsonObject(with: data) as? [String: Any] else { break }
            let collection = (json["collection"] as? [[String: Any]]) ?? []
            for item in collection {
                if let trackDict = item["track"] as? [String: Any],
                   let track = parseTrack(from: trackDict) {
                    _ = library.upsertSoundCloudTrack(track)
                }
            }
            nextLikesURL = json["next_href"] as? String
        }

        // 2. Sync Playlists (Плейлисты)
        statusMessage = "Загружаем «Плейлисты»..."
        if let playlistsURL = URL(string: "https://api-v2.soundcloud.com/users/\(userID)/playlists?limit=50&client_id=\(cid)") {
            let pData = try await authorizedGet(url: playlistsURL, token: cleaned)
            if let pJSON = try JSONSerialization.jsonObject(with: pData) as? [String: Any],
               let collection = pJSON["collection"] as? [[String: Any]] {
                for pl in collection {
                    let title = (pl["title"] as? String) ?? "Плейлист"
                    let rawTracks = (pl["tracks"] as? [[String: Any]]) ?? []
                    let parsed = rawTracks.compactMap { parseTrack(from: $0) }
                    if !parsed.isEmpty {
                        library.upsertSoundCloudPlaylist(name: title, tracks: parsed)
                    }
                }
            }
        }

        library.save()
        statusMessage = "Синхронизировано! Нажми «Скачать всё в оффлайн»."
    }

    // MARK: - Download All / Single Track Offline (No 250MB limit)

    func downloadAllOffline(tracks: [Track], library: LibraryStore) async {
        let pending = tracks.filter { !$0.isDownloadedOffline && $0.transcodingURL != nil }
        guard !pending.isEmpty else {
            statusMessage = "Все треки уже сохранены оффлайн!"
            return
        }

        isDownloading = true
        batchProgress = 0
        defer { isDownloading = false }

        let total = pending.count
        var doneCount = 0

        for track in pending {
            statusMessage = "Скачивание \(doneCount + 1)/\(total): \(track.title)"
            try? await downloadSingleSyncedTrack(track, library: library)
            doneCount += 1
            batchProgress = Double(doneCount) / Double(total)
        }

        statusMessage = "Готово! Сохранено оффлайн: \(doneCount) треков."
    }

    func downloadSingleSyncedTrack(_ track: Track, library: LibraryStore) async throws {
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

        let (audioData, _) = try await URLSession.shared.data(from: streamURL)
        var artData: Data?
        if let artStr = track.artworkURL, let artURL = URL(string: artStr) {
            artData = try? await URLSession.shared.data(from: artURL).0
        }

        library.markTrackDownloaded(track.id, audioData: audioData, fileExtension: "mp3", artworkData: artData)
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
        let artworkURL = (json["artwork_url"] as? String)?.replacingOccurrences(of: "-large", with: "-t500x500")

        var transcodingURL: String?
        if let media = json["media"] as? [String: Any],
           let transcodings = media["transcodings"] as? [[String: Any]] {
            let progressive = transcodings.first {
                let fmt = $0["format"] as? [String: Any]
                return (fmt?["protocol"] as? String) == "progressive"
            }
            transcodingURL = (progressive?["url"] as? String) ?? (transcodings.first?["url"] as? String)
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
