import Foundation
import CryptoKit

/// Soulseek P2P Audio Provider (Android `SoulseekAudioProvider.kt`).
/// Поиск и загрузка аудиофайлов (.flac, .mp3, .m4a) напрямую у пользователей сети Soulseek.
final class SoulseekProvider: AudioProvider {
    let id = AudioProviderId.SOULSEEK
    let searchTimeout: TimeInterval = 12.0

    private static let playableExtensions = Set(["mp3", "flac", "m4a", "ogg", "opus"])
    private static let cacheLimitBytes: Int64 = 300 * 1024 * 1024

    private let settings: TypedStore
    private lazy var client: SoulseekClient = {
        SoulseekClient { [weak self] in
            guard let self = self else { return nil }
            let user = (self.settings.get(PK.soulseekUsername) ?? "").trimmingCharacters(in: .whitespaces)
            let pass = (self.settings.get(PK.soulseekPassword) ?? "").trimmingCharacters(in: .whitespaces)
            guard !user.isEmpty, !pass.isEmpty else { return nil }
            return (user, pass)
        }
    }()

    private struct Pick {
        let username: String
        let filename: String
        let size: UInt64
        let ext: String
        let bitrate: Int?
        let durationSec: Int?
    }

    private let state = State()

    private actor State {
        var picks: [String: Pick] = [:]

        func remember(_ key: String, pick: Pick) {
            picks[key] = pick
            if picks.count > 200 {
                picks.removeAll()
            }
        }

        func pick(for key: String) -> Pick? {
            picks[key]
        }
    }

    init(settings: TypedStore) {
        self.settings = settings
    }

    func isReady() -> Bool {
        guard settings.get(PK.audioSourceSoulseek) ?? false else { return false }
        let user = (settings.get(PK.soulseekUsername) ?? "").trimmingCharacters(in: .whitespaces)
        let pass = (settings.get(PK.soulseekPassword) ?? "").trimmingCharacters(in: .whitespaces)
        guard !user.isEmpty, !pass.isEmpty else { return false }
        // Wi-Fi check
        if settings.get(PK.soulseekWifiOnly) ?? false {
            // Если включён режим "только Wi-Fi", разрешаем при активном Wi-Fi или VPN
            if !AudioDiagnostics.isVpnActive() && AudioDiagnostics.isCellular {
                return false
            }
        }
        return true
    }

    // MARK: - Search

    func search(_ query: AudioQuery) async throws -> ProviderMatch? {
        let matches = try await versions(query, limit: 1)
        return matches.first
    }

    func versions(_ query: AudioQuery, limit: Int) async throws -> [ProviderMatch] {
        guard isReady() else { return [] }

        // Очищаем поисковый запрос: Soulseek ищет подстроки буквально
        let coreTitle = query.title.components(separatedBy: " - ").first ?? query.title
        var cleanTerm = "\(query.primaryArtist) \(coreTitle)"
            .replacingOccurrences(of: "[^\\p{L}\\p{N} ]+", with: " ", options: .regularExpression)
            .replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespaces)
        if cleanTerm.isEmpty { cleanTerm = query.searchText }
        guard !cleanTerm.isEmpty else { return [] }

        let responses: [SlskProtocol.SearchResponse]
        do {
            responses = try await client.search(query: cleanTerm, windowSeconds: 6.0)
        } catch {
            AudioDiagnostics.shared.log("SOULSEEK", "Search '\(cleanTerm)' failed: \(error.localizedDescription)")
            return []
        }
        if responses.isEmpty { return [] }

        var candidatesList: [(pick: Pick, score: Double)] = []
        for resp in responses {
            for f in resp.files {
                let ext = f.extensionName
                guard Self.playableExtensions.contains(ext) else { continue }
                let pick = Pick(
                    username: resp.username,
                    filename: f.filename,
                    size: f.size,
                    ext: ext,
                    bitrate: f.bitrate,
                    durationSec: f.durationSec
                )

                // Оценка файла: свободный слот + короткая очередь + качество
                var bonus = resp.freeSlot ? 60.0 : 0.0
                bonus -= Double(min(resp.queueLength, 50)) * 2.0
                if ext == "flac" { bonus += 45.0 }
                else if (f.bitrate ?? 0) >= 300 { bonus += 30.0 }
                else if (f.bitrate ?? 0) >= 256 { bonus += 20.0 }
                else if let b = f.bitrate, b < 192 { bonus -= 40.0 }

                candidatesList.append((pick, bonus))
            }
        }
        if candidatesList.isEmpty { return [] }

