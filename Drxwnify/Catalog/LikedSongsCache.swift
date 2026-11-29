import Foundation

enum LikedSongsCache {
    private static var folder: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        let url = base.appendingPathComponent("liked_songs", isDirectory: true)
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    private static func safe(_ account: String) -> String {
        String(account.unicodeScalars.map { CharacterSet.alphanumerics.contains($0) ? Character($0) : "_" })
    }

    static func load(_ account: String) -> [SpotifyPlaylistTrack] {
        let url = folder.appendingPathComponent(safe(account) + ".json")
        guard let data = try? Data(contentsOf: url) else { return [] }
        return (try? JSONDecoder().decode([SpotifyPlaylistTrack].self, from: data)) ?? []
    }

    static func save(_ tracks: [SpotifyPlaylistTrack], account: String) {
        guard !tracks.isEmpty else { return }
        let url = folder.appendingPathComponent(safe(account) + ".json")
        if let data = try? JSONEncoder().encode(tracks) { try? data.write(to: url, options: .atomic) }
    }
}
