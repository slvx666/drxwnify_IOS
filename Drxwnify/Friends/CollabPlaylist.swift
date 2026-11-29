import Foundation

struct CollabTrack: Equatable, Identifiable {
    var id: String
    var title: String
    var artist: String
    var cover: String?
    var durationMs: Int64 = 0
    var addedByPubkey: String
    var addedByName: String
    var addedByAvatar: String?
    var addedAt: Int64
    var colorHex: String?
    var played = false

    #if !DRX_HOST_TESTS
    var ref: FriendsHub.TrackRef {
        FriendsHub.TrackRef(title: title, artist: artist,
                            catalogId: id.hasPrefix(AppLinks.youtubePrefix) ? nil : id,
                            mediaId: id.hasPrefix(AppLinks.youtubePrefix) ? String(id.dropFirst(AppLinks.youtubePrefix.count)) : nil,
                            cover: cover, durationMs: durationMs, at: addedAt)
    }
    #endif
}

struct CollabPlaylist: Equatable, Identifiable {
    var id: String
    var name: String
    var ownerPubkey: String
    var roundRobin = true
    var allowByLink = true
    var maxTracksPerUser = 5
    var tracks: [CollabTrack] = []
    var updatedAt: Int64
    var pushToken: String?

    var contributorsCount: Int { Set(tracks.map { $0.addedByPubkey }).count }
}

enum CollabCodec {
    static func object(_ playlist: CollabPlaylist) -> JSONObject {
        var object: JSONObject = [
            "id": playlist.id, "name": playlist.name, "owner": playlist.ownerPubkey,
            "rr": playlist.roundRobin, "link": playlist.allowByLink, "max": playlist.maxTracksPerUser,
            "updated": playlist.updatedAt,
        ]
        if let token = playlist.pushToken { object["push"] = token }
        object["tracks"] = playlist.tracks.map { track -> JSONObject in
            var item: JSONObject = [
                "id": track.id, "t": track.title, "a": track.artist, "d": track.durationMs,
                "by": track.addedByPubkey, "by_n": track.addedByName, "at": track.addedAt, "p": track.played,
            ]
            if let cover = track.cover { item["c"] = cover }
            if let avatar = track.addedByAvatar { item["by_a"] = avatar }
            if let color = track.colorHex { item["col"] = color }
            return item
        }
        return object
    }

    static func string(_ playlist: CollabPlaylist) -> String { JSON.string(object(playlist)) }

    static func playlist(_ object: JSONObject) -> CollabPlaylist? {
        guard let id = object.str("id"), !id.isEmpty, let owner = object.str("owner"), !owner.isEmpty else { return nil }
        let tracks = object.objects("tracks").compactMap { item -> CollabTrack? in
            guard let id = item.str("id"), !id.isEmpty else { return nil }
            return CollabTrack(id: id, title: item.str("t") ?? "Unknown", artist: item.str("a") ?? "Unknown",
                               cover: item.str("c")?.nilIfEmpty, durationMs: Int64(item.int("d") ?? 0),
                               addedByPubkey: item.str("by") ?? "", addedByName: item.str("by_n") ?? "Friend",
                               addedByAvatar: item.str("by_a")?.nilIfEmpty, addedAt: Int64(item.int("at") ?? 0),
                               colorHex: item.str("col")?.nilIfEmpty, played: item.bool("p") ?? false)
        }
        let rawToken = object.str("push")?.nilIfEmpty
        let token = rawToken.flatMap { (20...400).contains($0.count) ? $0 : nil }
        return CollabPlaylist(id: id, name: object.str("name") ?? "Shared Playlist", ownerPubkey: owner,
                              roundRobin: object.bool("rr") ?? true, allowByLink: object.bool("link") ?? true,
                              maxTracksPerUser: object.int("max") ?? 5, tracks: tracks,
                              updatedAt: Int64(object.int("updated") ?? 0), pushToken: token?.count ?? 0 >= 20 && token!.count <= 400 ? token : nil)
    }

    static func playlist(_ string: String) -> CollabPlaylist? {
        guard let data = string.data(using: .utf8), let object = JSON.object(data) else { return nil }
        return playlist(object)
    }
}

enum CollabRules {
    static func fairQueue(_ playlist: CollabPlaylist) -> [CollabTrack] {
        guard playlist.roundRobin, playlist.tracks.count > 1 else { return playlist.tracks }
        var order: [String] = []
        var byUser: [String: [CollabTrack]] = [:]
        for track in playlist.tracks {
            if byUser[track.addedByPubkey] == nil { order.append(track.addedByPubkey) }
            byUser[track.addedByPubkey, default: []].append(track)
        }
        var result: [CollabTrack] = []
        var round = 0
        while result.count < playlist.tracks.count {
            for user in order where round < byUser[user]?.count ?? 0 {
                result.append(byUser[user]![round])
            }
            round += 1
        }
        return result
    }

    static func shareLink(owner: String, id: String, title: String) -> String {
        let encoded = title.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? title
        return "\(AppLinks.site)/collab/\(owner)/\(id)?n=\(encoded)"
    }

    static func parseLink(_ url: URL) -> (owner: String, id: String)? {
        let parts = url.pathComponents.filter { $0 != "/" }
        if (url.scheme == "https" || url.scheme == "http"), url.host == "drxwnify.pages.dev",
           parts.count >= 3, parts[0] == "collab" { return (parts[1], parts[2]) }
        if url.scheme == "drxwnify", url.host == "collab", parts.count >= 2 { return (parts[0], parts[1]) }
        return nil
    }
}

private extension String {
    var nilIfEmpty: String? { isEmpty ? nil : self }
}
