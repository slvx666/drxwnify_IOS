import Foundation

func testHomeFeedRules() {
    section("Правила главной")

    expect(HomeFeedRules.titleKey("Get Lucky (Radio Edit)") == "getlucky", "название без скобочной версии")
    expect(HomeFeedRules.titleKey("Song - Live [2026]") == "song", "название без версии после тире")
    expect(HomeFeedRules.titleKey("  Песня № 1 [Live]") == "песня1", "кириллица, цифры и знаки как на Android")
    expect(HomeFeedRules.titleKey("---") == "", "служебные знаки не становятся названием")

    let album = ["One", "Two", "Three", "Four", "Five", "Six", "Seven", "Eight"]
    expect(HomeFeedRules.isUnheard(trackTitles: album, heardTitles: []), "полностью новый альбом подходит")
    expect(HomeFeedRules.isUnheard(trackTitles: album, heardTitles: ["one"]), "один прослушанный трек не исключает альбом")
    expect(HomeFeedRules.isUnheard(trackTitles: album + ["Nine"], heardTitles: ["one", "two"]), "два трека из девяти ещё мало")
    expect(!HomeFeedRules.isUnheard(trackTitles: album, heardTitles: ["one", "two", "three"]), "три трека исключают альбом")
    expect(!HomeFeedRules.isUnheard(trackTitles: album, heardTitles: ["one", "two"]),
           "четверть треков альбома уже считается прослушанной частью")
    expect(!HomeFeedRules.isUnheard(trackTitles: ["---", ""], heardTitles: []), "альбом без читаемых названий не предлагается")
    let versions = ["One (Live)", "One (Studio)", "Two", "Two", "Three", "Three", "Four", "Four"]
    expect(!HomeFeedRules.isUnheard(trackTitles: versions, heardTitles: ["one"]),
           "повторы нормализованного названия не раздувают альбом")
}
