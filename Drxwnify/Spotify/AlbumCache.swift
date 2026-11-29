import Foundation

final class AlbumCache {
    static let shared = AlbumCache()

    private var memory: [String: (Date, SpotifyAlbum)] = [:]
    private let lock = NSLock()
    private let dir: URL
    private let pinnedDir: URL

    private convenience init() {
        let manager = FileManager.default
        let caches = manager.urls(for: .cachesDirectory, in: .userDomainMask)[0]
        let support = manager.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        self.init(
            cacheDirectory: caches.appendingPathComponent("albums", isDirectory: true),
            pinnedDirectory: support.appendingPathComponent("catalog_albums_pinned", isDirectory: true)
        )
    }

    init(cacheDirectory: URL, pinnedDirectory: URL) {
        dir = cacheDirectory
        pinnedDir = pinnedDirectory
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        try? FileManager.default.createDirectory(at: pinnedDir, withIntermediateDirectories: true)
    }

    private static func safeID(_ id: String) -> String {
        String(id.map { $0.isLetter || $0.isNumber || $0 == "_" || $0 == "-" ? $0 : "_" })
    }

    private func file(_ id: String) -> URL {
        dir.appendingPathComponent(Self.safeID(id) + ".json")
    }

    private func pinnedFile(_ id: String) -> URL {
        pinnedDir.appendingPathComponent(Self.safeID(id) + ".json")
    }

    private func read(_ file: URL) -> SpotifyAlbum? {
        guard let data = try? Data(contentsOf: file),
              let album = try? JSONDecoder().decode(SpotifyAlbum.self, from: data) else { return nil }
        return album.deduplicated
    }

    func get(_ id: String, maxAge: TimeInterval) -> SpotifyAlbum? {
        lock.lock()
        let cached = memory[id]
        lock.unlock()
        if let (at, album) = cached, Date().timeIntervalSince(at) <= maxAge {
            return album.deduplicated
        }

        let cacheFile = file(id)
        if let album = read(cacheFile) {
            let at = (try? cacheFile.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
            if Date().timeIntervalSince(at) <= maxAge {
                lock.lock()
                memory[id] = (at, album)
                lock.unlock()
                return album
            }
        }
        guard maxAge == .infinity else { return nil }
        return read(pinnedFile(id))
    }

    func forget(_ id: String) {
        lock.lock()
        memory[id] = nil
        lock.unlock()
        try? FileManager.default.removeItem(at: file(id))
    }

    func any(_ id: String) -> SpotifyAlbum? {
        get(id, maxAge: .infinity)
    }

    func put(_ album: SpotifyAlbum, as id: String? = nil) {
        let album = album.deduplicated
        let key = id ?? album.id
        lock.lock()
        memory[key] = (Date(), album)
        if memory.count > 300 { memory.removeAll() }
        lock.unlock()
        guard let data = try? JSONEncoder().encode(album) else { return }
        try? data.write(to: file(key), options: .atomic)
        let pinned = pinnedFile(key)
        if let saved = read(pinned), !album.tracks.isEmpty {
            let sameTracks = Set(saved.tracks.map { $0.id }) == Set(album.tracks.map { $0.id })
            if saved.id == album.id || sameTracks {
                try? data.write(to: pinned, options: .atomic)
            }
        }
    }

    func pin(_ album: SpotifyAlbum, as id: String) {
        let album = album.deduplicated
        guard !album.tracks.isEmpty, let data = try? JSONEncoder().encode(album) else { return }
        try? data.write(to: pinnedFile(id), options: .atomic)
    }
}
