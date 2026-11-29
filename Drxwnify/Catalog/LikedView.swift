import Foundation

enum LikedView {
    static func visible(_ tracks: [SpotifyTrack]) -> [SpotifyTrack] {
        var shown: [String: [SongKey.Version]] = [:]
        var result: [SpotifyTrack] = []
        for track in tracks {
            let title = SongKey.title(track.name)
            let artists = SongKey.artists(track.artists.map { $0.name })
            let duration = track.durationMs / 1000
            if !title.isEmpty, (shown[title] ?? []).contains(where: { SongKey.sameSong(artists, duration, $0) }) { continue }
            result.append(track)
            if !title.isEmpty {
                shown[title, default: []].append(SongKey.Version(id: track.id, artists: artists, durationSec: duration))
            }
        }
        return result
    }
}
