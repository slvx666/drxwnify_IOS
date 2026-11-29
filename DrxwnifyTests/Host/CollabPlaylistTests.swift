import Foundation

private func collabTestTrack(_ id: String, _ user: String, played: Bool = false) -> CollabTrack {
    CollabTrack(id: id, title: "Title " + id, artist: "Artist", cover: "https://example.com/cover.jpg",
                durationMs: 123456, addedByPubkey: user, addedByName: "User " + user,
                addedByAvatar: nil, addedAt: 1000, colorHex: "#E53935", played: played)
}

func testCollabPlaylists() {
    section("Общие плейлисты")

    let playlist = CollabPlaylist(id: "abc123", name: "Party", ownerPubkey: "owner", roundRobin: true,
                                  allowByLink: false, maxTracksPerUser: 5,
                                  tracks: [collabTestTrack("1", "a"), collabTestTrack("2", "a"),
                                           collabTestTrack("3", "b", played: true), collabTestTrack("4", "c")],
                                  updatedAt: 123456789, pushToken: nil)
    let encoded = CollabCodec.string(playlist)
    expect(CollabCodec.playlist(encoded) == playlist, "JSON плейлиста и всех треков совместим с Android")

    let fair = CollabRules.fairQueue(playlist)
    expect(fair.map { $0.id } == ["1", "3", "4", "2"], "очередь чередует участников без потерь и повторов")
    expect(Set(fair.map { $0.id }) == Set(playlist.tracks.map { $0.id }), "fair queue сохраняет весь набор треков")

    var chronological = playlist
    chronological.roundRobin = false
    expect(CollabRules.fairQueue(chronological).map { $0.id } == playlist.tracks.map { $0.id }, "без round-robin сохраняется хронология")

    let url = URL(string: CollabRules.shareLink(owner: "owner", id: "abc123", title: "Party"))!
    expect(CollabRules.parseLink(url)?.owner == "owner" && CollabRules.parseLink(url)?.id == "abc123", "ссылка сайта открывает нужный общий плейлист")
    let scheme = URL(string: "drxwnify://collab/owner/abc123")!
    expect(CollabRules.parseLink(scheme)?.id == "abc123", "внутренняя ссылка общего плейлиста разбирается")
}
