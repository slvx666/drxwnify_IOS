import Foundation
import Combine
import UserNotifications

@MainActor
final class CollabPlaylistManager: ObservableObject {
    static let shared = CollabPlaylistManager()
    static let maxPlaylists = 3
    private static let dPrefix = "drxw:collab:"
    private static let requestTag = "drxw_collab_req"
    private static let requestWindow: Int64 = 7 * 24 * 3600

    @Published private(set) var playlists: [CollabPlaylist] = []
    @Published private(set) var remote: [String: CollabPlaylist] = [:]

    private let defaults = UserDefaults(suiteName: "collab_playlists") ?? .standard
    private let relays = RelayPool.shared
    private var friends: FriendsHub?
    private var requestSubscription: String?
    private var subscriptions: [String: String] = [:]
    private var newestSeen: [String: Int64] = [:]
    private var handled = Set<String>()
    private var handledOrder: [String] = []
    private var lastNoted: String?

    func configure(_ friends: FriendsHub) {
        guard self.friends == nil else { return }
        self.friends = friends
        handledOrder = defaults.string(forKey: "handled_requests")?.split(separator: ",").map(String.init) ?? []
        handled = Set(handledOrder)
        if let raw = defaults.string(forKey: "playlists"), let data = raw.data(using: .utf8),
           let array = JSON.array(data) {
            playlists = array.compactMap { ($0 as? JSONObject).flatMap(CollabCodec.playlist) }
        }
        listenForRequests()
    }

    private var me: FriendsHub.Profile? { friends?.profile }
    private var key: [UInt8]? { friends?.secretKey }
    private static func now() -> Int64 { Int64(Date().timeIntervalSince1970 * 1000) }

    private func save() {
        defaults.set(JSON.string(playlists.map(CollabCodec.object) as [Any]), forKey: "playlists")
    }

    private func saveHandled() {
        while handledOrder.count > 2000, let first = handledOrder.first {
            handledOrder.removeFirst()
            handled.remove(first)
        }
        defaults.set(handledOrder.joined(separator: ","), forKey: "handled_requests")
    }

    @discardableResult
    private func mutateOwn(_ id: String, _ change: (CollabPlaylist) -> CollabPlaylist?) -> CollabPlaylist? {
        guard let index = playlists.firstIndex(where: { $0.id == id }), var updated = change(playlists[index]) else { return nil }
        updated.updatedAt = Self.now()
        playlists[index] = updated
        if let owner = me?.pubkey { remote["\(owner):\(id)"] = updated }
        save()
        publish(updated)
        return updated
    }

    @discardableResult
    func create(name: String, roundRobin: Bool = true, allowByLink: Bool = true) -> CollabPlaylist? {
        guard let me, playlists.count < Self.maxPlaylists else { return nil }
        let id = String(UUID().uuidString.replacingOccurrences(of: "-", with: "").prefix(10))
        let playlist = CollabPlaylist(id: id, name: name.isEmpty ? "Playlist \(id)" : name, ownerPubkey: me.pubkey,
                                      roundRobin: roundRobin, allowByLink: allowByLink, updatedAt: Self.now())
        playlists.append(playlist)
        save()
        publish(playlist)
        listenForRequests()
        return playlist
    }

    func delete(_ id: String) {
        guard let playlist = playlists.first(where: { $0.id == id }), let key else { return }
        playlists.removeAll { $0.id == id }
        save()
        publishEvent(tags: [["d", Self.dPrefix + id], ["t", "drxwnify"], ["t", "collab"]], content: "", key: key)
        if let me { remote.removeValue(forKey: "\(me.pubkey):\(playlist.id)") }
        if playlists.isEmpty, let requestSubscription {
            relays.close(requestSubscription)
            self.requestSubscription = nil
        }
    }

    func updateSettings(_ id: String, name: String? = nil, roundRobin: Bool? = nil, allowByLink: Bool? = nil, maxTracks: Int? = nil) {
        mutateOwn(id) { playlist in
            var next = playlist
            if let name { next.name = name }
            if let roundRobin { next.roundRobin = roundRobin }
            if let allowByLink { next.allowByLink = allowByLink }
            if let maxTracks { next.maxTracksPerUser = maxTracks }
            return next
        }
    }

    func removeOwn(_ playlistId: String, indices: Set<Int>) {
        mutateOwn(playlistId) { playlist in
            var next = playlist
            next.tracks = next.tracks.enumerated().filter { !indices.contains($0.offset) }.map { $0.element }
            return next
        }
    }

