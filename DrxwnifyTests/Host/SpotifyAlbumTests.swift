import Foundation

private func albumTestTrack(_ id: String, _ name: String) -> SpotifyTrack {
    var track = SpotifyTrack()
    track.id = id
    track.name = name
    return track
}

func testSpotifyAlbums() {
    section("Альбомы Spotify")

    var album = SpotifyAlbum()
    album.id = "catalog"
    album.name = "Album"
    album.totalTracks = 5
    album.tracks = [
        albumTestTrack("1", "first"),
        albumTestTrack("2", "second"),
        albumTestTrack("1", "duplicate"),
        albumTestTrack("3", "third"),
        albumTestTrack("2", "duplicate"),
    ]

    let deduplicated = album.deduplicated
    expect(deduplicated.tracks.map { $0.id } == ["1", "2", "3"], "дубликаты альбома удаляются с сохранением первого порядка")
    expect(deduplicated.tracks.first?.name == "first", "при дубликате сохраняются первые метаданные")
    expect(deduplicated.totalTracks == 5, "метаданные числа треков каталога не меняются")

    let root = URL(fileURLWithPath: NSTemporaryDirectory(), isDirectory: true)
        .appendingPathComponent("album-cache-" + UUID().uuidString, isDirectory: true)
    defer { try? FileManager.default.removeItem(at: root) }
    let cache = AlbumCache(
        cacheDirectory: root.appendingPathComponent("cache", isDirectory: true),
        pinnedDirectory: root.appendingPathComponent("pinned", isDirectory: true)
    )

    cache.pin(album, as: "requested")
    expect(cache.any("requested")?.tracks.map { $0.id } == ["1", "2", "3"], "pinned-копия доступна по запрошенному id без обычного кэша")

    cache.put(album, as: "requested")
    cache.forget("requested")
    expect(cache.any("requested")?.name == "Album", "очистка обычного кэша сохраняет скачанный альбом")

    var updated = album
    updated.name = "Updated"
    cache.put(updated, as: "requested")
    cache.forget("requested")
    expect(cache.any("requested")?.name == "Updated", "свежий ответ обновляет существующую pinned-копию")

    var empty = album
    empty.tracks = []
    cache.put(empty, as: "requested")
    cache.forget("requested")
    expect(cache.any("requested")?.name == "Updated", "пустой ответ не затирает скачанный альбом")

    var unrelated = album
    unrelated.id = "other"
    unrelated.name = "Wrong"
    unrelated.tracks = [albumTestTrack("other-track", "wrong")]
    cache.put(unrelated, as: "requested")
    cache.forget("requested")
    expect(cache.any("requested")?.name == "Updated", "другой альбом не затирает pinned-копию")

    cache.pin(empty, as: "empty")
    expect(cache.any("empty") == nil, "пустой альбом не закрепляется")

    var sparse = SpotifyAlbum()
    sparse.id = "same"
    sparse.releaseDate = "2020-01-01"
    var rich = sparse
    rich.images = [SpotifyImage(url: "cover")]
    rich.name = "Complete"
    var older = SpotifyAlbum()
    older.id = "older"
    older.releaseDate = "2010-01-01"
    let merged = SpotifyArtistDiscography.mergeReleases([sparse, older], [rich])
    expect(merged.map { $0.id } == ["same", "older"], "полная дискография объединяет REST и overview без повторов")
    expect(merged.first?.name == "Complete", "у повторного релиза выбираются наиболее полные метаданные")
}
