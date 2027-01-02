import Foundation
import AVFoundation
import WebKit

enum SoundCloudDownloadError: LocalizedError {
    case invalidURL
    case invalidToken
    case clientIDNotFound
    case drmProtectedTrack
    case trackNotStreamable
    case downloadFailed(String)

    var errorDescription: String? {
        switch self {
        case .invalidURL:
            return "Неверная ссылка. Вставь ссылку на SoundCloud (soundcloud.com/...)."
        case .invalidToken:
            return "Не удалось найти аккаунт. Вставь свежий oauth_token или ссылку на свой профиль SoundCloud."
        case .clientIDNotFound:
            return "Не удалось получить ключ SoundCloud (проверь интернет)."
        case .drmProtectedTrack:
            return "Этот трек зашифрован защитой SoundCloud Go+ (FairPlay DRM) и недоступен без подписки."
        case .trackNotStreamable:
            return "У этого трека нет доступного аудиопотока."
        case .downloadFailed(let detail):
            return "Ошибка загрузки трека: \(detail)"
        }
    }
}

private struct TranscodingCandidate {
    let url: String
    let isHLS: Bool
    let isMP4Container: Bool
    let score: Int
}

@MainActor
final class SoundCloudDownloader: ObservableObject {
    @Published var isDownloading = false
    @Published var isSyncingLibrary = false
    @Published var downloadingTrackIDs: Set<UUID> = []
    @Published var statusMessage = ""
    @Published var syncFeedbackMessage: String?
    @Published var lastErrorMessage: String?
    @Published var username: String {
        didSet { UserDefaults.standard.set(username, forKey: "sc_username") }
    }
    @Published var savedUserID: Int {
        didSet { UserDefaults.standard.set(savedUserID, forKey: "sc_user_id") }
    }
    @Published var oauthToken: String {
        didSet { UserDefaults.standard.set(oauthToken, forKey: "sc_oauth_token") }
    }
    @Published var clientID: String {
        didSet { UserDefaults.standard.set(clientID, forKey: "sc_client_id") }
    }

    var isLoggedIn: Bool {
        savedUserID > 0 || !oauthToken.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    var hasActiveOAuthSession: Bool {
        let trimmed = oauthToken.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return false }
        return !Self.isJWTExpired(trimmed)
    }

    init() {
        let existingToken = UserDefaults.standard.string(forKey: "sc_oauth_token") ?? ""
        self.username = UserDefaults.standard.string(forKey: "sc_username") ?? ""
        self.oauthToken = existingToken
        self.clientID = UserDefaults.standard.string(forKey: "sc_client_id") ?? ""

        let storedUID = UserDefaults.standard.integer(forKey: "sc_user_id")
        if storedUID > 0 {
            self.savedUserID = storedUID
        } else if let extractedUID = Self.extractUserIDFromJWT(existingToken) {
            self.savedUserID = extractedUID
            UserDefaults.standard.set(extractedUID, forKey: "sc_user_id")
        } else {
            self.savedUserID = 0
        }
    }

    // MARK: - Login / Sync via oauth_token OR SoundCloud Profile Link (Works even if JWT expired!)

    func loginAndSync(token input: String, library: LibraryStore) async throws {
        let cleaned = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleaned.isEmpty else {
            if savedUserID > 0 {
                try await syncByUserID(savedUserID, token: nil, library: library)
                return
            }
            throw SoundCloudDownloadError.invalidToken
        }

        isDownloading = true
        lastErrorMessage = nil
        defer { isDownloading = false }

        statusMessage = "Подключаемся к SoundCloud..."
        let cid = try await ensureClientID()

        var resolvedUserID: Int?
        var resolvedUsername: String?
        var activeValidToken: String?

        // Option A: User pasted their SoundCloud profile URL (e.g. https://soundcloud.com/myname)
        if cleaned.lowercased().contains("soundcloud.com/") {
            let encoded = cleaned.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? cleaned
            if let resolveURL = URL(string: "https://api-v2.soundcloud.com/resolve?url=\(encoded)&client_id=\(cid)"),
               let data = try? await apiGet(url: resolveURL, token: nil),
               let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
               let uid = json["id"] as? Int {
                resolvedUserID = uid
                resolvedUsername = json["username"] as? String
            }
        } else {
            // Option B: User pasted oauth_token (even if expired, we can decode userID from JWT!)
            if let meURL = URL(string: "https://api-v2.soundcloud.com/me?client_id=\(cid)"),
               let meData = try? await strictOAuthGet(url: meURL, token: cleaned),
               let meJSON = try? JSONSerialization.jsonObject(with: meData) as? [String: Any],
               let uid = meJSON["id"] as? Int {
                resolvedUserID = uid
                resolvedUsername = meJSON["username"] as? String
                activeValidToken = cleaned
                self.oauthToken = cleaned
            } else if let jwtUID = Self.extractUserIDFromJWT(cleaned) {
                resolvedUserID = jwtUID
                if let uURL = URL(string: "https://api-v2.soundcloud.com/users/\(jwtUID)?client_id=\(cid)"),
                   let uData = try? await apiGet(url: uURL, token: nil),
                   let uJSON = try? JSONSerialization.jsonObject(with: uData) as? [String: Any] {
                    resolvedUsername = uJSON["username"] as? String
                }
            }
        }

        guard let userID = resolvedUserID else {
            throw SoundCloudDownloadError.invalidToken
        }

        self.savedUserID = userID
        if let name = resolvedUsername, !name.isEmpty {
            self.username = name
        }

        _ = try await syncByUserID(userID, token: activeValidToken, library: library)
    }