    func moveOwn(_ playlistId: String, from: Int, to: Int) {
        mutateOwn(playlistId) { playlist in
            guard playlist.tracks.indices.contains(from), playlist.tracks.indices.contains(to) else { return nil }
            var next = playlist
            next.tracks.insert(next.tracks.remove(at: from), at: to)
            return next
        }
    }

    func setPlayed(_ playlistId: String, index: Int, played: Bool) {
        mutateOwn(playlistId) { playlist in
            guard playlist.tracks.indices.contains(index), playlist.tracks[index].played != played else { return nil }
            var next = playlist
            next.tracks[index].played = played
            return next
        }
    }

    func applyColor(_ playlistId: String, indices: Set<Int>, color: String?) {
        mutateOwn(playlistId) { playlist in
            var next = playlist
            for index in indices where next.tracks.indices.contains(index) { next.tracks[index].colorHex = color }
            return next
        }
    }

    func notePlaying(title: String, artist: String) {
        guard !title.isEmpty, !playlists.isEmpty else { return }
        let marker = "\(artist)|\(title)"
        guard lastNoted != marker else { return }
        lastNoted = marker
        func normalized(_ value: String) -> String {
            String(String.UnicodeScalarView(value.lowercased().unicodeScalars.filter { CharacterSet.alphanumerics.contains($0) }))
        }
        let wantedTitle = normalized(title)
        let wantedArtist = normalized(artist)
        for playlist in playlists {
            if let index = playlist.tracks.firstIndex(where: {
                let otherArtist = normalized($0.artist)
                return !$0.played && normalized($0.title) == wantedTitle &&
                    (wantedArtist.isEmpty || otherArtist.contains(wantedArtist) || wantedArtist.contains(otherArtist))
            }) {
                setPlayed(playlist.id, index: index, played: true)
            }
        }
    }

    func watch(owner: String, id: String) {
        let key = "\(owner):\(id)"
        if owner == me?.pubkey, let own = playlists.first(where: { $0.id == id }) { remote[key] = own }
        guard subscriptions[key] == nil else { return }
        let filter: JSONObject = ["kinds": [Nostr.kindAppData], "authors": [owner], "#d": [Self.dPrefix + id]]
        subscriptions[key] = relays.subscribe([filter]) { [weak self] event in
            Task { @MainActor in
                guard let self, event.pubkey == owner, event.isValid else { return }
                let seen = self.newestSeen[key] ?? 0
                guard event.createdAt >= seen else { return }
                self.newestSeen[key] = event.createdAt
                if event.content.isEmpty {
                    self.remote.removeValue(forKey: key)
                } else if let playlist = CollabCodec.playlist(event.content) {
                    self.remote[key] = playlist
                }
            }
        }
    }

    func unwatch(owner: String, id: String) {
        let key = "\(owner):\(id)"
        if let subscription = subscriptions.removeValue(forKey: key) { relays.close(subscription) }
        remote.removeValue(forKey: key)
        newestSeen.removeValue(forKey: key)
    }

    func sendAdd(owner: String, playlistId: String, tracks: [FriendsHub.TrackRef]) {
        guard let me, let key, !tracks.isEmpty else { return }
        if owner == me.pubkey {
            let now = Self.now()
            let added = tracks.enumerated().map { index, track in
                CollabTrack(id: track.catalogId ?? AppLinks.youtubePrefix + (track.mediaId ?? ""), title: track.title,
                            artist: track.artist, cover: track.cover, durationMs: track.durationMs,
                            addedByPubkey: me.pubkey, addedByName: me.name, addedByAvatar: me.avatar,
                            addedAt: now + Int64(index))
            }
            mutateOwn(playlistId) { playlist in
                var next = playlist
                next.tracks.append(contentsOf: added)
                return next
            }
            return
        }
        var payload: JSONObject = ["action": "add_batch", "playlistId": playlistId, "senderPubkey": me.pubkey, "senderName": me.name]
        if let avatar = me.avatar { payload["senderAvatar"] = avatar }
        payload["tracks"] = tracks.map { track -> JSONObject in
            var item: JSONObject = ["id": track.catalogId ?? AppLinks.youtubePrefix + (track.mediaId ?? ""),
                                    "t": track.title, "a": track.artist, "d": track.durationMs]
            if let cover = track.cover { item["c"] = cover }
            return item
        }
        publishEvent(tags: requestTags(owner: owner, playlistId: playlistId), content: JSON.string(payload), key: key)
    }

