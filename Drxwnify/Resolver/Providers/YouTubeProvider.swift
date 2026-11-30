import Foundation

/// YouTube как источник звука. Поиск — каталог YouTube Music (клиент WEB_REMIX, фильтр «песни»),
/// поток — цепочка клиентов VISIONOS → ANDROID_VR (как на Android): прямые адреса без подписи и n-параметра.
/// Берётся AAC из MP4: Opus/WebM `AVPlayer` не играет (PLATFORMS). Для длинных выпусков — прогрессивный MP4.
final class YouTubeProvider: AudioProvider {
    let id = AudioProviderId.YOUTUBE
    let searchTimeout: TimeInterval = 8

    /// Допуск по длине для загрузок, как `ProviderGate.UPLOAD_DURATION_TOLERANCE_S`.
    static let uploadDurationTolerance = 8
    private static let filterSong = "EgWKAQIIAWoKEAkQBRAKEAMQBA%3D%3D"
    private static let webUA =
        "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/140.0.0.0 Safari/537.36"
    private static let remixVersion = "1.20260213.01.00"
    private static let vrVersion = "1.61.48"
    private static let vrUA =
        "com.google.android.apps.youtube.vr.oculus/1.61.48 (Linux; U; Android 12; en_US; Oculus Quest 3; Build/SQ3A.220605.009.A1; Cronet/132.0.6808.3)"

    struct Song {
        var videoId: String
        var title: String
        var artists: [String]
        var durationSec: Int?
        var thumbnail: String?
    }

    private struct Failure: Error, LocalizedError {
        let message: String
        var errorDescription: String? { message }
    }

    private func post(_ url: String, body: JSONObject, headers: [String: String], timeout: TimeInterval) async throws -> JSONObject {
        var request = URLRequest(url: URL(string: url)!)
        request.httpMethod = "POST"
        request.timeoutInterval = timeout
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        for (k, v) in headers { request.setValue(v, forHTTPHeaderField: k) }
        if url.contains("youtubei/v1") && YouTubeAuth.isLoggedIn {
            if request.value(forHTTPHeaderField: "Cookie") == nil, let c = YouTubeAuth.cookies {
                request.setValue(c, forHTTPHeaderField: "Cookie")
            }
            if request.value(forHTTPHeaderField: "Authorization") == nil, let a = YouTubeAuth.authorizationHeader {
                request.setValue(a, forHTTPHeaderField: "Authorization")
            }
        }
        request.httpBody = JSON.data(body)
        let r = try await HTTP.send(request)
        guard r.isSuccess, let o = JSON.object(r.data) else { throw Failure(message: "YouTube HTTP \(r.status)") }
        return o
    }

    // MARK: - Поиск песен в YouTube Music

    func searchSongs(_ text: String) async throws -> [Song] {
        let body: JSONObject = [
            "context": ["client": ["clientName": "WEB_REMIX", "clientVersion": Self.remixVersion, "hl": "en", "gl": "US"]],
            "query": text,
            "params": Self.filterSong.removingPercentEncoding ?? Self.filterSong,
        ]
        let root = try await post("https://music.youtube.com/youtubei/v1/search?prettyPrint=false", body: body, headers: [
            "User-Agent": Self.webUA, "X-YouTube-Client-Name": "67", "X-YouTube-Client-Version": Self.remixVersion,
            "Origin": "https://music.youtube.com", "Referer": "https://music.youtube.com/",
        ], timeout: 7)
        let tabs = root.obj("contents")?.obj("tabbedSearchResultsRenderer")?.objects("tabs") ?? []
        let sections = tabs.first?.obj("tabRenderer")?.obj("content")?.obj("sectionListRenderer")?.objects("contents") ?? []
        var out: [Song] = []
        for section in sections {
            for item in section.obj("musicShelfRenderer")?.objects("contents") ?? [] {
                if let s = Self.parseSong(item) { out.append(s) }
            }
        }
        return out
    }

    // MARK: - Клипы («Скачать видео с YouTube», Android `VideoClipDownloader`)

    /// Фильтр «Видео» в поиске YouTube Music.
    private static let filterVideo = "EgWKAQIQAWoKEAkQBRAKEAMQBA%3D%3D"