    /// Harvests a fresh `oauth_token` cookie from WKWebsiteDataStore if the user signed in via the in-app SoundCloud WebView.
    func harvestOAuthTokenFromWebCookies() async -> String? {
        let cookies = await withCheckedContinuation { (continuation: CheckedContinuation<[HTTPCookie], Never>) in
            WKWebsiteDataStore.default().httpCookieStore.getAllCookies { list in
                continuation.resume(returning: list)
            }
        }
        for cookie in cookies where cookie.name == "oauth_token" && cookie.domain.contains("soundcloud.com") {
            let val = cookie.value.trimmingCharacters(in: .whitespacesAndNewlines)
            if !val.isEmpty && !Self.isJWTExpired(val) {
                if self.oauthToken != val {
                    self.oauthToken = val
                }
                if self.savedUserID == 0, let uid = Self.extractUserIDFromJWT(val) {
                    self.savedUserID = uid
                }
                return val
            }
        }
        return nil
    }

    private func resolveActiveToken(candidate: String?) async -> String? {
        if let candidate, !candidate.isEmpty, !Self.isJWTExpired(candidate) {
            return candidate
        }
        if let harvested = await harvestOAuthTokenFromWebCookies() {
            return harvested
        }
        return nil
    }

    /// Quick one-tap refresh from "Мои треки" to pull newly liked SoundCloud tracks and playlists.
    func refreshLibrary(library: LibraryStore) async {
        guard !isSyncingLibrary && !isDownloading else { return }
        isSyncingLibrary = true
        isDownloading = true
        lastErrorMessage = nil
        syncFeedbackMessage = "Синхронизация с SoundCloud..."
        defer {
            isSyncingLibrary = false
            isDownloading = false
        }

        do {
            let trimmedToken = oauthToken.trimmingCharacters(in: .whitespacesAndNewlines)
            let activeToken = await resolveActiveToken(candidate: trimmedToken)

            if savedUserID == 0, let uid = Self.extractUserIDFromJWT(trimmedToken) {
                savedUserID = uid
            }

            if savedUserID > 0 {
                let result = try await syncByUserID(
                    savedUserID,
                    token: activeToken,
                    library: library
                )
                if result.added > 0 {
                    syncFeedbackMessage = "Добавлено новых треков: \(result.added)"
                } else if result.reordered {
                    syncFeedbackMessage = "Треки выстроены в порядке SoundCloud (\(library.tracks.count))"
                } else {
                    syncFeedbackMessage = "Библиотека актуальна (\(library.tracks.count) треков)"
                }
            } else if !trimmedToken.isEmpty {
                let beforeCount = library.tracks.count
                try await loginAndSync(token: trimmedToken, library: library)
                let added = max(0, library.tracks.count - beforeCount)
                syncFeedbackMessage = added > 0
                    ? "Добавлено новых треков: \(added)"
                    : "Библиотека синхронизирована"
            } else {
                throw SoundCloudDownloadError.invalidToken
            }

            Task { @MainActor in
                try? await Task.sleep(nanoseconds: 3_000_000_000)
                if !self.isSyncingLibrary {
                    self.syncFeedbackMessage = nil
                }
            }
        } catch {
            syncFeedbackMessage = nil
            lastErrorMessage = error.localizedDescription
        }
    }