    func sendRemove(owner: String, playlistId: String, trackId: String) {
        guard let me, let key else { return }
        if owner == me.pubkey {
            if let playlist = playlists.first(where: { $0.id == playlistId }),
               let index = playlist.tracks.firstIndex(where: { $0.id == trackId }) {
                removeOwn(playlistId, indices: [index])
            }
            return
        }
        let payload: JSONObject = ["action": "remove", "playlistId": playlistId, "trackId": trackId, "senderPubkey": me.pubkey]
        publishEvent(tags: requestTags(owner: owner, playlistId: playlistId), content: JSON.string(payload), key: key)
    }

    private func requestTags(owner: String, playlistId: String) -> [[String]] {
        [["d", "drxw:collabreq:" + UUID().uuidString], ["p", owner], ["t", Self.requestTag], ["collab_id", playlistId]]
    }

    private func publish(_ playlist: CollabPlaylist) {
        guard let key else { return }
        publishEvent(tags: [["d", Self.dPrefix + playlist.id], ["t", "drxwnify"], ["t", "collab"]],
                     content: CollabCodec.string(playlist), key: key)
    }

    private func publishEvent(tags: [[String]], content: String, key: [UInt8]) {
        relays.publish(Nostr.sign(privateKey: key, kind: Nostr.kindAppData, tags: tags, content: content))
    }

    private func listenForRequests() {
        guard let me else { return }
        guard !playlists.isEmpty else {
            if let requestSubscription { relays.close(requestSubscription) }
            requestSubscription = nil
            return
        }
        guard requestSubscription == nil else { return }
        let filter: JSONObject = ["kinds": [Nostr.kindAppData], "#p": [me.pubkey], "#t": [Self.requestTag],
                                  "since": Int(Date().timeIntervalSince1970) - Int(Self.requestWindow)]
        requestSubscription = relays.subscribe([filter]) { [weak self] event in
            Task { @MainActor in self?.handleRequest(event) }
        }
    }

    private func handleRequest(_ event: NostrEvent) {
        guard event.isValid, !handled.contains(event.id), let data = event.content.data(using: .utf8),
              let json = JSON.object(data), let playlistId = json.str("playlistId"),
              let playlist = playlists.first(where: { $0.id == playlistId }) else { return }
        handled.insert(event.id)
        handledOrder.append(event.id)
        saveHandled()
        if !playlist.allowByLink {
            guard friends?.friends.contains(where: { $0.pubkey == event.pubkey }) == true || event.pubkey == FriendsHub.developerPubkey else { return }
        }
        switch json.str("action") {
        case "add", "add_batch":
            let objects = json.str("action") == "add" ? (json.obj("track").map { [$0] } ?? []) : json.objects("tracks")
            let senderName = String((json.str("senderName") ?? "Friend").prefix(40))
            let avatar = json.str("senderAvatar").flatMap { $0.hasPrefix("http") ? $0 : nil }
            let updated = mutateOwn(playlistId) { current in
                let waiting = current.tracks.filter { $0.addedByPubkey == event.pubkey && !$0.played }.count
                let slots = max(0, current.maxTracksPerUser - waiting)
                let now = Self.now()
                let added = objects.prefix(slots).enumerated().compactMap { index, item -> CollabTrack? in
                    guard let id = item.str("id"), !id.isEmpty else { return nil }
                    return CollabTrack(id: id, title: String((item.str("t") ?? "Unknown").prefix(200)),
                                       artist: String((item.str("a") ?? "Unknown").prefix(200)),
                                       cover: item.str("c").flatMap { $0.hasPrefix("http") ? $0 : nil },
                                       durationMs: Int64(item.int("d") ?? 0), addedByPubkey: event.pubkey,
                                       addedByName: senderName, addedByAvatar: avatar, addedAt: now + Int64(index))
                }
                guard !added.isEmpty else { return nil }
                var next = current
                next.tracks.append(contentsOf: added)
                return next
            }
            if updated != nil {
                let content = UNMutableNotificationContent()
                content.title = playlist.name
                content.body = "\(senderName): \(LPlural("n_song", min(objects.count, playlist.maxTracksPerUser)))"
                content.sound = .default
                let request = UNNotificationRequest(identifier: "collab-" + event.id, content: content, trigger: nil)
                UNUserNotificationCenter.current().add(request)
            }
        case "remove":
            guard let trackId = json.str("trackId"), !trackId.isEmpty else { return }
            mutateOwn(playlistId) { current in
                guard let index = current.tracks.firstIndex(where: { $0.id == trackId && $0.addedByPubkey == event.pubkey && !$0.played }) else { return nil }
                var next = current
                next.tracks.remove(at: index)
                return next
            }
        default: break
        }
    }
}
