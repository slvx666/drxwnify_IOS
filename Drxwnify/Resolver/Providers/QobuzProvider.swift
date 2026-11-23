import Foundation

/// Qobuz Hi-Res / Lossless Audio Provider & Backend Resolver (Android `QobuzAudioProvider.kt` + `QobuzFallbackProvider.kt`).
/// Поддерживает стриминг FLAC (16/24-бит до 192 кГц) и MP3 320 с комьюнити-бэкендов (Squid, Monokenny, TrypT, Jumo).
final class QobuzProvider: AudioProvider {
    let id = AudioProviderId.QOBUZ
    let searchTimeout: TimeInterval = 9.0

    enum Backend: String, CaseIterable, Codable {
        case monokenny = "MONOKENNY"
        case jumo = "JUMO"
        case squid = "SQUID"
        case trypt = "TRYPT"
    }

    struct Quality {
        static let mp3_320 = 5
        static let cd_lossless = 6
        static let hires_96 = 7
        static let hires_192 = 27
    }

    struct Config {
        var backend: Backend
        var countryCode: String
        var qualityCode: Int
        var squidBase: String
        var kennyBase: String
        var tryptBase: String
        var jumoBase: String
    }

    private let settings: TypedStore
    private let state = State()

    private actor State {
        var recentStreams: [String: (stream: AudioStream, expires: Date)] = [:]
        var hostCooldowns: [String: Date] = [:]

        func cacheStream(_ trackId: String, stream: AudioStream) {
            recentStreams[trackId] = (stream, Date().addingTimeInterval(5 * 60))
            if recentStreams.count > 100 {
                let now = Date()
                recentStreams = recentStreams.filter { $0.value.expires > now }
            }
        }

        func cachedStream(_ trackId: String) -> AudioStream? {
            guard let entry = recentStreams[trackId], entry.expires > Date() else { return nil }
            return entry.stream
        }

        func isHostCoolingDown(_ host: String) -> Bool {
            guard let until = hostCooldowns[host] else { return false }
            return Date() < until
        }

        func markHostDown(_ host: String, duration: TimeInterval = 120) {
            hostCooldowns[host] = Date().addingTimeInterval(duration)
        }
    }

    init(settings: TypedStore) {
        self.settings = settings
    }

    func isReady() -> Bool {
        settings.get(PK.enableQobuz) ?? settings.get(PK.spotifyQobuzFallback) ?? false
    }

    private func currentConfig() -> Config {
        let bStr = settings.get(PK.qobuzBackend) ?? "MONOKENNY"
        let backend = Backend(rawValue: bStr.uppercased()) ?? .monokenny
        let country = (settings.get(PK.qobuzCountry) ?? "US").trimmingCharacters(in: .whitespaces).uppercased()
        let qStr = settings.get(PK.qobuzAudioQuality) ?? "HI_RES"
        let qualityCode: Int
        switch qStr.uppercased() {
        case "MP3": qualityCode = Quality.mp3_320
        case "CD", "LOSSLESS": qualityCode = Quality.cd_lossless
        default: qualityCode = Quality.hires_192
        }

        let squid = (settings.get(PK.qobuzSquidEndpoint) ?? "").trimmingCharacters(in: .whitespaces)
        let kenny = (settings.get(PK.qobuzKennyEndpoint) ?? "").trimmingCharacters(in: .whitespaces)
        let trypt = (settings.get(PK.qobuzTryptEndpoint) ?? "").trimmingCharacters(in: .whitespaces)
        let jumo = (settings.get(PK.qobuzJumoEndpoint) ?? "").trimmingCharacters(in: .whitespaces)

        return Config(
            backend: backend,
            countryCode: country.count == 2 ? country : "US",
            qualityCode: qualityCode,
            squidBase: squid.isEmpty ? "https://qobuz.squid.wtf" : squid,
            kennyBase: kenny.isEmpty ? "https://qobuz.kennyy.com.br" : kenny,
            tryptBase: trypt.isEmpty ? "https://trypt-hifi-dl-456461932686.us-west1.run.app" : trypt,
            jumoBase: jumo.isEmpty ? "https://jumo-dl.pages.dev" : jumo
        )
    }

    // MARK: - Search

    func search(_ query: AudioQuery) async throws -> ProviderMatch? {
        let list = try await versions(query, limit: 1)
        return list.first
    }

