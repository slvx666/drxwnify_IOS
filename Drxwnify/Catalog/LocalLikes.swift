import Foundation
import GRDB

final class LocalLikes {
    struct Entry: Codable {
        var twin: String?
        var searchedAt: Double
        var main: String
    }

    private enum Outcome { case found, notFound, noAnswer }

    private static let defaults = UserDefaults(suiteName: "local_likes") ?? .standard
    private static let retryInterval: Double = 30 * 86400
    private static let lock = NSLock()
    private static var api: SpotifyAPI?
    private static var database: AppDatabase?
    private static var audio: AudioFallbackEngine?
    private static var passTask: Task<Void, Never>?

    private static var entries: [String: Entry] {
        get {
            guard let data = defaults.data(forKey: "entries") else { return [:] }
            return (try? JSONDecoder().decode([String: Entry].self, from: data)) ?? [:]
        }
        set {
            if let data = try? JSONEncoder().encode(newValue) { defaults.set(data, forKey: "entries") }
        }
    }

    static func configure(api: SpotifyAPI, database: AppDatabase, audio: AudioFallbackEngine) {
        lock.withLockedValue {
            self.api = api
            self.database = database
            self.audio = audio
        }
        schedulePass(after: 45)
        NotificationCenter.default.addObserver(forName: .mainAccountChanged, object: nil, queue: nil) { _ in
            schedulePass(after: 10)
            Task { @MainActor in NotificationCenter.default.post(name: .localLikesChanged, object: nil) }
        }
    }

    static func twin(of localId: String) -> String? {
        lock.withLockedValue {
            guard let entry = entries[localId], entry.main == MainAccount.shared.main?.rawValue else { return nil }
            return entry.twin
        }
    }

    static func localCopies(of catalogId: String) -> [String] {
        lock.withLockedValue {
            let main = MainAccount.shared.main?.rawValue
            return entries.compactMap { id, entry in
                entry.main == main && entry.twin == catalogId ? id : nil
            }
        }
    }

    static func resolve(_ track: Track, main: CatalogSource, api: SpotifyAPI, database: AppDatabase) async {
        guard LocalLikeRules.isCandidate(track.id, catalogId: track.catalogId), main != .VK else { return }
        let previous = lock.withLockedValue { entries[track.id] }
        let now = Date().timeIntervalSince1970
        if let previous, previous.main == main.rawValue {
            if let known = previous.twin {
                do {
                    try await api.saveTrack(known)
                    var twin = track
                    twin.id = FallbackIds.of(known)
                    twin.catalogId = known
                    try await likedOnAccount(known, local: twin, database: database)
                    Task { @MainActor in NotificationCenter.default.post(name: .localLikesChanged, object: nil) }
                } catch {
                    lock.withLockedValue { entries[track.id] = Entry(twin: nil, searchedAt: now, main: main.rawValue) }
                }
                return
            }
            if now - previous.searchedAt < retryInterval { return }
        }
        _ = await tryOne(track, main: main, api: api, database: database)
    }

    private static func schedulePass(after delay: Double) {
        lock.withLockedValue {
            passTask?.cancel()
            passTask = Task {
                try? await Task.sleep(nanoseconds: UInt64(delay * 1_000_000_000))
                guard !Task.isCancelled else { return }
                await runPass()
            }
        }
    }

    private static func runPass() async {
        guard let main = MainAccount.shared.main, main != .VK, MainAccount.shared.isLinked(main),
              let api = lock.withLockedValue({ api }), let database = lock.withLockedValue({ database }) else { return }
        let liked: [Track] = (try? await database.pool.read { db in
            try Row.fetchAll(db, sql: """
                SELECT s.id, s.title, s.duration, s.thumbnailUrl, s.albumId, s.albumName, s.explicit, s.isrc,
                       group_concat(a.name, char(31)) AS artistNames
                FROM song s
                LEFT JOIN sorted_song_artist_map m ON m.songId = s.id
                LEFT JOIN artist a ON a.id = m.artistId
                WHERE s.liked = 1
                  AND (s.id LIKE 'mfb:src:%' OR (length(s.id) = 11 AND NOT EXISTS
                      (SELECT 1 FROM spotify_match sm WHERE sm.youtubeId = s.id)))
                GROUP BY s.id
                """).map { row in
                    let id: String = row["id"]
                    let names = (row["artistNames"] as String? ?? "").components(separatedBy: "\u{1F}")
                    return Track(id: id, catalogId: FallbackIds.catalogId(of: id), title: row["title"],
                                 artists: names.filter { !$0.isEmpty }.map { Track.Artist(id: nil, name: $0) },
                                 albumId: row["albumId"], albumName: row["albumName"],
                                 durationMs: (row["duration"] as Int? ?? 0) * 1000,
                                 artworkUrl: row["thumbnailUrl"], explicit: (row["explicit"] as Int? ?? 0) != 0,
                                 isrc: row["isrc"])
                }
        }) ?? []
        let now = Date().timeIntervalSince1970
        let visible = api.vkCatalog?.choices.visibleLikes(liked) ?? liked
        let due = visible.filter { track in
            guard LocalLikeRules.isCandidate(track.id, catalogId: track.catalogId) else { return false }
            guard let entry = lock.withLockedValue({ entries[track.id] }), entry.main == main.rawValue else { return true }
            return entry.twin == nil && now - entry.searchedAt >= retryInterval
        }
        var unanswered = 0
        for track in due {
            guard MainAccount.shared.main == main else { return }
            switch await tryOne(track, main: main, api: api, database: database) {
            case .found, .notFound: unanswered = 0
            case .noAnswer:
                unanswered += 1
                if unanswered >= 3 { return }
            }
            try? await Task.sleep(nanoseconds: 1_500_000_000)
        }
    }