    struct Clip {
        var videoId: String
        var title: String
        var channel: String
        var durationSec: Int?
        /// MUSIC_VIDEO_TYPE_OMV (официальный), _UGC (пользовательский), _ATV (звук с обложкой).
        var videoType: String?
        var thumbnail: String { "https://i.ytimg.com/vi/\(videoId)/hqdefault.jpg" }
    }

    func searchClips(_ text: String) async throws -> [Clip] {
        let body: JSONObject = [
            "context": ["client": ["clientName": "WEB_REMIX", "clientVersion": Self.remixVersion, "hl": "en", "gl": "US"]],
            "query": text,
            "params": Self.filterVideo.removingPercentEncoding ?? Self.filterVideo,
        ]
        let root = try await post("https://music.youtube.com/youtubei/v1/search?prettyPrint=false", body: body, headers: [
            "User-Agent": Self.webUA, "X-YouTube-Client-Name": "67", "X-YouTube-Client-Version": Self.remixVersion,
            "Origin": "https://music.youtube.com", "Referer": "https://music.youtube.com/",
        ], timeout: 8)
        let tabs = root.obj("contents")?.obj("tabbedSearchResultsRenderer")?.objects("tabs") ?? []
        let sections = tabs.first?.obj("tabRenderer")?.obj("content")?.obj("sectionListRenderer")?.objects("contents") ?? []
        var out: [Clip] = []
        for section in sections {
            for item in section.obj("musicShelfRenderer")?.objects("contents") ?? [] {
                guard let s = Self.parseSong(item) else { continue }
                let type = Self.videoType(item)
                out.append(Clip(videoId: s.videoId, title: s.title, channel: s.artists.joined(separator: ", "), durationSec: s.durationSec, videoType: type))
            }
        }
        return out
    }

    private static func videoType(_ item: JSONObject) -> String? {
        let r = item.obj("musicResponsiveListItemRenderer")
        return r?.obj("overlay")?.obj("musicItemThumbnailOverlayRenderer")?.obj("content")?.obj("musicPlayButtonRenderer")?
            .obj("playNavigationEndpoint")?.obj("watchEndpoint")?.obj("watchEndpointMusicSupportedConfigs")?
            .obj("watchEndpointMusicConfig")?.str("musicVideoType")
    }

    struct VideoStreams {
        /// H.264 (avc1) дорожки картинки по высоте, без звука.
        var videos: [(height: Int, url: URL)]
        var audio: URL
        var userAgent: String
    }

    /// Адреса картинки (только avc1 — его понимают «Фото») и звука AAC; клиенты по очереди, как для звука.
    func videoStreams(videoId: String) async throws -> VideoStreams? {
        let visitor = await visitorData()
        for c in Self.clients {
            var ctx: JSONObject = ["clientName": c.name, "clientVersion": c.version, "hl": "en", "gl": "US"]
            if let v = c.osName { ctx["osName"] = v }
            if let v = c.osVersion { ctx["osVersion"] = v }
            if let v = c.deviceMake { ctx["deviceMake"] = v }
            if let v = c.deviceModel { ctx["deviceModel"] = v }
            if let v = c.androidSdkVersion { ctx["androidSdkVersion"] = v }
            if let v = visitor { ctx["visitorData"] = v }
            var headers = ["User-Agent": c.userAgent, "X-YouTube-Client-Name": c.id, "X-YouTube-Client-Version": c.version]
            if let v = visitor { headers["X-Goog-Visitor-Id"] = v }
            guard let root = try? await post("https://www.youtube.com/youtubei/v1/player?prettyPrint=false",
                                             body: ["context": ["client": ctx], "videoId": videoId, "contentCheckOk": true, "racyCheckOk": true],
                                             headers: headers, timeout: 10),
                  root.obj("playabilityStatus")?.str("status") == "OK", let data = root.obj("streamingData") else { continue }
            var videos: [Int: (Int, URL)] = [:]
            var audio: (Int, URL)?
            for f in data.objects("adaptiveFormats") {
                guard let mime = f.str("mimeType"), let s = f.str("url") else { continue }
                let clean = await YouTubeJsSolver.shared.transformNParamInUrl(s)
                guard let url = URL(string: clean) else { continue }
                let bitrate = f.int("bitrate") ?? 0
                if mime.hasPrefix("video/mp4") && mime.contains("avc1"), let h = f.int("height") {
                    if videos[h] == nil || bitrate > videos[h]!.0 { videos[h] = (bitrate, url) }
                } else if mime.hasPrefix("audio/mp4") {
                    if let track = f.obj("audioTrack"), track.bool("audioIsDefault") == false { continue }
                    if audio == nil || bitrate > audio!.0 { audio = (bitrate, url) }
                }
            }
            guard let a = audio, !videos.isEmpty else { continue }
            return VideoStreams(videos: videos.map { ($0.key, $0.value.1) }.sorted { $0.height > $1.height }, audio: a.1, userAgent: c.userAgent)
        }
        return nil
    }