    @discardableResult
    private func syncByUserID(_ userID: Int, token: String?, library: LibraryStore) async throws -> (added: Int, reordered: Bool) {
        let cid = try await ensureClientID()

        // Verify token once upfront so expired tokens NEVER cause 401 delays on every page!
        var verifiedToken: String? = nil
        if let candidate = await resolveActiveToken(candidate: token),
           let meURL = URL(string: withCacheBuster("https://api-v2.soundcloud.com/me?client_id=\(cid)")),
           let _ = try? await strictOAuthGet(url: meURL, token: candidate) {
            verifiedToken = candidate
        }

        // 1. Sync ALL Likes (Мои треки) — limit=100, up to 50 pages (5,000 tracks!), exact SoundCloud newest-first order
        statusMessage = "Загружаем «Мои треки»..."
        var rawLikeTrackDicts: [[String: Any]] = []
        var seenLikeSCIDs = Set<Int>()

        if let validToken = verifiedToken {
            var nextMeLikes: String? = "https://api-v2.soundcloud.com/me/track_likes?limit=100&client_id=\(cid)"
            var mePage = 0
            while let urlStr = nextMeLikes,
                  let url = URL(string: withCacheBuster(appendClientID(urlStr, cid: cid))),
                  mePage < 50 {
                mePage += 1
                guard let meData = try? await strictOAuthGet(url: url, token: validToken),
                      let meJSON = try? JSONSerialization.jsonObject(with: meData) as? [String: Any] else { break }
                let meCol = (meJSON["collection"] as? [[String: Any]]) ?? []
                for item in meCol {
                    let trackDict = (item["track"] as? [String: Any]) ?? item
                    if let scID = trackDict["id"] as? Int, !seenLikeSCIDs.contains(scID) {
                        seenLikeSCIDs.insert(scID)
                        rawLikeTrackDicts.append(trackDict)
                    }
                }
                nextMeLikes = meJSON["next_href"] as? String
            }
        }

        if rawLikeTrackDicts.isEmpty {
            var nextLikesURL: String? = "https://api-v2.soundcloud.com/users/\(userID)/track_likes?limit=100&client_id=\(cid)"
            var page = 0

            while let urlStr = nextLikesURL,
                  let url = URL(string: withCacheBuster(appendClientID(urlStr, cid: cid))),
                  page < 50 {
                page += 1
                let data: Data
                if page == 1 {
                    data = try await apiGet(url: url, token: nil)
                } else {
                    guard let pageData = try? await apiGet(url: url, token: nil) else { break }
                    data = pageData
                }

                guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { break }
                let collection = (json["collection"] as? [[String: Any]]) ?? []
                for item in collection {
                    let trackDict = (item["track"] as? [String: Any]) ?? item
                    if let scID = trackDict["id"] as? Int, !seenLikeSCIDs.contains(scID) {
                        seenLikeSCIDs.insert(scID)
                        rawLikeTrackDicts.append(trackDict)
                    }
                }
                nextLikesURL = json["next_href"] as? String
            }
        }

        let syncedLikeTracks = await hydratePlaylistTracks(rawTracks: rawLikeTrackDicts, cid: cid)
        let likesMerge = library.mergeSyncedLikes(syncedLikeTracks)
        var newlyAddedCount = likesMerge.added

        // 2. Sync ALL Playlists (Public + Liked Playlists + Authenticated Library/Private + Saved Secret Tokens + Legacy 5-track Recovery!)
        statusMessage = "Загружаем «Плейлисты»..."
        var rawPlaylists: [[String: Any]] = []

        // 2a. Authenticated /me/library/all and /me/playlists (captures private playlists like "дота"!)
        if let validToken = verifiedToken {
            var nextLibURL: String? = "https://api-v2.soundcloud.com/me/library/all?limit=50&client_id=\(cid)"
            var libPage = 0
            while let urlStr = nextLibURL,
                  let libURL = URL(string: withCacheBuster(appendClientID(urlStr, cid: cid))),
                  libPage < 10 {
                libPage += 1
                guard let lData = try? await strictOAuthGet(url: libURL, token: validToken),
                      let lJSON = try? JSONSerialization.jsonObject(with: lData) as? [String: Any] else { break }
                let collection = (lJSON["collection"] as? [[String: Any]]) ?? []
                for entry in collection {
                    if let pl = entry["playlist"] as? [String: Any] {
                        rawPlaylists.append(pl)
                    } else if (entry["kind"] as? String) == "playlist" {
                        rawPlaylists.append(entry)
                    }
                }
                nextLibURL = lJSON["next_href"] as? String
            }

            if let myPlsURL = URL(string: withCacheBuster("https://api-v2.soundcloud.com/me/playlists?limit=50&client_id=\(cid)")),
               let mpData = try? await strictOAuthGet(url: myPlsURL, token: validToken),
               let mpJSON = try? JSONSerialization.jsonObject(with: mpData) as? [String: Any],
               let mpCol = mpJSON["collection"] as? [[String: Any]] {
                rawPlaylists.append(contentsOf: mpCol)
            }
        }

        // 2b. Public user playlists
        if let playlistsURL = URL(string: withCacheBuster("https://api-v2.soundcloud.com/users/\(userID)/playlists?limit=50&client_id=\(cid)")),
           let pData = try? await apiGet(url: playlistsURL, token: nil),
           let pJSON = try? JSONSerialization.jsonObject(with: pData) as? [String: Any],
           let collection = pJSON["collection"] as? [[String: Any]] {
            rawPlaylists.append(contentsOf: collection)
        }

        // 2c. Liked playlists from other users (/playlist_likes)
        if let likedPlsURL = URL(string: withCacheBuster("https://api-v2.soundcloud.com/users/\(userID)/playlist_likes?limit=50&client_id=\(cid)")),
           let lpData = try? await apiGet(url: likedPlsURL, token: nil),
           let lpJSON = try? JSONSerialization.jsonObject(with: lpData) as? [String: Any],
           let lpCol = lpJSON["collection"] as? [[String: Any]] {
            for item in lpCol {
                let pl = (item["playlist"] as? [String: Any]) ?? item
                rawPlaylists.append(pl)
            }
        }

        // 2d. Previously saved playlists with soundcloudPlaylistID / permanent secretToken (works even after 24h JWT expiry!)
        for savedPL in library.playlists {
            if let pid = savedPL.soundcloudPlaylistID {
                var stub: [String: Any] = ["id": pid, "title": savedPL.name]
                if let sec = savedPL.secretToken { stub["secret_token"] = sec }
                rawPlaylists.append(stub)
            }
        }

        var seenPlaylistIDs = Set<Int>()
        var updatedPlaylistNamesLower = Set<String>()

        for pl in rawPlaylists {
            guard let pid = pl["id"] as? Int else { continue }
            if seenPlaylistIDs.contains(pid) { continue }
            seenPlaylistIDs.insert(pid)

            let secretToken = (pl["secret_token"] as? String)
                ?? Self.extractSecretToken(from: pl["secret_uri"] as? String)
                ?? Self.extractSecretToken(from: pl["uri"] as? String)

            // Always expand full playlist via /playlists/{pid} whenever embedded tracks are missing or truncated (<= 5)!
            let fullPL = await fetchFullPlaylistDict(
                pid: pid,
                fallbackDict: pl,
                secretToken: secretToken,
                token: verifiedToken,
                cid: cid
            )

            let title = (fullPL["title"] as? String) ?? (pl["title"] as? String) ?? "Плейлист"
            let finalSecret = (fullPL["secret_token"] as? String) ?? secretToken
            let rawTracks = (fullPL["tracks"] as? [[String: Any]]) ?? []
            let hydrated = await hydratePlaylistTracks(rawTracks: rawTracks, cid: cid, token: verifiedToken)
            if !hydrated.isEmpty {
                updatedPlaylistNamesLower.insert(title.lowercased())
                newlyAddedCount += library.upsertSoundCloudPlaylist(
                    name: title,
                    soundcloudPlaylistID: pid,
                    secretToken: finalSecret,
                    tracks: hydrated
                )
            }
        }

        // 2e. Auto-recover any legacy 5-track truncated public playlist from Dec 31 (e.g. "дота" if public!)
        for existingPL in library.playlists {
            guard existingPL.soundcloudPlaylistID == nil,
                  !updatedPlaylistNamesLower.contains(existingPL.name.lowercased()),
                  existingPL.trackIDs.count >= 2 && existingPL.trackIDs.count <= 5 else { continue }
            let knownSCIDs = Set(library.tracks(in: existingPL).compactMap(\.soundcloudID))
            guard knownSCIDs.count >= 2 else { continue }
            let q = existingPL.name.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? existingPL.name
            guard let searchURL = URL(string: withCacheBuster("https://api-v2.soundcloud.com/search/playlists?q=\(q)&limit=20&client_id=\(cid)")),
                  let sData = try? await apiGet(url: searchURL, token: nil),
                  let sJSON = try? JSONSerialization.jsonObject(with: sData) as? [String: Any],
                  let candidates = sJSON["collection"] as? [[String: Any]] else { continue }

            for cand in candidates {
                guard let pid = cand["id"] as? Int else { continue }
                let fullCand = await fetchFullPlaylistDict(pid: pid, fallbackDict: cand, secretToken: nil, token: verifiedToken, cid: cid)
                let candTracks = (fullCand["tracks"] as? [[String: Any]]) ?? []
                let candIDs = Set(candTracks.compactMap { $0["id"] as? Int })
                if candIDs.intersection(knownSCIDs).count >= min(3, knownSCIDs.count) && candTracks.count > existingPL.trackIDs.count {
                    let hydrated = await hydratePlaylistTracks(rawTracks: candTracks, cid: cid, token: verifiedToken)
                    if hydrated.count > existingPL.trackIDs.count {
                        newlyAddedCount += library.upsertSoundCloudPlaylist(
                            name: existingPL.name,
                            soundcloudPlaylistID: pid,
                            secretToken: nil,
                            tracks: hydrated
                        )
                    }
                    break
                }
            }
        }

        library.save()
        statusMessage = "Готово! Синхронизировано."
        return (newlyAddedCount, likesMerge.reordered)
    }