    func versions(_ query: AudioQuery, limit: Int) async throws -> [ProviderMatch] {
        guard isReady() else { return [] }

        // Проверяем ручной оверрайд трека
        if let cid = query.catalogId,
           let override = QobuzMatchOverrides.shared.get(for: cid) ?? QobuzMatchOverrides.shared.get(for: query.cacheKey) {
            return [
                ProviderMatch(
                    provider: id,
                    trackId: override.qobuzTrackId,
                    title: override.label,
                    artist: query.primaryArtist,
                    durationMs: query.durationMs > 0 ? query.durationMs : nil,
                    confidence: 1.0,
                    thumbnailUrl: nil,
                    qualityKbps: override.hires ? 1411 : 320
                )
            ]
        }

        let cfg = currentConfig()
        let items = await searchAcrossBackends(query: query, config: cfg)
        if items.isEmpty { return [] }

        // ISRC точное совпадение
        if let isrc = query.isrc, !isrc.isEmpty {
            if let exact = items.first(where: { ($0.isrc ?? "").caseInsensitiveCompare(isrc) == .orderedSame }),
               !query.excludedTrackIds.contains(exact.trackId) {
                return [exact.toMatch(provider: id, confidence: 1.0)]
            }
        }

        // Fuzzy match
        let targetSec = query.durationMs > 0 ? query.durationMs / 1000 : nil
        let ranked = FuzzyTrackMatch.ranked(
            artist: query.primaryArtist,
            title: query.title,
            durationSec: targetSec,
            candidates: items.map { item in
                FuzzyTrackMatch.Candidate(
                    id: item.trackId,
                    title: item.title,
                    artists: [item.artist],
                    durationSec: item.durationSec
                )
            },
            maxDurationGap: 8
        )

        var result: [ProviderMatch] = []
        for choice in ranked where !query.excludedTrackIds.contains(choice.id) {
            if let item = items.first(where: { $0.trackId == choice.id }) {
                result.append(item.toMatch(provider: id, confidence: min(choice.score, 0.98)))
                if result.count >= limit { break }
            }
        }
        return result
    }

    private struct RawTrackItem {
        let trackId: String
        let title: String
        let artist: String
        let durationSec: Int
        let hires: Bool
        let isrc: String?

        func toMatch(provider: AudioProviderId, confidence: Double) -> ProviderMatch {
            ProviderMatch(
                provider: provider,
                trackId: trackId,
                title: title,
                artist: artist,
                durationMs: durationSec > 0 ? durationSec * 1000 : nil,
                confidence: confidence,
                thumbnailUrl: nil,
                qualityKbps: hires ? 1411 : 320
            )
        }
    }

    private func searchAcrossBackends(query: AudioQuery, config: Config) async -> [RawTrackItem] {
        let term = query.searchText
        guard !term.isEmpty else { return [] }

        // Приоритет бэкенда из настроек
        let backends: [Backend] = [config.backend] + Backend.allCases.filter { $0 != config.backend }
        for b in backends {
            let base = baseUrl(for: b, config: config)
            if await state.isHostCoolingDown(base) { continue }
            if let items = await searchBackend(backend: b, baseUrl: base, term: term, countryCode: config.countryCode), !items.isEmpty {
                return items
            }
        }
        return []
    }

    private func baseUrl(for backend: Backend, config: Config) -> String {
        switch backend {
        case .monokenny: return config.kennyBase
        case .jumo: return config.jumoBase
        case .squid: return config.squidBase
        case .trypt: return config.tryptBase
        }
    }

    private func searchBackend(backend: Backend, baseUrl: String, term: String, countryCode: String) async -> [RawTrackItem]? {
        guard let encoded = term.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) else { return nil }
        let urlStr: String
        if backend == .jumo {
            urlStr = "\(baseUrl)/search?query=\(encoded)&offset=0&limit=25&region=\(countryCode)"
        } else {
            urlStr = "\(baseUrl)/api/get-music?q=\(encoded)&offset=0"
        }
        guard let url = URL(string: urlStr) else { return nil }

        var req = URLRequest(url: url)
        req.timeoutInterval = 7.0
        req.setValue("application/json", forHTTPHeaderField: "Accept")
        req.setValue("Mozilla/5.0 (iPhone; CPU iPhone OS 16_0 like Mac OS X) AppleWebKit/605.1.15", forHTTPHeaderField: "User-Agent")
        if backend == .squid || backend == .trypt {
            req.setValue(countryCode, forHTTPHeaderField: "Token-Country")
        }