    private static func parseDuration(_ text: String) -> Int? {
        let parts = text.split(separator: ":").map { Int($0) }
        guard parts.count >= 2, parts.count <= 3, !parts.contains(nil) else { return nil }
        var total = 0
        for p in parts { total = total * 60 + (p ?? 0) }
        return total
    }

    static func parseSong(_ item: JSONObject) -> Song? {
        guard let r = item.obj("musicResponsiveListItemRenderer") else { return nil }
        let columns = r.objects("flexColumns").map {
            $0.obj("musicResponsiveListItemFlexColumnRenderer")?.obj("text")?.objects("runs") ?? []
        }
        guard let videoId = r.obj("playlistItemData")?.str("videoId")
                ?? columns.first?.first?.obj("navigationEndpoint")?.obj("watchEndpoint")?.str("videoId"),
              let title = columns.first?.first?.str("text") else { return nil }
        var artists: [String] = []
        var duration: Int?
        for run in columns.count > 1 ? columns[1] : [] {
            let text = run.str("text") ?? ""
            let pageType = run.obj("navigationEndpoint")?.obj("browseEndpoint")?.obj("browseEndpointContextSupportedConfigs")?
                .obj("browseEndpointContextMusicConfig")?.str("pageType")
            if pageType == "MUSIC_PAGE_TYPE_ARTIST" || pageType == "MUSIC_PAGE_TYPE_USER_CHANNEL" {
                artists.append(text)
            } else if let d = parseDuration(text) {
                duration = d
            }
        }
        // У части результатов артист идёт без ссылки: тогда это первый отрезок второй колонки.
        if artists.isEmpty, columns.count > 1, let first = columns[1].first?.str("text"), parseDuration(first) == nil {
            artists = [first]
        }
        if duration == nil {
            let fixed = r.objects("fixedColumns").first?.obj("musicResponsiveListItemFixedColumnRenderer")?.obj("text")?.objects("runs").first?.str("text")
            duration = fixed.flatMap(parseDuration)
        }
        let thumbs = r.obj("thumbnail")?.obj("musicThumbnailRenderer")?.obj("thumbnail")?.objects("thumbnails") ?? []
        return Song(videoId: videoId, title: title, artists: artists, durationSec: duration, thumbnail: thumbs.last?.str("url"))
    }

    /// Трек, найденный поиском по YouTube Music: его каталожный id — `ytm_<videoId>`, звук берётся из этого же ролика.
    static let catalogPrefix = "ytm_"

    static func directVideoId(_ catalogId: String?) -> String? {
        guard let catalogId else { return nil }
        if catalogId.hasPrefix(catalogPrefix) { return String(catalogId.dropFirst(catalogPrefix.count)) }
        return YtmCatalog.isVideoId(catalogId) ? catalogId : nil
    }

