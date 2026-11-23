import Foundation
import CommonCrypto

/// Клиент SponsorBlock — полный перенос `playback/SponsorBlockManager.kt`.
final class SponsorBlockManager {
    static let shared = SponsorBlockManager()

    static let allCategories: [String] = [
        "sponsor",
        "selfpromo",
        "interaction",
        "intro",
        "outro",
        "preview",
        "music_offtopic",
        "filler",
    ]

    static let defaultCategories = "music_offtopic"

    struct Segment: Equatable {
        let category: String
        let startSeconds: Double
        let endSeconds: Double
        let actionType: String

        var startMs: Int { Int(startSeconds * 1000) }
        var endMs: Int { Int(endSeconds * 1000) }
    }

    private struct CacheEntry {
        let segments: [Segment]
        let fetchedAt: Date
    }

    private let baseURL = "https://sponsor.ajay.app"
    private let cacheTTL: TimeInterval = 30 * 60
    private let lock = NSLock()
    private var cache: [String: CacheEntry] = [:]

    private init() {}

    static func activeCategories(settings: TypedStore) -> Set<String> {
        let raw = settings.get(PK.sponsorBlockCategories) ?? defaultCategories
        let parts = raw.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        return Set(parts)
    }

    static func setActiveCategories(_ categories: Set<String>, settings: TypedStore) {
        let ordered = allCategories.filter { categories.contains($0) }
        settings.set(PK.sponsorBlockCategories, ordered.joined(separator: ","))
    }

    static func localizationKey(for category: String) -> String {
        "sponsorblock_category_" + category
    }

    func fetchSegments(videoId: String, categories: Set<String>) async -> [Segment] {
        guard !videoId.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, !categories.isEmpty else {
            return []
        }

        if let cached = cachedEntry(videoId) {
            return filterAndSort(cached, categories: categories)
        }

        let prefix = String(sha256Hex(videoId).prefix(4))
        var comps = URLComponents(string: "\(baseURL)/api/skipSegments/\(prefix)")
        var queryItems = Self.allCategories.map { URLQueryItem(name: "category", value: $0) }
        queryItems.append(URLQueryItem(name: "actionType", value: "skip"))
        comps?.queryItems = queryItems

        guard let url = comps?.url,
              let response = try? await HTTP.get(url, timeout: 10),
              response.isSuccess,
              let root = try? JSONSerialization.jsonObject(with: response.data) as? [[String: Any]] else {
            return []
        }

        var parsed: [Segment] = []
        for entry in root {
            guard let entryVideoId = entry["videoID"] as? String,
                  entryVideoId.caseInsensitiveCompare(videoId) == .orderedSame,
                  let segs = entry["segments"] as? [[String: Any]] else { continue }
            for s in segs {
                guard let cat = s["category"] as? String,
                      let pair = s["segment"] as? [Double], pair.count >= 2 else { continue }
                let action = (s["actionType"] as? String) ?? "skip"
                parsed.append(Segment(category: cat, startSeconds: pair[0], endSeconds: pair[1], actionType: action))
            }
        }

        lock.lock()
        cache[videoId] = CacheEntry(segments: parsed, fetchedAt: Date())
        lock.unlock()

        return filterAndSort(parsed, categories: categories)
    }

    func cachedSegments(videoId: String, categories: Set<String>) -> [Segment] {
        guard let cached = cachedEntry(videoId) else { return [] }
        return filterAndSort(cached, categories: categories)
    }

    func segmentToSkip(at seconds: Double, in segments: [Segment]) -> Segment? {
        for s in segments {
            if seconds >= s.startSeconds && seconds < (s.endSeconds - 0.25) {
                return s
            }
        }
        return nil
    }

    func clearCache() {
        lock.lock()
        cache.removeAll()
        lock.unlock()
    }

    private func cachedEntry(_ videoId: String) -> [Segment]? {
        lock.lock()
        defer { lock.unlock() }
        guard let entry = cache[videoId] else { return nil }
        if Date().timeIntervalSince(entry.fetchedAt) >= cacheTTL { return nil }
        return entry.segments
    }

    private func filterAndSort(_ segments: [Segment], categories: Set<String>) -> [Segment] {
        segments
            .filter { $0.actionType == "skip" && categories.contains($0.category) && $0.endSeconds > $0.startSeconds }
            .sorted { $0.startSeconds < $1.startSeconds }
    }

    private func sha256Hex(_ input: String) -> String {
        let data = Data(input.utf8)
        var digest = [UInt8](repeating: 0, count: Int(CC_SHA256_DIGEST_LENGTH))
        data.withUnsafeBytes { raw in
            _ = CC_SHA256(raw.baseAddress, CC_LONG(data.count), &digest)
        }
        return digest.map { String(format: "%02x", $0) }.joined()
    }
}