        do {
            let res = try await HTTP.send(req)
            guard res.isSuccess else {
                if res.status >= 500 { await state.markHostDown(baseUrl) }
                return nil
            }
            guard let json = JSON.object(res.data) else { return nil }
            if backend == .jumo {
                return parseJumoTracks(json)
            } else {
                guard json.bool("success") ?? false else { return nil }
                guard let dataObj = json.obj("data"),
                      let tracksObj = dataObj.obj("tracks"),
                      let itemsArr = tracksObj.arr("items") as? [JSONObject] else { return nil }
                return parseApiMusicItems(itemsArr)
            }
        } catch {
            await state.markHostDown(baseUrl)
            return nil
        }
    }

    private func parseApiMusicItems(_ items: [JSONObject]) -> [RawTrackItem] {
        var out: [RawTrackItem] = []
        for item in items {
            guard let idNum = item["id"], let title = item.str("title") else { continue }
            let trackId = "\(idNum)"
            let artist = item.obj("performer")?.str("name")
                ?? item.obj("artist")?.str("name")
                ?? ""
            let dur = item.int("duration") ?? 0
            let hires = item.bool("hires") ?? false || (item.int("maximum_bit_depth") ?? 0) > 16
            let isrc = item.str("isrc")
            out.append(RawTrackItem(trackId: trackId, title: title, artist: artist, durationSec: dur, hires: hires, isrc: isrc))
        }
        return out
    }

    private func parseJumoTracks(_ root: JSONObject) -> [RawTrackItem] {
        guard let items = root.arr("tracks") as? [JSONObject] ?? root.arr("data") as? [JSONObject] else { return [] }
        var out: [RawTrackItem] = []
        for item in items {
            guard let idNum = item["id"], let title = item.str("title") else { continue }
            let trackId = "\(idNum)"
            let artist = item.str("artist") ?? item.obj("artist")?.str("name") ?? ""
            let dur = item.int("duration") ?? 0
            let hires = item.bool("hires") ?? false
            let isrc = item.str("isrc")
            out.append(RawTrackItem(trackId: trackId, title: title, artist: artist, durationSec: dur, hires: hires, isrc: isrc))
        }
        return out
    }

    // MARK: - Streaming

    func stream(_ query: AudioQuery, match: ProviderMatch) async throws -> AudioStream? {
        if let cached = await state.cachedStream(match.trackId) {
            return cached
        }

        let cfg = currentConfig()
        let cleanId = match.trackId.replacingOccurrences(of: "qobuz:track:", with: "")
        let backends: [Backend] = [cfg.backend] + Backend.allCases.filter { $0 != cfg.backend }

        for b in backends {
            let base = baseUrl(for: b, config: cfg)
            if await state.isHostCoolingDown(base) { continue }
            if let stream = await fetchStream(backend: b, baseUrl: base, trackId: cleanId, config: cfg) {
                await state.cacheStream(match.trackId, stream: stream)
                return stream
            }
        }
        return nil
    }

    private func fetchStream(backend: Backend, baseUrl: String, trackId: String, config: Config) async -> AudioStream? {
        guard let encId = trackId.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) else { return nil }
        let urlStr: String
        if backend == .jumo {
            urlStr = "\(baseUrl)/track?id=\(encId)&quality=\(config.qualityCode)&region=\(config.countryCode)"
        } else {
            urlStr = "\(baseUrl)/api/download-music?track_id=\(encId)&quality=\(config.qualityCode)"
        }
        guard let url = URL(string: urlStr) else { return nil }

        var req = URLRequest(url: url)
        req.timeoutInterval = 8.0
        req.setValue("application/json", forHTTPHeaderField: "Accept")
        req.setValue(baseUrl, forHTTPHeaderField: "Origin")
        req.setValue("\(baseUrl)/", forHTTPHeaderField: "Referer")
        req.setValue("Mozilla/5.0 (iPhone; CPU iPhone OS 16_0 like Mac OS X) AppleWebKit/605.1.15", forHTTPHeaderField: "User-Agent")
        if backend == .squid || backend == .trypt {
            req.setValue(config.countryCode, forHTTPHeaderField: "Token-Country")
        }

        do {
            let res = try await HTTP.send(req)
            guard res.isSuccess else {
                if res.status >= 500 { await state.markHostDown(baseUrl) }
                return nil
            }
            guard let json = JSON.object(res.data) else { return nil }
            let directUrlStr: String?
            let bitDepth: Int
            let sampleRate: Int

            if backend == .jumo {
                directUrlStr = json.str("url") ?? json.obj("data")?.str("url")
                bitDepth = json.int("bit_depth") ?? 16
                sampleRate = json.int("sample_rate") ?? 44100
            } else {
                guard json.bool("success") ?? false, let data = json.obj("data") else { return nil }
                directUrlStr = data.str("url")
                bitDepth = data.int("bit_depth") ?? 16
                let srKhz = data.double("sampling_rate") ?? 44.1
                sampleRate = Int(srKhz * 1000)
            }

            guard let directStr = directUrlStr, let directUrl = URL(string: directStr) else { return nil }
            let isFlac = config.qualityCode != Quality.mp3_320
            let mime = isFlac ? "audio/flac" : "audio/mpeg"
            let codecs = isFlac ? "flac" : "mp3"
            let bitrate = isFlac ? (bitDepth > 16 ? 2304000 : 1411000) : 320000

            return AudioStream(
                url: directUrl,
                mimeType: mime,
                codecs: codecs,
                bitrate: bitrate,
                expiresAt: Date().addingTimeInterval(5 * 60)
            )
        } catch {
            await state.markHostDown(baseUrl)
            return nil
        }
    }
}