    func search(_ q: AudioQuery) async throws -> ProviderMatch? {
        if let videoId = Self.directVideoId(q.catalogId) {
            if let ready = try await stream(videoId: videoId) {
                await cache.put(videoId, ready)
                return ProviderMatch(provider: id, trackId: videoId, title: q.title, artist: q.artists.joined(separator: ", "),
                                     durationMs: q.durationMs > 0 ? q.durationMs : nil, confidence: 1, thumbnailUrl: nil, qualityKbps: 128)
            }
        }
        let text = q.searchText
        if text.trimmingCharacters(in: .whitespaces).isEmpty { return nil }
        let songs = try await searchSongs(text)
        let ranked = FuzzyTrackMatch.ranked(
            artist: q.artists.joined(separator: ", "), title: q.title, durationSec: q.durationMs > 0 ? q.durationMs / 1000 : nil,
            candidates: songs.map { FuzzyTrackMatch.Candidate(id: $0.videoId, title: $0.title, artists: $0.artists, durationSec: $0.durationSec) },
            maxDurationGap: Self.uploadDurationTolerance)
        guard let chosen = ranked.first(where: { !q.excludedTrackIds.contains($0.id) }),
              let song = songs.first(where: { $0.videoId == chosen.id }) else { return nil }
        // Совпадение без потока бесполезно: без PoToken YouTube в части сетей отвечает «войдите, чтобы подтвердить, что вы не бот».
        guard let ready = try await stream(videoId: song.videoId, preferProgressive: (song.durationSec ?? 0) >= 20 * 60) else { return nil }
        await cache.put(song.videoId, ready)
        return ProviderMatch(provider: id, trackId: song.videoId, title: song.title, artist: song.artists.joined(separator: ", "),
                             durationMs: song.durationSec.map { $0 * 1000 }, confidence: min(chosen.score, 1.0),
                             thumbnailUrl: song.thumbnail, qualityKbps: 128)
    }

    /// «Версия трека»: лучшие совпадения без проверки потока (поток проверяется при выборе).
    func versions(_ q: AudioQuery, limit: Int) async throws -> [ProviderMatch] {
        let text = q.searchText
        if text.trimmingCharacters(in: .whitespaces).isEmpty { return [] }
        let songs = try await searchSongs(text)
        let ranked = FuzzyTrackMatch.ranked(
            artist: q.artists.joined(separator: ", "), title: q.title, durationSec: q.durationMs > 0 ? q.durationMs / 1000 : nil,
            candidates: songs.map { FuzzyTrackMatch.Candidate(id: $0.videoId, title: $0.title, artists: $0.artists, durationSec: $0.durationSec) },
            maxDurationGap: Self.uploadDurationTolerance)
        return ranked.prefix(limit).compactMap { chosen in
            guard let song = songs.first(where: { $0.videoId == chosen.id }) else { return nil }
            return ProviderMatch(provider: id, trackId: song.videoId, title: song.title, artist: song.artists.joined(separator: ", "),
                                 durationMs: song.durationSec.map { $0 * 1000 }, confidence: min(chosen.score, 1.0),
                                 thumbnailUrl: song.thumbnail, qualityKbps: 128)
        }
    }

    // MARK: - Поток

    func stream(_ q: AudioQuery, match: ProviderMatch) async throws -> AudioStream? {
        if let s = await cache.get(match.trackId) { return s }
        let durationMs = match.durationMs ?? q.durationMs ?? 0
        guard let s = try await stream(videoId: match.trackId, preferProgressive: durationMs >= 20 * 60 * 1000) else { return nil }
        await cache.put(match.trackId, s)
        return s
    }

    private let cache = StreamCache()

    private actor StreamCache {
        var streams: [String: AudioStream] = [:]
        func put(_ id: String, _ s: AudioStream) { streams[id] = s }
        func get(_ id: String) -> AudioStream? {
            guard let s = streams[id], s.expiresAt > Date().addingTimeInterval(60) else { return nil }
            return s
        }
    }

    /// Клиент `youtubei/v1/player` из `innertube/.../YouTubeClient.kt`.
    struct Client {
        let name: String
        let version: String
        let id: String
        let userAgent: String
        var osName: String?
        var osVersion: String?
        var deviceMake: String?
        var deviceModel: String?
        var androidSdkVersion: Int?
    }

