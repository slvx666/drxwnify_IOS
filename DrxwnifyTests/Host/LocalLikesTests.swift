import Foundation

func testLocalLikes() {
    section("Локальные лайки")

    expect(LocalLikeRules.isPlainVideoId("GhtgegX7xac"), "обычный YouTube videoId распознаётся")
    expect(!LocalLikeRules.isPlainVideoId("ytm_GhtgegX7xac"), "трек каталога не считается локальным видео")
    expect(LocalLikeRules.isCandidate("mfb:src:SOULSEEK:file", catalogId: "src:SOULSEEK:file"), "source-трек участвует в переносе локального лайка")
    expect(LocalLikeRules.isCandidate("GhtgegX7xac", catalogId: nil), "видео без каталожной версии участвует в переносе")
    expect(!LocalLikeRules.isCandidate("GhtgegX7xac", catalogId: nil, hasCatalogMatch: true), "видео с существующей связью не переносится повторно")

    let soulseek = LocalLikeRules.cleaned(title: "09 - Time Will Tell.flac", artists: ["Devilish Trio - Collection II [WEB-V0]"], album: nil, provider: .SOULSEEK)
    expect(soulseek.first?.title == "Time Will Tell", "имя файла Soulseek очищается от номера и расширения")
    expect(soulseek.first?.artists == ["Devilish Trio"], "папка Soulseek разделяется на исполнителя и альбом")
    expect(soulseek.first?.album == "Collection II", "технические пометки удаляются из альбома Soulseek")

    let video = LocalLikeRules.cleaned(title: "ASAVA — Comatose • KARAOKE [prod. someone]", artists: ["Channel"], album: nil, provider: nil)
    expect(video.count == 2 && video[1].title == "Comatose" && video[1].artists == ["ASAVA"], "исполнитель извлекается из названия YouTube-загрузки")

    expect(LocalLikeRules.markers("Song (Live) [Remix]") == ["live", "remix"], "типы исполнения сравниваются по маркерам")
    expect(LocalLikeRules.markers("Song") != LocalLikeRules.markers("Song Karaoke"), "караоке не подставляется вместо оригинала")
}
