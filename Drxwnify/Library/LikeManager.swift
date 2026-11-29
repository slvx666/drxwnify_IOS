import Foundation
import Combine
import GRDB

final class LikeManager: ObservableObject {
    @Published private(set) var liked = Set<String>()

    private let database: AppDatabase
    private let settings: TypedStore
    private let spotify: SpotifyAPI
    private var checked = Set<String>()
    private var tracks = [String: Track]()
    var onLike: ((Track, Bool) -> Void)?
    private var bag = Set<AnyCancellable>()

    init(database: AppDatabase, settings: TypedStore, spotify: SpotifyAPI) {
        self.database = database
        self.settings = settings
        self.spotify = spotify
        reload()
        database.$generation.dropFirst().sink { [weak self] _ in
            DispatchQueue.main.async { self?.reload() }
        }.store(in: &bag)
        NotificationCenter.default.publisher(for: .mainAccountChanged).sink { [weak self] _ in
            DispatchQueue.main.async { self?.reload() }
        }.store(in: &bag)
        NotificationCenter.default.publisher(for: .localLikesChanged).sink { [weak self] _ in
            DispatchQueue.main.async { self?.reload() }
        }.store(in: &bag)
    }

    private func syncs(_ catalogId: String) -> Bool {
        guard CatalogSource.of(catalogId) == MainAccount.shared.main else { return false }
        if YandexIds.isYandex(catalogId) { return !(settings.get(PK.yandexAccessToken) ?? "").isEmpty }
        if VkIds.isVk(catalogId) { return !(settings.get(PK.vkAccessToken) ?? "").isEmpty }
        if YtmCatalog.isYtm(catalogId) || YtmCatalog.isVideoId(catalogId) { return YouTubeAuth.isLoggedIn }
        return !(settings.get(PK.spotifySpDc) ?? "").isEmpty && (settings.get(PK.spotifySyncLikes) ?? true)
    }

    private func isFromMainAccount(_ track: Track) -> Bool {
        if LocalLikeRules.isCandidate(track.id, catalogId: track.catalogId) { return true }
        guard let id = track.catalogId, let main = MainAccount.shared.main else { return true }
        return CatalogSource.of(id) == main
    }

    func reload() {
        let rows = (try? database.pool.read { db in
            try Row.fetchAll(db, sql: """
                SELECT s.id, s.title, s.duration, group_concat(a.name, char(31)) AS artistNames
                FROM song s
                LEFT JOIN sorted_song_artist_map m ON m.songId = s.id
                LEFT JOIN artist a ON a.id = m.artistId
                WHERE s.liked = 1 GROUP BY s.id
                """)
        }) ?? []
        var loaded = [String: Track]()
        for row in rows {
            let id: String = row["id"]
            let catalogId = FallbackIds.catalogId(of: id) ?? (id.hasPrefix("spotify:") ? String(id.dropFirst(8)) : nil)
            let names = (row["artistNames"] as String? ?? "").components(separatedBy: "\u{1F}")
            loaded[id] = Track(id: id, catalogId: catalogId, title: row["title"],
                               artists: names.filter { !$0.isEmpty }.map { Track.Artist(id: nil, name: $0) },
                               albumId: nil, albumName: nil, durationMs: (row["duration"] as Int? ?? 0) * 1000,
                               artworkUrl: nil, explicit: false, isrc: nil)
        }
        tracks = loaded
        liked = Set(loaded.keys)
        checked = []
    }

    private func versions(of track: Track) -> [Track] {
        let versions = tracks.values.filter { $0.id != track.id }.map {
            (SongKey.title($0.title), SongKey.Version(id: $0.id, artists: SongKey.artists($0.artists.map { $0.name }), durationSec: $0.durationMs / 1000))
        }
        let ids = Set(SongKey.Index(versions: versions).versionsOf(title: track.title,
                      artists: track.artists.map { $0.name }, durationSec: track.durationMs / 1000).map { $0.id })
        return tracks.values.filter { ids.contains($0.id) }
    }

    func isLiked(_ track: Track) -> Bool {
        guard isFromMainAccount(track) else { return false }
        if liked.contains(track.id) { return true }
        return versions(of: track).contains { liked.contains($0.id) }
    }

    func toggle(_ track: Track) {
        set(track, liked: !isLiked(track))
    }

    func set(_ track: Track, liked value: Bool) {
        var affected = value ? [track] : ([track] + versions(of: track))
        if !value, let twin = LocalLikes.twin(of: track.id), let remote = tracks[FallbackIds.of(twin)] {
            affected.append(remote)
        }
        if value {
            tracks[track.id] = track
            liked.insert(track.id)
        } else {
            for item in affected {
                liked.remove(item.id)
                if let id = item.catalogId { liked.remove(FallbackIds.of(id)) }
            }
        }
        onLike?(track, value)
        let ids = affected.map { $0.id }
        let db = database
        DispatchQueue.global(qos: .userInitiated).async {
            try? db.pool.write { d in
                for item in affected { try SongStore.ensure(d, item) }
                for id in ids {
                    try d.execute(sql: "UPDATE song SET liked = ?, likedDate = ? WHERE id = ?",
                                  arguments: [value ? 1 : 0, value ? SongStore.nowMs() : nil, id])
                }
            }
        }
        guard let main = MainAccount.shared.main, MainAccount.shared.isLinked(main) else { return }
        let api = spotify
        if LocalLikeRules.isCandidate(track.id, catalogId: track.catalogId) {
            Task {
                if value {
                    await LocalLikes.resolve(track, main: main, api: api, database: database)
                } else if let twin = LocalLikes.twin(of: track.id) {
                    try? await api.removeTrack(twin)
                }
            }
            return
        }
        Task {
            for item in affected {
                guard let target = await CrossCatalog.trackFor(main, track: item, api: api, liked: value) else { continue }
                guard main != .SPOTIFY || (settings.get(PK.spotifySyncLikes) ?? true) else { continue }
                do {
                    if value { try await api.saveTrack(target) } else { try await api.removeTrack(target) }
                } catch {
                    continue
                }
            }
        }
    }

    func refresh(_ freshTracks: [Track]) {
        let fresh = freshTracks.filter { isFromMainAccount($0) && $0.catalogId.map(syncs) == true && !checked.contains($0.id) }
        guard !fresh.isEmpty else { return }
        fresh.forEach { checked.insert($0.id) }
        let api = spotify
        Task { [weak self] in
            guard let flags = try? await api.tracksSaved(fresh.compactMap { $0.catalogId }) else { return }
            await MainActor.run { [weak self] in
                guard let self = self else { return }
                for track in fresh {
                    guard flags[track.catalogId ?? ""] == true else { continue }
                    self.liked.insert(track.id)
                    self.tracks[track.id] = track
                }
            }
        }
    }

    func markLiked(_ ids: [String]) {
        let new = ids.map(FallbackIds.of).filter { !liked.contains($0) }
        if !new.isEmpty { liked.formUnion(new) }
    }

    func markLiked(_ items: [SpotifyTrack]) {
        markLiked(items.map { $0.id })
        for item in items {
            let track = Track(item)
            if isFromMainAccount(track) { tracks[track.id] = track }
        }
    }
}
