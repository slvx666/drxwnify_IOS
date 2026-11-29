import Foundation

func testSongKey() {
    section("Один лайк на песню")

    let single = SongKey.Version(id: "single", artists: SongKey.artists(["Daft Punk"]), durationSec: 248)
    let album = SongKey.Version(id: "album", artists: SongKey.artists(["Daft Punk"]), durationSec: 250)
    let index = SongKey.Index(versions: [
        (SongKey.title("Get Lucky - Remastered"), single),
        (SongKey.title("Get Lucky (feat. Pharrell Williams)"), album),
        ("live", SongKey.Version(id: "live", artists: SongKey.artists(["Daft Punk"]), durationSec: 400)),
    ])
    expect(SongKey.title("Get Lucky - Remastered") == SongKey.title("Get Lucky"), "пометка ремастера не создаёт новую песню")
    expect(index.versionsOf(title: "Get Lucky", artists: ["Daft Punk"], durationSec: 249).map { $0.id }.sorted() == ["album", "single"], "сингл и альбомная версия объединяются")
    expect(index.versionsOf(title: "Get Lucky", artists: ["Other Artist"], durationSec: 249).isEmpty, "нужен общий исполнитель")
    expect(index.versionsOf(title: "Get Lucky", artists: ["Daft Punk"], durationSec: 400).isEmpty, "live с другой длительностью не объединяется")
    expect(SongKey.sameSong(SongKey.artists(["Daft Punk"]), 0, single), "неизвестная длительность не мешает совпадению")
    expect(SongKey.title("Ёлка (feat. Гость)") == "елка", "кириллица и приглашённый исполнитель нормализуются")
}


func testLikedView() {
    section("Одна строка песни в Любимых")
    func track(_ id: String, _ title: String, _ artist: String, _ seconds: Int) -> SpotifyTrack {
        var value = SpotifyTrack()
        value.id = id
        value.name = title
        value.artists = [SpotifySimpleArtist(name: artist)]
        value.durationMs = seconds * 1000
        return value
    }
    let songs = [
        track("single", "Get Lucky - Remastered", "Daft Punk", 248),
        track("album", "Get Lucky (feat. Pharrell)", "Daft Punk", 250),
        track("other", "Get Lucky", "Other Artist", 248),
        track("live", "Get Lucky (Live)", "Daft Punk", 400),
    ]
    expect(LikedView.visible(songs).map { $0.id } == ["single", "other", "live"], "сингл и альбом показаны одной строкой, другие песни сохранены")
}