// MARK: - Qobuz Match Overrides (Android `QobuzMatchOverride.kt`)

struct QobuzMatchOverride: Codable {
    let qobuzTrackId: String
    let label: String
    let hires: Bool
    let bitDepth: Int?
    let samplingRateKhz: Double?
}

final class QobuzMatchOverrides {
    static let shared = QobuzMatchOverrides()
    private let key = "qobuzMatchOverrides"
    private var cache: [String: QobuzMatchOverride] = [:]

    private init() {
        if let raw = UserDefaults.standard.string(forKey: key),
           let data = raw.data(using: .utf8),
           let map = try? JSONDecoder().decode([String: QobuzMatchOverride].self, from: data) {
            cache = map
        }
    }

    func get(for mediaId: String) -> QobuzMatchOverride? {
        cache[mediaId]
    }

    func set(_ override: QobuzMatchOverride, for mediaId: String) {
        cache[mediaId] = override
        if let data = try? JSONEncoder().encode(cache), let str = String(data: data, encoding: .utf8) {
            UserDefaults.standard.set(str, forKey: key)
        }
    }
}

// MARK: - Qobuz Backend Health Checker (Android `QobuzBackendHealthChecker.kt`)

enum QobuzBackendHealthChecker {
    enum Status: String { case online, reachable, offline }

    struct Target {
        let backend: QobuzProvider.Backend
        let name: String
        let endpoint: String
        let country: String?
    }

    struct Result {
        let target: Target
        let status: Status
        let latencyMs: Int?
        let message: String
    }

    static var targets: [Target] {
        [
            Target(backend: .trypt, name: "TrypT HiFi", endpoint: "https://trypt-hifi-dl-456461932686.us-west1.run.app/api/get-music?q=test&offset=0", country: "US"),
            Target(backend: .jumo, name: "Jumo", endpoint: "https://jumo-dl.pages.dev/", country: nil),
            Target(backend: .monokenny, name: "Monokenny", endpoint: "https://qobuz.kennyy.com.br/api/get-music?q=test&offset=0", country: nil),
            Target(backend: .squid, name: "Squid", endpoint: "https://qobuz.squid.wtf/api/get-music?q=test&offset=0", country: "US"),
        ]
    }

    static func checkAll() async -> [Result] {
        await withTaskGroup(of: Result.self) { group in
            for target in targets {
                group.addTask { await check(target) }
            }
            var results: [Result] = []
            for await r in group { results.append(r) }
            return results
        }
    }

    static func check(_ target: Target) async -> Result {
        guard let url = URL(string: target.endpoint) else {
            return Result(target: target, status: .offline, latencyMs: nil, message: "Invalid URL")
        }
        var req = URLRequest(url: url)
        req.timeoutInterval = 6.0
        req.setValue("application/json,text/html,*/*", forHTTPHeaderField: "Accept")
        if let country = target.country {
            req.setValue(country, forHTTPHeaderField: "Token-Country")
        }
        let start = DispatchTime.now()
        do {
            let res = try await HTTP.send(req)
            let end = DispatchTime.now()
            let ms = Int((end.uptimeNanoseconds - start.uptimeNanoseconds) / 1_000_000)
            let status: Status = res.isSuccess ? .online : (res.status == 403 || res.status == 429 ? .reachable : .offline)
            return Result(target: target, status: status, latencyMs: ms, message: "HTTP \(res.status)")
        } catch {
            return Result(target: target, status: .offline, latencyMs: nil, message: error.localizedDescription)
        }
    }
}