    private func fetchFullPlaylistDict(
        pid: Int,
        fallbackDict: [String: Any],
        secretToken: String?,
        token: String?,
        cid: String
    ) async -> [String: Any] {
        let embedded = (fallbackDict["tracks"] as? [[String: Any]]) ?? []
        let expectedCount = (fallbackDict["track_count"] as? Int) ?? 0
        if !embedded.isEmpty && expectedCount > 0 && embedded.count >= expectedCount && embedded.count > 5 {
            return fallbackDict
        }

        var urlStr = "https://api-v2.soundcloud.com/playlists/\(pid)?representation=full&client_id=\(cid)"
        if let sec = secretToken, !sec.isEmpty {
            let encSec = sec.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? sec
            urlStr += "&secret_token=\(encSec)"
        }
        guard let fullURL = URL(string: withCacheBuster(urlStr)) else { return fallbackDict }

        if let validToken = token,
           let authData = try? await strictOAuthGet(url: fullURL, token: validToken),
           let authJSON = try? JSONSerialization.jsonObject(with: authData) as? [String: Any],
           let fullTracks = authJSON["tracks"] as? [[String: Any]], !fullTracks.isEmpty {
            return authJSON
        }

        if let pubData = try? await apiGet(url: fullURL, token: nil),
           let pubJSON = try? JSONSerialization.jsonObject(with: pubData) as? [String: Any],
           let fullTracks = pubJSON["tracks"] as? [[String: Any]], !fullTracks.isEmpty {
            return pubJSON
        }

        return fallbackDict
    }

    private func hydratePlaylistTracks(rawTracks: [[String: Any]], cid: String, token: String? = nil) async -> [Track] {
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

        let chunkSize = 35
        for start in stride(from: 0, to: missingIDs.count, by: chunkSize) {
            let chunk = Array(missingIDs[start..<min(missingIDs.count, start + chunkSize)])
            let idsParam = chunk.map(String.init).joined(separator: ",")
            guard let url = URL(string: withCacheBuster("https://api-v2.soundcloud.com/tracks?ids=\(idsParam)&client_id=\(cid)")),
                  let data = try? await apiGet(url: url, token: token),
                  let arr = try? JSONSerialization.jsonObject(with: data) as? [[String: Any]] else { continue }
            for dict in arr {
                if let track = parseTrack(from: dict), let scID = track.soundcloudID {
                    parsedByID[scID] = track
                }
            }
        }

        // Single-track fallback for any remaining stub IDs omitted by bulk /tracks?ids=
        let stillMissing = missingIDs.filter { parsedByID[$0] == nil }.prefix(6)
        for scID in stillMissing {
            if let singleURL = URL(string: withCacheBuster("https://api-v2.soundcloud.com/tracks/\(scID)?client_id=\(cid)")),
               let data = try? await apiGet(url: singleURL, token: nil),
               let dict = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
               let track = parseTrack(from: dict) {
                parsedByID[scID] = track
            }
        }

        return orderedIDs.compactMap { parsedByID[$0] }
    }

    // MARK: - Fresh Candidate Resolution (Immune to stale abr_sq URLs or expired OAuth tokens!)