        let targetSec = query.durationMs > 0 ? query.durationMs / 1000 : nil
        let fuzzyCandidates = candidatesList.map { item in
            let segs = item.pick.filename.components(separatedBy: CharacterSet(charactersIn: "\\/")).filter { !$0.isEmpty }
            let name = (segs.last ?? item.pick.filename)
            let baseTitle = (name as NSString).deletingPathExtension
            let folderArtist = segs.dropLast().suffix(2).joined(separator: " ")
            let k = makeKey(item.pick)
            return FuzzyTrackMatch.Candidate(id: k, title: baseTitle, artists: [folderArtist], durationSec: item.pick.durationSec)
        }

        let ranked = FuzzyTrackMatch.ranked(
            artist: query.primaryArtist,
            title: query.title,
            durationSec: targetSec,
            candidates: fuzzyCandidates,
            maxDurationGap: 15
        )
        let byKey = Dictionary(candidatesList.map { (makeKey($0.pick), $0) }, uniquingKeysWith: { first, _ in first })
        let choices = ranked.sorted {
            let left = $0.score * 100 + (byKey[$0.id]?.score ?? 0)
            let right = $1.score * 100 + (byKey[$1.id]?.score ?? 0)
            return left > right
        }

        var out: [ProviderMatch] = []
        for choice in choices where !query.excludedTrackIds.contains(choice.id) {
            guard let item = byKey[choice.id] else { continue }
            await state.remember(choice.id, pick: item.pick)

            let segs = item.pick.filename.components(separatedBy: CharacterSet(charactersIn: "\\/")).filter { !$0.isEmpty }
            let displayTitle = (segs.last ?? item.pick.filename)
            let kbps = item.pick.ext == "flac" ? 1411 : (item.pick.bitrate ?? 320)

            out.append(ProviderMatch(
                provider: id,
                trackId: choice.id,
                title: displayTitle,
                artist: item.pick.username,
                durationMs: item.pick.durationSec.map { $0 * 1000 },
                confidence: min(choice.score, 0.95),
                thumbnailUrl: nil,
                qualityKbps: kbps
            ))
            if out.count >= limit { break }
        }
        return out
    }

    func searchFree(_ text: String, limit: Int) async throws -> [ProviderMatch] {
        let query = text.replacingOccurrences(of: "[^\\p{L}\\p{N} ]+", with: " ", options: .regularExpression)
            .replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespaces)
        guard isReady(), !query.isEmpty else { return [] }
        let responses = try await client.search(query: query, windowSeconds: 6.0)
        var candidates: [(pick: Pick, response: SlskProtocol.SearchResponse)] = []
        for response in responses {
            for file in response.files where Self.playableExtensions.contains(file.extensionName) {
                let pick = Pick(username: response.username, filename: file.filename, size: file.size,
                                ext: file.extensionName, bitrate: file.bitrate, durationSec: file.durationSec)
                candidates.append((pick, response))
            }
        }
        candidates.sort { left, right in
            func score(_ item: (pick: Pick, response: SlskProtocol.SearchResponse)) -> Int {
                var value = (item.response.freeSlot ? 1000 : 0) - min(Int(item.response.queueLength), 50) * 10
                value += item.pick.ext == "flac" ? 300 : min(Int(item.pick.bitrate ?? 0), 320)
                return value
            }
            return score(left) > score(right)
        }
        var seen = Set<String>()
        var out: [ProviderMatch] = []
        for item in candidates {
            let segments = item.pick.filename.components(separatedBy: CharacterSet(charactersIn: "\\/")).filter { !$0.isEmpty }
            let filename = segments.last ?? item.pick.filename
            guard seen.insert(filename.lowercased()).inserted else { continue }
            let key = makeKey(item.pick)
            await state.remember(key, pick: item.pick)
            out.append(ProviderMatch(provider: id, trackId: key,
                                     title: (filename as NSString).deletingPathExtension,
                                     artist: segments.dropLast().last ?? item.pick.username,
                                     durationMs: item.pick.durationSec.map { $0 * 1000 }, confidence: 0,
                                     thumbnailUrl: nil, qualityKbps: item.pick.ext == "flac" ? 1411 : item.pick.bitrate))
            if out.count >= limit { break }
        }
        return out
    }

    // MARK: - Streaming / Downloading

    func stream(_ query: AudioQuery, match: ProviderMatch) async throws -> AudioStream? {
        var pick = await state.pick(for: match.trackId)
        if pick == nil {
            pick = decodeKey(match.trackId)
        }
        guard let p = pick else { return nil }

        let cacheDir = try getCacheDir()
        let fileHash = sha1(match.trackId)
        let targetFile = cacheDir.appendingPathComponent("\(fileHash).\(p.ext)")

        AudioDiagnostics.shared.log("SOULSEEK", "Downloading '\(p.filename)' from \(p.username)")
        guard let localUrl = await client.download(username: p.username, filename: p.filename, target: targetFile, timeoutSeconds: 180.0) else {
            AudioDiagnostics.shared.log("SOULSEEK", "Download failed from \(p.username)")
            return nil
        }

        trimCache(cacheDir: cacheDir)

        let mime: String
        let codecs: String
        switch p.ext {
        case "flac":
            mime = "audio/flac"
            codecs = "flac"
        case "m4a", "mp4":
            mime = "audio/mp4"
            codecs = "mp4a.40.2"
        case "ogg", "opus":
            mime = "audio/ogg"
            codecs = "opus"
        default:
            mime = "audio/mpeg"
            codecs = "mp3"
        }

        let attr = try? FileManager.default.attributesOfItem(atPath: localUrl.path)
        let fileSize = (attr?[.size] as? NSNumber)?.intValue ?? 0
        let dur = (p.durationSec ?? 0) > 0 ? p.durationSec! : max(1, query.durationMs / 1000)
        let bitrate = (p.bitrate ?? 0) > 0 ? p.bitrate! * 1000 : (fileSize * 8 / max(1, dur))

        return AudioStream(
            url: localUrl,
            mimeType: mime,
            codecs: codecs,
            bitrate: bitrate,
            expiresAt: Date.distantFuture
        )
    }

    private func getCacheDir() throws -> URL {
        let caches = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0].appendingPathComponent("soulseek", isDirectory: true)
        try FileManager.default.createDirectory(at: caches, withIntermediateDirectories: true)
        return caches
    }

    private func trimCache(cacheDir: URL) {
        guard let files = try? FileManager.default.contentsOfDirectory(at: cacheDir, includingPropertiesForKeys: [.fileSizeKey, .contentModificationDateKey], options: .skipsHiddenFiles) else { return }
        var total: Int64 = 0
        var items: [(url: URL, size: Int64, date: Date)] = []
        for f in files where !f.lastPathComponent.hasSuffix(".part") {
            let res = try? f.resourceValues(forKeys: [.fileSizeKey, .contentModificationDateKey])
            let sz = Int64(res?.fileSize ?? 0)
            let dt = res?.contentModificationDate ?? Date.distantPast
            total += sz
            items.append((f, sz, dt))
        }

        if total > Self.cacheLimitBytes {
            items.sort { $0.date < $1.date }
            for item in items {
                if total <= Self.cacheLimitBytes { break }
                try? FileManager.default.removeItem(at: item.url)
                total -= item.size
            }
        }
    }

    private func makeKey(_ p: Pick) -> String {
        "\(p.username)\u{1F}\(p.size)\u{1F}\(p.filename)"
    }

    private func decodeKey(_ key: String) -> Pick? {
        let parts = key.components(separatedBy: "\u{1F}")
        guard parts.count == 3, let size = UInt64(parts[1]) else { return nil }
        let ext = (parts[2] as NSString).pathExtension.lowercased()
        return Pick(username: parts[0], filename: parts[2], size: size, ext: ext.isEmpty ? "mp3" : ext, bitrate: nil, durationSec: nil)
    }

    private func sha1(_ s: String) -> String {
        let digest = Insecure.SHA1.hash(data: Data(s.utf8))
        return digest.map { String(format: "%02x", $0) }.joined()
    }
}
