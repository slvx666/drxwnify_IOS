import Foundation

final class LocalLikes {
    struct Entry: Codable {
        var twin: String?
        var searchedAt: Double
        var main: String
    }

    private static let defaults = UserDefaults(suiteName: "local_likes") ?? .standard
    private static let retryInterval: Double = 30 * 86400
    private static let lock = NSLock()

    private static var entries: [String: Entry] {
        get {
            guard let data = defaults.data(forKey: "entries") else { return [:] }
            return (try? JSONDecoder().decode([String: Entry].self, from: data)) ?? [:]
        }
        set {
            if let data = try? JSONEncoder().encode(newValue) { defaults.set(data, forKey: "entries") }
        }
    }

    static func twin(of localId: String) -> String? {
        lock.withLockedValue { entries[localId]?.twin }
    }

    static func resolve(_ track: Track, main: CatalogSource, api: SpotifyAPI, database: AppDatabase) async {
        guard track.catalogId == nil, main != .VK else { return }
        let previous = lock.withLockedValue { entries[track.id] }
        let now = Date().timeIntervalSince1970
        if let previous, previous.main == main.rawValue, now - previous.searchedAt < retryInterval { return }
        guard let target = await CrossCatalog.trackFor(main, track: track, api: api, liked: true, retryMissing: true) else {
            lock.withLockedValue { entries[track.id] = Entry(twin: nil, searchedAt: now, main: main.rawValue) }
            return
        }
        do {
            try await api.saveTrack(target)
            let remoteId = FallbackIds.of(target)
            var twin = track
            twin.id = remoteId
            twin.catalogId = target
            let savedTwin = twin
            try? await database.pool.write { db in
                try SongStore.ensure(db, savedTwin)
                try db.execute(sql: "UPDATE song SET liked = 1, likedDate = ? WHERE id IN (?, ?)", arguments: [SongStore.nowMs(), track.id, remoteId])
            }
            lock.withLockedValue { entries[track.id] = Entry(twin: target, searchedAt: now, main: main.rawValue) }
            await MainActor.run { NotificationCenter.default.post(name: .localLikesChanged, object: nil) }
        } catch {
            lock.withLockedValue { entries[track.id] = Entry(twin: nil, searchedAt: now, main: main.rawValue) }
        }
    }
}

extension Notification.Name {
    static let localLikesChanged = Notification.Name("drx.localLikesChanged")
}