    private func fetchRankedCandidates(for track: Track) async throws -> (candidates: [TranscodingCandidate], trackAuth: String?, artworkURL: String?) {
        let cid = try await ensureClientID()

        if let scID = track.soundcloudID,
           let trackInfoURL = URL(string: "https://api-v2.soundcloud.com/tracks/\(scID)?client_id=\(cid)"),
           let data = try? await apiGet(url: trackInfoURL, token: nil),
           let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
            let ta = json["track_authorization"] as? String
            let user = json["user"] as? [String: Any]
            let rawArt = (json["artwork_url"] as? String) ?? (user?["avatar_url"] as? String)
            let artURL = rawArt?.replacingOccurrences(of: "-large", with: "-t500x500") ?? track.artworkURL

            if let media = json["media"] as? [String: Any],
               let transcodings = media["transcodings"] as? [[String: Any]] {
                let ranked = Self.rankTranscodings(transcodings)
                if ranked.isEmpty && Self.hasOnlyEncryptedStreams(transcodings) {
                    throw SoundCloudDownloadError.drmProtectedTrack
                }
                if !ranked.isEmpty {
                    return (ranked, ta, artURL)
                }
            }
        }

        // Fallback to stored transcodingURL if it isn't a dead abr_sq stream
        if let stored = track.transcodingURL, !stored.contains("/abr") {
            let candidate = TranscodingCandidate(
                url: stored,
                isHLS: stored.contains("/hls"),
                isMP4Container: true,
                score: 50
            )
            return ([candidate], track.trackAuthorization, track.artworkURL)
        }

