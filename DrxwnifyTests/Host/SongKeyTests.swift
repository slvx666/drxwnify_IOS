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
