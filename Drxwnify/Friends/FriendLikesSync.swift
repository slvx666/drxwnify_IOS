import Foundation
import Combine
import GRDB

/// Synchronizes a friend's liked tracks as a local playlist that auto-updates when new likes arrive.
final class FriendLikesSync: ObservableObject {
    static let shared = FriendLikesSync()

    @Published private(set) var followed: [String: String] = [:] // pubkey -> playlistId

    private let userDefaultsKey = "friend_likes_followed"

    init() {
        if let dict = UserDefaults.standard.dictionary(forKey: userDefaultsKey) as? [String: String] {
            followed = dict
        }
    }

    func isFollowed(_ pubkey: String) -> Bool {
        return followed[pubkey] != nil
    }

    func follow(pubkey: String, title: String, likes: FriendsHub.SharedLikes, db: AppDatabase) {
        guard followed[pubkey] == nil else { return }

        let playlistId = UUID().uuidString
        let now = Int64(Date().timeIntervalSince1970 * 1000)

        Task {
            do {
                try await db.pool.write { database in
                    try database.execute(
                        sql: """
                        INSERT INTO playlist (id, name, createdAt, lastUpdateTime, isEditable, bookmarkedAt)
                        VALUES (?, ?, ?, ?, 1, ?)
                        """,
                        arguments: [playlistId, title, now, now, now]
                    )

                    var pos = 0
                    for trackRef in likes.tracks {
                        let track = trackRef.track
                        // Ensure song exists in database
                        try database.execute(
                            sql: """
                            INSERT OR IGNORE INTO song (id, title, duration, thumbnailUrl)
                            VALUES (?, ?, ?, ?)
                            """,
                            arguments: [track.id, track.title, track.durationMs / 1000, track.artworkUrl]
                        )

                        try database.execute(
                            sql: """
                            INSERT INTO playlist_song_map (playlistId, songId, position)
                            VALUES (?, ?, ?)
                            """,
                            arguments: [playlistId, track.id, pos]
                        )
                        pos += 1
                    }
                }

                await MainActor.run {
                    var map = self.followed
                    map[pubkey] = playlistId
                    self.followed = map
                    UserDefaults.standard.set(map, forKey: self.userDefaultsKey)
                }
            } catch {
                print("FriendLikesSync follow error: \(error.localizedDescription)")
            }
        }
    }

    func unfollow(pubkey: String) {
        guard let _ = followed[pubkey] else { return }
        var map = followed
        map.removeValue(forKey: pubkey)
        followed = map
        UserDefaults.standard.set(map, forKey: userDefaultsKey)
    }

    func onLikes(pubkey: String, likes: FriendsHub.SharedLikes, db: AppDatabase) {
        guard let playlistId = followed[pubkey] else { return }

        let now = Int64(Date().timeIntervalSince1970 * 1000)

        Task {
            do {
                try await db.pool.write { database in
                    // Clear existing tracks
                    try database.execute(
                        sql: "DELETE FROM playlist_song_map WHERE playlistId = ?",
                        arguments: [playlistId]
                    )

                    var pos = 0
                    for trackRef in likes.tracks {
                        let track = trackRef.track
                        try database.execute(
                            sql: """
                            INSERT OR IGNORE INTO song (id, title, duration, thumbnailUrl)
                            VALUES (?, ?, ?, ?)
                            """,
                            arguments: [track.id, track.title, track.durationMs / 1000, track.artworkUrl]
                        )

                        try database.execute(
                            sql: """
                            INSERT INTO playlist_song_map (playlistId, songId, position)
                            VALUES (?, ?, ?)
                            """,
                            arguments: [playlistId, track.id, pos]
                        )
                        pos += 1
                    }

                    try database.execute(
                        sql: "UPDATE playlist SET lastUpdateTime = ? WHERE id = ?",
                        arguments: [now, playlistId]
                    )
                }
            } catch {
                print("FriendLikesSync update error: \(error.localizedDescription)")
            }
        }
    }
}