    /// Цепочка как `YTPlayerUtils.STREAM_FALLBACK_CLIENTS` на Android: без PoToken, подписи и n-параметра.
    /// VISIONOS и ANDROID отдают файл целиком; дальше ANDROID_VR 1.65.10 (закреп yt-dlp) и старый 1.61.48.
    /// ANDROID нужен подкастам, которые WEB_REMIX/VISIONOS помечают UNPLAYABLE. TVHTML5/WEB_CREATOR требуют шифр, IOS/IPADOS — только ~1 МиБ.
    static let clients: [Client] = [
        Client(name: "WEB_REMIX", version: remixVersion, id: "67", userAgent: webUA),
        Client(name: "MWEB", version: "2.20240105.01.00", id: "65",
               userAgent: "Mozilla/5.0 (iPhone; CPU iPhone OS 17_5 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/17.5 Mobile/15E148 Safari/604.1"),
        Client(name: "VISIONOS", version: "0.1", id: "101",
               userAgent: "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.0 Safari/605.1.15",
               osName: "visionOS", osVersion: "1.3.21O771", deviceMake: "Apple", deviceModel: "RealityDevice14,1"),
        Client(name: "ANDROID_VR", version: "1.65.10", id: "28",
               userAgent: "com.google.android.apps.youtube.vr.oculus/1.65.10 (Linux; U; Android 12L; eureka-user Build/SQ3A.220605.009.A1) gzip",
               osName: "Android", osVersion: "12L", deviceMake: "Oculus", deviceModel: "Quest 3", androidSdkVersion: 32),
        Client(name: "ANDROID_VR", version: vrVersion, id: "28", userAgent: vrUA,
               osName: "Android", osVersion: "12", deviceMake: "Oculus", deviceModel: "Quest 3", androidSdkVersion: 32),
        Client(name: "ANDROID", version: "20.10.38", id: "3",
               userAgent: "com.google.android.youtube/20.10.38 (Linux; U; Android 15) gzip",
               osName: "Android", osVersion: "15", deviceMake: "Google", deviceModel: "Pixel 9", androidSdkVersion: 35),
    ]

    /// Почему YouTube не отдал звук в последний раз (для подсказки «смени сервер VPN», DL-008).
    static var lastBlock: String?

    private let visitor = VisitorData()

    /// `visitorData` из ответа YouTube Music: без него часть клиентов чаще получает «войдите, чтобы подтвердить…».
    private actor VisitorData {
        var value: String?
        var fetchedAt = Date.distantPast
        func get() -> String? { Date().timeIntervalSince(fetchedAt) < 6 * 3600 ? value : nil }
        func set(_ v: String) { value = v; fetchedAt = Date() }
    }

    private func visitorData() async -> String? {
        if let saved = YouTubeAuth.savedVisitorData, !saved.isEmpty { return saved }
        if let v = await visitor.get() { return v }
        let body: JSONObject = ["context": ["client": ["clientName": "WEB_REMIX", "clientVersion": Self.remixVersion, "hl": "en", "gl": "US"]],
                                "browseId": "FEmusic_home"]
        guard let root = try? await post("https://music.youtube.com/youtubei/v1/browse?prettyPrint=false", body: body, headers: [
            "User-Agent": Self.webUA, "X-YouTube-Client-Name": "67", "X-YouTube-Client-Version": Self.remixVersion,
            "Origin": "https://music.youtube.com", "Referer": "https://music.youtube.com/",
        ], timeout: 6), let v = root.obj("responseContext")?.str("visitorData"), !v.isEmpty else { return nil }
        await visitor.set(v)
        return v
    }

    /// Прямой адрес AAC для видео: клиенты по очереди, первый совместимый MP4 побеждает.
    /// nil — видео не играет ни одним клиентом (возраст, регион, «не бот» без VPN, только Opus).
    func stream(videoId: String, preferProgressive: Bool = false) async throws -> AudioStream? {
        let visitor = await visitorData()
        let sessionId = YouTubeAuth.savedDataSyncId ?? visitor ?? "visitor_data"
        let poToken = await YouTubePoToken.getPoToken(videoId: videoId, sessionId: sessionId)

        var reasons: [String] = []
        var audioFallback: AudioStream?
        for client in Self.clients {
            do {
                if let s = try await stream(videoId: videoId, client: client, visitorData: visitor, poToken: poToken) {
                    if s.mimeType == "video/mp4" {
                        Self.lastBlock = nil
                        return s
                    }
                    if !preferProgressive {
                        Self.lastBlock = nil
                        return s
                    }
                    audioFallback = s
                } else {
                    reasons.append("\(client.name) \(client.version): no AAC")
                }
            } catch {
                reasons.append("\(client.name) \(client.version): \(error.localizedDescription)")
            }
        }
        if let audioFallback {
            Self.lastBlock = nil
            return audioFallback
        }
        Self.lastBlock = reasons.joined(separator: "; ")
        return nil
    }