        if track.isDRMLocked == true {
            throw SoundCloudDownloadError.drmProtectedTrack
        }
        throw SoundCloudDownloadError.trackNotStreamable
    }

    private func resolveCandidateStreamURL(_ candidate: TranscodingCandidate, trackAuth: String?) async throws -> URL {
        let cid = try await ensureClientID()
        let sep = candidate.url.contains("?") ? "&" : "?"
        var urlStr = "\(candidate.url)\(sep)client_id=\(cid)"
        if let ta = trackAuth, !ta.isEmpty {
            let encTA = ta.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? ta
            urlStr += "&track_authorization=\(encTA)"
        }
        guard let metaURL = URL(string: urlStr) else {
            throw SoundCloudDownloadError.downloadFailed("Неверный URL потока")
        }
        let metaData = try await apiGet(url: metaURL, token: nil)
        guard let metaJSON = try JSONSerialization.jsonObject(with: metaData) as? [String: Any],
              let streamStr = metaJSON["url"] as? String,
              let streamURL = Self.safeURL(from: streamStr) else {
            throw SoundCloudDownloadError.downloadFailed("Пустой ответ потока")
        }
        return streamURL
    }

    // MARK: - Resolve Live Stream URL for Online Playback

    func resolveStreamURL(for track: Track) async throws -> URL {
        lastErrorMessage = nil
        let (candidates, trackAuth, _) = try await fetchRankedCandidates(for: track)
        var lastErr: Error = SoundCloudDownloadError.trackNotStreamable
        for candidate in candidates {
            do {
                return try await resolveCandidateStreamURL(candidate, trackAuth: trackAuth)
            } catch {
                lastErr = error
            }
        }
        throw lastErr
    }

    // MARK: - Download Single Track Offline -> Clean Verified Apple .m4a / .mp3

    func downloadSingleSyncedTrack(_ track: Track, library: LibraryStore) async throws {
        if downloadingTrackIDs.contains(track.id) { return }
        downloadingTrackIDs.insert(track.id)
        lastErrorMessage = nil
        defer { downloadingTrackIDs.remove(track.id) }

        do {
            let (candidates, trackAuth, freshArtURL) = try await fetchRankedCandidates(for: track)
            var downloadedSuccess = false
            var lastFailure: Error = SoundCloudDownloadError.trackNotStreamable

            for candidate in candidates {
                do {
                    let streamURL = try await resolveCandidateStreamURL(candidate, trackAuth: trackAuth)
                    let (firstData, response) = try await URLSession.shared.data(from: streamURL)

                    let mimeType = (response as? HTTPURLResponse)?.mimeType?.lowercased() ?? ""
                    let headText = String(data: firstData.prefix(128), encoding: .utf8) ?? ""
                    let isM3U8 = headText.contains("#EXTM3U") || streamURL.pathExtension.lowercased() == "m3u8" || mimeType.contains("mpegurl")

                    let tempFileURL: URL
                    let finalExt: String

                    if isM3U8, let playlistText = String(data: firstData, encoding: .utf8) {
                        if playlistText.contains("KEYFORMAT=\"com.apple.streamingkeydelivery\"") || playlistText.contains("skd://") {
                            throw SoundCloudDownloadError.drmProtectedTrack
                        }
                        let assembled = try await downloadAndAssembleHLS(playlistText: playlistText, baseURL: streamURL)
                        tempFileURL = assembled.fileURL
                        finalExt = assembled.ext
                    } else {
                        let ext = (candidate.isMP4Container || mimeType.contains("mp4")) ? "m4a" : "mp3"
                        let rawTemp = FileManager.default.temporaryDirectory.appendingPathComponent("sc_prog_\(UUID().uuidString).\(ext)")
                        try firstData.write(to: rawTemp, options: .atomic)
                        tempFileURL = rawTemp
                        finalExt = ext
                    }

                    // Verify with Apple AVURLAsset that the saved file is 100% playable offline!
                    let asset = AVURLAsset(url: tempFileURL)
                    let isPlayable = (try? await asset.load(.isPlayable)) ?? false
                    let cmDur = try? await asset.load(.duration)
                    let durSec = cmDur.map { CMTimeGetSeconds($0) } ?? 0

                    guard isPlayable, durSec.isFinite, durSec > 0.5 else {
                        try? FileManager.default.removeItem(at: tempFileURL)
                        throw SoundCloudDownloadError.downloadFailed("Формат аудио не прошёл проверку AVFoundation")
                    }

                    var artData: Data?
                    if let artStr = freshArtURL ?? track.artworkURL, let artURL = URL(string: artStr) {
                        artData = try? await URLSession.shared.data(from: artURL).0
                    }

                    try library.markTrackDownloadedFromFile(
                        track.id,
                        tempFileURL: tempFileURL,
                        fileExtension: finalExt,
                        verifiedDuration: durSec,
                        artworkData: artData
                    )
                    downloadedSuccess = true
                    break
                } catch SoundCloudDownloadError.drmProtectedTrack {
                    throw SoundCloudDownloadError.drmProtectedTrack
                } catch {
                    lastFailure = error
                }
            }

            if !downloadedSuccess {
                throw lastFailure
            }
        } catch {
            lastErrorMessage = error.localizedDescription
            throw error
        }
    }

    private func downloadAndAssembleHLS(playlistText: String, baseURL: URL) async throws -> (fileURL: URL, ext: String) {
        let lines = playlistText.components(separatedBy: .newlines).map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
        var initURL: URL?
        var segmentURLs: [URL] = []

        for line in lines {
            if line.isEmpty { continue }
            if line.hasPrefix("#EXT-X-MAP:") {
                if let startQuote = line.range(of: "URI=\""),
                   let endQuote = line.range(of: "\"", range: startQuote.upperBound..<line.endIndex) {
                    let uriStr = String(line[startQuote.upperBound..<endQuote.lowerBound])
                    initURL = Self.safeURL(from: uriStr, relativeTo: baseURL)
                }
            } else if !line.hasPrefix("#") {
                if let segURL = Self.safeURL(from: line, relativeTo: baseURL) {
                    segmentURLs.append(segURL)
                }
            }
        }

        guard !segmentURLs.isEmpty else {
            throw SoundCloudDownloadError.downloadFailed("Пустой HLS-плейлист")
        }

        // Follow nested master playlist if needed
        if segmentURLs.count <= 4 && segmentURLs[0].path.lowercased().contains(".m3u8") {
            let (subData, _) = try await URLSession.shared.data(from: segmentURLs[0])
            if let subText = String(data: subData, encoding: .utf8), subText.contains("#EXTM3U") {
                return try await downloadAndAssembleHLS(playlistText: subText, baseURL: segmentURLs[0])
            }
        }

        let isFragmentedMP4 = (initURL != nil) || segmentURLs[0].path.lowercased().contains(".m4s") || segmentURLs[0].path.lowercased().contains(".mp4")
        var combined = Data()

        if let initURL {
            let (initData, _) = try await URLSession.shared.data(from: initURL)
            combined.append(initData)
        }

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

        guard combined.count >= 24_000 else {
            throw SoundCloudDownloadError.downloadFailed("Аудиопоток слишком короткий")
        }

        if isFragmentedMP4 {
            let rawFMP4URL = FileManager.default.temporaryDirectory.appendingPathComponent("sc_raw_\(UUID().uuidString).mp4")
            let cleanM4AURL = FileManager.default.temporaryDirectory.appendingPathComponent("sc_clean_\(UUID().uuidString).m4a")
            try combined.write(to: rawFMP4URL, options: .atomic)

            // Remux fragmented fMP4 into standard Apple M4A container for instant AVAudioPlayer playback & seeking
            let rawAsset = AVURLAsset(url: rawFMP4URL)
            if let exporter = AVAssetExportSession(asset: rawAsset, presetName: AVAssetExportPresetPassthrough) {
                exporter.outputURL = cleanM4AURL
                exporter.outputFileType = .m4a
                await exporter.export()
                if exporter.status == .completed, FileManager.default.fileExists(atPath: cleanM4AURL.path) {
                    try? FileManager.default.removeItem(at: rawFMP4URL)
                    return (cleanM4AURL, "m4a")
                }
            }
            // Fallback to raw .m4a if passthrough export wasn't needed
            let fallbackM4A = FileManager.default.temporaryDirectory.appendingPathComponent("sc_fb_\(UUID().uuidString).m4a")
            try? FileManager.default.moveItem(at: rawFMP4URL, to: fallbackM4A)
            return (fallbackM4A, "m4a")
        } else {
            let mp3URL = FileManager.default.temporaryDirectory.appendingPathComponent("sc_mp3_\(UUID().uuidString).mp3")
            try combined.write(to: mp3URL, options: .atomic)
            return (mp3URL, "mp3")
        }
    }

    // MARK: - Download Track OR Import Full Playlist by SoundCloud URL

    func downloadTrack(from urlString: String, library: LibraryStore) async throws {
        let trimmedURL = urlString.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let pageURL = URL(string: trimmedURL),
              pageURL.host?.contains("soundcloud.com") == true else {
            throw SoundCloudDownloadError.invalidURL
        }

        isDownloading = true
        defer { isDownloading = false }

        statusMessage = "Ищем в SoundCloud..."
        let cid = try await ensureClientID()
        let activeToken = await resolveActiveToken(candidate: oauthToken)
        let encodedURL = pageURL.absoluteString.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? pageURL.absoluteString
        guard let resolveURL = URL(string: withCacheBuster("https://api-v2.soundcloud.com/resolve?url=\(encodedURL)&client_id=\(cid)")) else {
            throw SoundCloudDownloadError.invalidURL
        }

        let resolveData = try await apiGet(url: resolveURL, token: activeToken)
        guard let json = try JSONSerialization.jsonObject(with: resolveData) as? [String: Any] else {
            throw SoundCloudDownloadError.trackNotStreamable
        }

        // Support pasting full SoundCloud playlist links (including private secret links /s-xxxxx!)
        if (json["kind"] as? String) == "playlist", let pid = json["id"] as? Int {
            let secret = (json["secret_token"] as? String) ?? Self.extractSecretToken(from: trimmedURL)
            statusMessage = "Загружаем все треки плейлиста..."
            let fullPL = await fetchFullPlaylistDict(
                pid: pid,
                fallbackDict: json,
                secretToken: secret,
                token: activeToken,
                cid: cid
            )
            let title = (fullPL["title"] as? String) ?? "Плейлист"
            let rawTracks = (fullPL["tracks"] as? [[String: Any]]) ?? []
            let hydrated = await hydratePlaylistTracks(rawTracks: rawTracks, cid: cid, token: activeToken)
            guard !hydrated.isEmpty else {
                throw SoundCloudDownloadError.trackNotStreamable
            }
            _ = library.upsertSoundCloudPlaylist(
                name: title,
                soundcloudPlaylistID: pid,
                secretToken: secret,
                tracks: hydrated
            )
            statusMessage = "Плейлист «\(title)» загружен (\(hydrated.count) треков)!"
            return
        }

        guard let parsed = parseTrack(from: json) else {
            throw SoundCloudDownloadError.trackNotStreamable
        }

        let saved = library.upsertSoundCloudTrack(parsed)
        statusMessage = "Скачиваем «\(saved.title)»..."
        try await downloadSingleSyncedTrack(saved, library: library)
        statusMessage = "Готово! Трек сохранён оффлайн."
    }

    // MARK: - Resilient Network & Parsing Helpers

    /// Resilient GET: tries unauthenticated (or optional OAuth), automatically falls back without OAuth on 401/403,
    /// and automatically refreshes rotated `client_id` once if needed!
    private func apiGet(url: URL, token: String?, allowClientIDRefresh: Bool = true, allowTransientRetry: Bool = true) async throws -> Data {
        var req = URLRequest(url: url)
        req.cachePolicy = .reloadIgnoringLocalAndRemoteCacheData
        req.setValue("no-cache, no-store, max-age=0", forHTTPHeaderField: "Cache-Control")
        req.setValue("no-cache", forHTTPHeaderField: "Pragma")
        if let token, !token.isEmpty {
            req.setValue("OAuth \(token)", forHTTPHeaderField: "Authorization")
        }

        let data: Data
        let resp: URLResponse
        do {
            (data, resp) = try await URLSession.shared.data(for: req)
        } catch {
            if allowTransientRetry {
                try? await Task.sleep(nanoseconds: 900_000_000)
                return try await apiGet(url: url, token: token, allowClientIDRefresh: allowClientIDRefresh, allowTransientRetry: false)
            }
            throw error
        }

        if let http = resp as? HTTPURLResponse {
            if (http.statusCode == 401 || http.statusCode == 403) && token != nil && !token!.isEmpty {
                // Expired OAuth token! Retry immediately without OAuth header
                return try await apiGet(url: url, token: nil, allowClientIDRefresh: allowClientIDRefresh, allowTransientRetry: allowTransientRetry)
            }
            if (http.statusCode == 401 || http.statusCode == 403) && allowClientIDRefresh {
                // Rotated client_id! Scrape a fresh client_id and retry once
                let oldCID = self.clientID
                self.clientID = ""
                let freshCID = try await ensureClientID()
                let updatedURLStr = url.absoluteString.replacingOccurrences(of: "client_id=\(oldCID)", with: "client_id=\(freshCID)")
                if let retryURL = URL(string: updatedURLStr) {
                    return try await apiGet(url: retryURL, token: nil, allowClientIDRefresh: false, allowTransientRetry: allowTransientRetry)
                }
            }
            if (http.statusCode == 429 || http.statusCode >= 500) && allowTransientRetry {
                try? await Task.sleep(nanoseconds: 1_000_000_000)
                return try await apiGet(url: url, token: token, allowClientIDRefresh: allowClientIDRefresh, allowTransientRetry: false)
            }
            if http.statusCode >= 400 {
                throw SoundCloudDownloadError.downloadFailed("HTTP \(http.statusCode)")
            }
        }
        return data
    }

    private func strictOAuthGet(url: URL, token: String) async throws -> Data {
        var req = URLRequest(url: url)
        req.cachePolicy = .reloadIgnoringLocalAndRemoteCacheData
        req.setValue("no-cache, no-store, max-age=0", forHTTPHeaderField: "Cache-Control")
        req.setValue("no-cache", forHTTPHeaderField: "Pragma")
        req.setValue("OAuth \(token)", forHTTPHeaderField: "Authorization")
        let (data, resp) = try await URLSession.shared.data(for: req)
        if let http = resp as? HTTPURLResponse, http.statusCode >= 400 {
            throw SoundCloudDownloadError.invalidToken
        }
        return data
    }

    private func withCacheBuster(_ urlString: String) -> String {
        let sep = urlString.contains("?") ? "&" : "?"
        let stamp = Int(Date().timeIntervalSince1970 * 1000)
        let nonce = Int.random(in: 1000...9999)
        return "\(urlString)\(sep)_nocache=\(stamp)_\(nonce)"
    }

    private func appendClientID(_ urlString: String, cid: String) -> String {
        if urlString.contains("client_id=") { return urlString }
        let sep = urlString.contains("?") ? "&" : "?"
        return "\(urlString)\(sep)client_id=\(cid)"
    }

    private nonisolated static func safeURL(from raw: String, relativeTo base: URL? = nil) -> URL? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if let direct = URL(string: trimmed, relativeTo: base)?.absoluteURL {
            return direct
        }
        if let encoded = trimmed.addingPercentEncoding(withAllowedCharacters: .urlFragmentAllowed),
           let fallback = URL(string: encoded, relativeTo: base)?.absoluteURL {
            return fallback
        }
        return nil
    }

    private nonisolated static func extractUserIDFromJWT(_ token: String) -> Int? {
        let parts = token.trimmingCharacters(in: .whitespacesAndNewlines).components(separatedBy: ".")
        guard parts.count >= 2 else { return nil }
        var base64 = parts[1]
            .replacingOccurrences(of: "-", with: "+")
            .replacingOccurrences(of: "_", with: "/")
        let rem = base64.count % 4
        if rem > 0 {
            base64 += String(repeating: "=", count: 4 - rem)
        }
        guard let payloadData = Data(base64Encoded: base64),
              let json = try? JSONSerialization.jsonObject(with: payloadData) as? [String: Any] else {
            return nil
        }
        if let sub = json["sub"] as? String {
            let digits = sub.components(separatedBy: ":").last ?? sub
            if let uid = Int(digits), uid > 0 { return uid }
        }
        return nil
    }

    private nonisolated static func isJWTExpired(_ token: String) -> Bool {
        let parts = token.trimmingCharacters(in: .whitespacesAndNewlines).components(separatedBy: ".")
        guard parts.count >= 2 else { return false }
        var base64 = parts[1]
            .replacingOccurrences(of: "-", with: "+")
            .replacingOccurrences(of: "_", with: "/")
        let rem = base64.count % 4
        if rem > 0 {
            base64 += String(repeating: "=", count: 4 - rem)
        }
        guard let payloadData = Data(base64Encoded: base64),
              let json = try? JSONSerialization.jsonObject(with: payloadData) as? [String: Any],
              let exp = (json["exp"] as? Double) ?? (json["exp"] as? Int).map(Double.init) else {
            return false
        }
        return Date().timeIntervalSince1970 >= (exp - 30)
    }

    private nonisolated static func extractSecretToken(from raw: String?) -> String? {
        guard let raw, !raw.isEmpty else { return nil }
        if let range = raw.range(of: #"s-[A-Za-z0-9]+"#, options: .regularExpression) {
            return String(raw[range])
        }
        return nil
    }

    private nonisolated static func hasOnlyEncryptedStreams(_ transcodings: [[String: Any]]) -> Bool {
        guard !transcodings.isEmpty else { return false }
        return transcodings.allSatisfy {
            let fmt = $0["format"] as? [String: Any]
            let proto = ((fmt?["protocol"] as? String) ?? "").lowercased()
            return proto.contains("encrypted")
        }
    }

    /// Ranks playable Apple AVFoundation streams, strictly excluding dead `abr_sq` (`audio/mpegurl`), `ogg/opus`, and DRM `encrypted` streams!
    private nonisolated static func rankTranscodings(_ transcodings: [[String: Any]]) -> [TranscodingCandidate] {
        var result: [TranscodingCandidate] = []

        for tr in transcodings {
            guard let url = tr["url"] as? String, !url.isEmpty else { continue }
            let preset = ((tr["preset"] as? String) ?? "").lowercased()
            let fmt = tr["format"] as? [String: Any]
            let proto = ((fmt?["protocol"] as? String) ?? "").lowercased()
            let mime = ((fmt?["mime_type"] as? String) ?? "").lowercased()

            // Exclude encrypted DRM, dead abr_sq mpegurl endpoints, and unsupported ogg/opus
            if proto.contains("encrypted") { continue }
            if mime.contains("mpegurl") || preset.hasPrefix("abr") { continue }
            if mime.contains("ogg") || mime.contains("opus") { continue }

            let isMP4 = mime.contains("audio/mp4") || preset.contains("aac")
            let isMP3 = (mime == "audio/mpeg" || mime.hasPrefix("audio/mpeg;") || preset.contains("mp3")) && !mime.contains("mpegurl")

            guard isMP4 || isMP3 else { continue }

            var score = 10
            if proto == "progressive" {
                score = 95
            } else if proto == "hls" && isMP4 {
                score = preset.contains("160") ? 100 : 85
            } else if proto == "hls" && isMP3 {
                score = 80
            }

            result.append(TranscodingCandidate(
                url: url,
                isHLS: proto == "hls",
                isMP4Container: isMP4,
                score: score
            ))
        }

        return result.sorted { $0.score > $1.score }
    }

    private func parseTrack(from json: [String: Any]) -> Track? {
        guard let scID = json["id"] as? Int,
              let title = json["title"] as? String else { return nil }
        let user = json["user"] as? [String: Any]
        let artist = (user?["username"] as? String) ?? "SoundCloud"
        let durationMs = (json["duration"] as? Double) ?? 0
        let rawArt = (json["artwork_url"] as? String) ?? (user?["avatar_url"] as? String)
        let artworkURL = rawArt?.replacingOccurrences(of: "-large", with: "-t500x500")
        let trackAuth = json["track_authorization"] as? String

        var bestURL: String?
        var drmOnly = false
        if let media = json["media"] as? [String: Any],
           let transcodings = media["transcodings"] as? [[String: Any]] {
            let ranked = Self.rankTranscodings(transcodings)
            bestURL = ranked.first?.url
            drmOnly = ranked.isEmpty && Self.hasOnlyEncryptedStreams(transcodings)
        }

        return Track(
            title: title,
            artist: artist,
            artworkURL: artworkURL,
            soundcloudID: scID,
            transcodingURL: bestURL,
            trackAuthorization: trackAuth,
            isDRMLocked: drmOnly,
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
