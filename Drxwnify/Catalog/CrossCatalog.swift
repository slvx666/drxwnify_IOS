import Foundation

/// Лайки и артисты в другом каталоге (Android 2.3.0 `CrossCatalog.kt`): трек из Spotify лайкается в Яндексе или ВК
/// тем же треком, найденным по названию, исполнителю и длительности. Чего нет в каталоге аккаунта — запоминается в missing
/// и помечается бейджем «нет в аккаунте».
enum CrossCatalog {
    private static let defaults = UserDefaults(suiteName: "drx.cross_catalog") ?? .standard
    private static let none = ""

    private static func missingKey() -> String {
        "missing:\(MainAccount.shared.main?.rawValue ?? "none")"
    }

    /// Что лайкнуто или отслеживается в приложении, но отсутствует в каталоге аккаунта.
    static var missing: Set<String> {
        let k = missingKey()
        let list = defaults.stringArray(forKey: k) ?? []
        return Set(list)
    }

    static func isMissing(_ id: String) -> Bool {
        let set = missing
        return set.contains("t:\(id)") || set.contains("a:\(id)") || set.contains("s:\(id)") || set.contains(id)
    }

    static func setMissing(_ key: String, missing isMissing: Bool) {
        let k = missingKey()
        var set = Set(defaults.stringArray(forKey: k) ?? [])
        if isMissing {
            set.insert(key)
        } else {
            set.remove(key)
        }
        defaults.set(Array(set), forKey: k)
        DispatchQueue.main.async {
            NotificationCenter.default.post(name: .crossCatalogMissingChanged, object: nil)
        }
    }

    /// Id трека для лайка в аккаунте `target`: свой — как есть, чужой — тот же трек в каталоге `target`, nil — нет.
    static func trackFor(_ target: CatalogSource, track: Track, api: SpotifyAPI, liked: Bool = false) async -> String? {
        guard let id = track.catalogId, !id.isEmpty else { return nil }
        if CatalogSource.of(id) == target { return id }
        guard MainAccount.shared.isLinked(target) else { return nil }
        let key = "t:\(target.rawValue):\(id)"
        if let known = defaults.string(forKey: key) {
            let match = known.isEmpty ? nil : known
            if target == MainAccount.shared.main && liked {
                setMissing("t:\(id)", missing: match == nil)
            }
            return match
        }
        let artist = track.artists.first?.name ?? ""
        let q = [artist, track.title].filter { !$0.isEmpty }.joined(separator: " ")
        guard let r = try? await api.searchIn(target, q, limit: 10) else { return nil }
        let ranked = FuzzyTrackMatch.ranked(
            artist: artist.isEmpty ? nil : artist, title: track.title,
            durationSec: track.durationMs > 0 ? track.durationMs / 1000 : nil,
            candidates: r.tracks.map { FuzzyTrackMatch.Candidate(id: $0.id, title: $0.name, artists: $0.artists.map { $0.name },
                                                                  durationSec: $0.durationMs > 0 ? $0.durationMs / 1000 : nil) })
        let match = ranked.first?.id
        defaults.set(match ?? none, forKey: key)
        if target == MainAccount.shared.main && liked {
            setMissing("t:\(id)", missing: match == nil)
        }
        return match
    }

    /// Id артиста для подписки в аккаунте `target`.
    static func artistFor(_ target: CatalogSource, id: String, name: String, api: SpotifyAPI, followed: Bool = false) async -> String? {
        if CatalogSource.of(id) == target { return id }
        guard MainAccount.shared.isLinked(target) else { return nil }
        let key = "a:\(target.rawValue):\(id)"
        if let known = defaults.string(forKey: key) {
            let match = known.isEmpty ? nil : known
            if target == MainAccount.shared.main && followed {
                setMissing("a:\(id)", missing: match == nil)
            }
            return match
        }
        guard let r = try? await api.searchIn(target, name, limit: 5) else { return nil }
        let match = r.artists.first { $0.name.caseInsensitiveCompare(name) == .orderedSame }?.id
        defaults.set(match ?? none, forKey: key)
        if target == MainAccount.shared.main && followed {
            setMissing("a:\(id)", missing: match == nil)
        }
        return match
    }

    /// Куда уходит лайк трека по настройке «Куда уходит лайк».
    static func targets(for catalogId: String) -> [CatalogSource] {
        let m = MainAccount.shared
        let origin = CatalogSource.of(catalogId)
        let originOk = m.isLinked(origin) ? origin : nil
        var list: [CatalogSource]
        switch m.likeMode {
        case .MAIN_ONLY: list = [m.main].compactMap { $0 }
        case .MAIN_AND_SOURCE: list = [m.main, originOk].compactMap { $0 }
        case .ALL: list = m.linked
        }
        var seen = Set<CatalogSource>()
        return list.filter { seen.insert($0).inserted }
    }
}