    private func stream(videoId: String, client c: Client, visitorData: String?, poToken: PoTokenResult?) async throws -> AudioStream? {
        var ctx: JSONObject = ["clientName": c.name, "clientVersion": c.version, "hl": "en", "gl": "US"]
        if let v = c.osName { ctx["osName"] = v }
        if let v = c.osVersion { ctx["osVersion"] = v }
        if let v = c.deviceMake { ctx["deviceMake"] = v }
        if let v = c.deviceModel { ctx["deviceModel"] = v }
        if let v = c.androidSdkVersion { ctx["androidSdkVersion"] = v }
        if let v = visitorData { ctx["visitorData"] = v }
        var body: JSONObject = [
            "context": ["client": ctx],
            "videoId": videoId, "contentCheckOk": true, "racyCheckOk": true,
        ]
        if c.name != "ANDROID", let pot = poToken?.playerRequestPoToken, !pot.isEmpty {
            body["serviceIntegrityDimensions"] = ["poToken": pot]
        }
        var headers = ["User-Agent": c.userAgent, "X-YouTube-Client-Name": c.id, "X-YouTube-Client-Version": c.version]
        if let v = visitorData { headers["X-Goog-Visitor-Id"] = v }
        let root = try await post("https://www.youtube.com/youtubei/v1/player?prettyPrint=false", body: body, headers: headers, timeout: 8)
        let status = root.obj("playabilityStatus")?.str("status") ?? "?"
        guard status == "OK", let data = root.obj("streamingData") else {
            throw Failure(message: status)
        }
        let videoDurationMs = (root.obj("videoDetails")?.int("lengthSeconds") ?? 0) * 1000
        var best: (JSONObject, Int, URL, Bool)?
        for f in data.objects("adaptiveFormats") + data.objects("formats") {
            guard let mime = f.str("mimeType") else { continue }
            let durationMs = f.int("approxDurationMs") ?? videoDurationMs
            let progressive = Self.prefersProgressiveMP4(mimeType: mime, durationMs: durationMs)
            guard mime.hasPrefix("audio/mp4") || progressive else { continue }
            // Дорожки дубляжа пропускаем: нужна оригинальная.
            if let track = f.obj("audioTrack"), track.bool("audioIsDefault") == false { continue }
            let bitrate = f.int("bitrate") ?? 0

            var streamUrl: URL?
            if let s = f.str("url"), !s.isEmpty {
                let transformed = c.name == "ANDROID" ? s : await YouTubeJsSolver.shared.transformNParamInUrl(s)
                streamUrl = URL(string: transformed)
            } else if let cipher = f.str("signatureCipher") ?? f.str("cipher") {
                streamUrl = try? await YouTubeJsSolver.shared.deobfuscateStreamUrl(cipher)
            }

            guard var finalUrl = streamUrl else { continue }
            if c.name != "ANDROID", let pot = poToken?.streamingDataPoToken, !pot.isEmpty {
                let urlStr = finalUrl.absoluteString
                if !urlStr.contains("&pot=") && !urlStr.contains("?pot=") {
                    let sep = urlStr.contains("?") ? "&" : "?"
                    if let withPot = URL(string: urlStr + sep + "pot=\(pot)") {
                        finalUrl = withPot
                    }
                }
            }

            if best == nil || (progressive && !best!.3) || (progressive == best!.3 && bitrate > best!.1) {
                best = (f, bitrate, finalUrl, progressive)
            }
        }
        guard let (_, bitrate, resolvedUrl, progressive) = best else { return nil }
        let ttl = Double(data.int("expiresInSeconds") ?? 21600)
        return AudioStream(url: resolvedUrl, mimeType: progressive ? "video/mp4" : "audio/mp4", codecs: "mp4a.40.2", bitrate: bitrate,
                           expiresAt: Date().addingTimeInterval(max(600, ttl - 600)), headers: ["User-Agent": c.userAgent])
    }

    static func prefersProgressiveMP4(mimeType: String, durationMs: Int) -> Bool {
        durationMs >= 20 * 60 * 1000 && mimeType.hasPrefix("video/mp4") && mimeType.contains("mp4a.")
    }
}