    private static func tryOne(_ track: Track, main: CatalogSource, api: SpotifyAPI, database: AppDatabase) async -> Outcome {
        let provider = SourceSearch.provider(of: track.id)
        let queries = LocalLikeRules.cleaned(title: track.title, artists: track.artists.map { $0.name }, album: track.albumName, provider: provider)
        let expectedMarkers = LocalLikeRules.markers(track.title + " " + (track.albumName ?? ""))
        var answered = false
        for query in queries {
            let text = [query.artists.first, query.title].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " ")
            guard let result = try? await api.searchIn(main, text, limit: 10) else { continue }
            answered = true
            let ranked = FuzzyTrackMatch.ranked(
                artist: query.artists.first, title: query.title,
                durationSec: track.durationMs > 0 ? track.durationMs / 1000 : nil,
                candidates: result.tracks.map { FuzzyTrackMatch.Candidate(id: $0.id, title: $0.name, artists: $0.artists.map { $0.name },
                                                                         durationSec: $0.durationMs > 0 ? $0.durationMs / 1000 : nil) })
            guard let match = ranked.first, let target = result.tracks.first(where: { $0.id == match.id }) else { continue }
            guard LocalLikeRules.markers(target.name + " " + (target.album?.name ?? "")) == expectedMarkers else { continue }
            do {
                try await api.saveTrack(target.id)
            } catch {
                return .noAnswer
            }
            let now = Date().timeIntervalSince1970
            lock.withLockedValue { entries[track.id] = Entry(twin: target.id, searchedAt: now, main: main.rawValue) }
            var twin = track
            twin.id = FallbackIds.of(target.id)
            twin.catalogId = target.id
            try? await likedOnAccount(target.id, local: twin, database: database)
            preferLocalAudio(track, target: target, query: query)
            Task { @MainActor in NotificationCenter.default.post(name: .localLikesChanged, object: nil) }
            return .found
        }
        if !answered { return .noAnswer }
        lock.withLockedValue {
            entries[track.id] = Entry(twin: nil, searchedAt: Date().timeIntervalSince1970, main: main.rawValue)
        }
        return .notFound
    }

    private static func likedOnAccount(_ catalogId: String, local: Track, database: AppDatabase) async throws {
        try await database.pool.write { db in
            try SongStore.ensure(db, local)
            try db.execute(sql: "UPDATE song SET liked = 1, likedDate = ? WHERE id = ?", arguments: [SongStore.nowMs(), local.id])
        }
    }

    private static func preferLocalAudio(_ local: Track, target: SpotifyTrack, query: LocalLikeRules.Query) {
        guard let provider = SourceSearch.provider(of: local.id),
              let catalogId = FallbackIds.catalogId(of: local.id),
              catalogId.hasPrefix(SourceSearch.catalogPrefix) else { return }
        let parts = catalogId.dropFirst(SourceSearch.catalogPrefix.count).split(separator: ":", maxSplits: 1)
        guard parts.count == 2 else { return }
        let kbps = local.id.lowercased().hasSuffix(".flac") ? 1411 : provider.typicalKbps
        guard kbps > AudioProviderId.YOUTUBE.typicalKbps else { return }
        let audioQuery = AudioQuery(catalogId: target.id, title: target.name,
                                    artists: target.artists.map { $0.name }, album: target.album?.name,
                                    durationMs: target.durationMs, isrc: target.isrc)
        let match = ProviderMatch(provider: provider, trackId: String(parts[1]), title: query.title,
                                  artist: query.artists.first ?? "", durationMs: local.durationMs > 0 ? local.durationMs : nil,
                                  confidence: ParallelAudioResolver.strongMatch, thumbnailUrl: nil, qualityKbps: kbps)
        Task {
            guard let audio = lock.withLockedValue({ audio }) else { return }
            await audio.preferLocal(match, for: audioQuery)
        }
    }
}

extension Notification.Name {
    static let localLikesChanged = Notification.Name("drx.localLikesChanged")
}
