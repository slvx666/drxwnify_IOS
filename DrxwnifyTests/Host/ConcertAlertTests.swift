import Foundation

private func testConcert(id: String = "ci1", start: Int64 = 0, price: Int? = nil, genres: [String] = [], venue: String = "Club") -> Concert {
    Concert(id: id, title: "Concert", start: start, venue: venue, locality: "Санкт-Петербург", price: price,
            genres: genres, imageUrl: nil, url: "https://example.com", sources: [], altUrl: nil, timeKnown: true)
}

func testConcertAlerts() {
    section("Правила уведомлений афиши")

    let android = #"{"id":"r1","p":null,"f":true,"g":["Метал"],"v":["Zoccolo"],"e":true}"#
    let decoded = try? JSONDecoder().decode(ConcertRule.self, from: Data(android.utf8))
    expect(decoded?.id == "r1" && decoded?.freeOnly == true, "читается Android JSON")
    expect(decoded?.maxPrice == nil && decoded?.genres == Set(["Метал"]), "цена и жанры Android")
    let encoded = decoded.flatMap { try? JSONEncoder().encode($0) }.flatMap { String(data: $0, encoding: .utf8) } ?? ""
    expect(encoded.contains("\"p\":null") && encoded.contains("\"f\":true"), "записываются короткие ключи Android")
    expect(encoded.contains("\"g\":[\"Метал\"]") && encoded.contains("\"v\":[\"Zoccolo\"]"), "множества сохраняются массивами")

    let metal = testConcert(price: 0, genres: ["Black Metal"], venue: "Zoccolo")
    expect(decoded?.matches(metal) == true, "семейство Black Metal совпадает с Метал")
    expect(ConcertRule(genres: Set(["Поп"])).matches(testConcert(genres: ["Post-rock"])) == false, "Pop не совпадает с Post-rock")
    expect(ConcertRule().matches(metal) == false, "правило без условий ничего не ловит")
    expect(ConcertRule(maxPrice: 1000).matches(testConcert(price: nil)) == false, "неизвестная цена не проходит лимит")
    expect(ConcertRule(maxPrice: 1000).matches(testConcert(price: 1000)) == true, "цена на границе проходит")
    expect(ConcertRule(venues: Set(["zoccolo"])).matches(metal) == true, "площадка сравнивается без регистра")

    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(identifier: "Europe/Moscow")!
    let now = calendar.date(from: DateComponents(year: 2026, month: 12, day: 1, hour: 12))!
    let concertDate = calendar.date(from: DateComponents(year: 2026, month: 12, day: 15, hour: 20))!
    let concert = testConcert(start: Int64(concertDate.timeIntervalSince1970 * 1000), price: 500, genres: ["Heavy Metal"])
    let rule = ConcertRule(maxPrice: 1000, genres: Set(["Метал"]))
    let alerts = ConcertAlertRules.due(concerts: [concert], rules: [rule], now: now)
    expect(alerts.count == 2, "за неделю и в день концерта")
    expect(alerts.first?.kind == .week && alerts.last?.kind == .day, "сначала недельное уведомление")
    let weekComponents = alerts.first.map { calendar.dateComponents([.month, .day, .hour, .minute], from: $0.fireDate) }
    expect(weekComponents?.month == 12 && weekComponents?.day == 8 && weekComponents?.hour == 10 && weekComponents?.minute == 0,
           "недельное уведомление ровно за семь дней в 10:00")
    let dayComponents = alerts.last.map { calendar.dateComponents([.month, .day, .hour, .minute], from: $0.fireDate) }
    expect(dayComponents?.month == 12 && dayComponents?.day == 15 && dayComponents?.hour == 10, "дневное уведомление в 10:00")
    var disabled = rule
    disabled.enabled = false
    expect(ConcertAlertRules.due(concerts: [concert], rules: [disabled], now: now).isEmpty, "выключенное правило не планируется")

    func at(_ day: Int) -> Int64 {
        Int64(calendar.date(from: DateComponents(year: 2026, month: 12, day: day, hour: 20))!.timeIntervalSince1970 * 1000)
    }
    let candidates = [
        testConcert(id: "unknown", start: at(3), price: nil, genres: ["Rock"]),
        testConcert(id: "cheap", start: at(2), price: 500, genres: ["Hard Rock"]),
        testConcert(id: "free", start: at(1), price: 0, genres: ["Rock"]),
        testConcert(id: "expensive", start: at(1), price: 501, genres: ["Rock"]),
        testConcert(id: "other", start: at(1), price: 0, genres: ["Pop"]),
        testConcert(id: "late", start: at(10), price: 0, genres: ["Rock"]),
        testConcert(id: "old", start: Int64(now.addingTimeInterval(-86400).timeIntervalSince1970 * 1000), price: 0, genres: ["Rock"]),
    ]
    let recommended = ConcertGenres.recommend(candidates, taste: ["Рок"], maxPrice: 500, now: now)
    expect(recommended.map { $0.id } == ["free", "cheap", "unknown"], "подборка афиши: неделя, вкус, цена и неизвестная цена последней")
    expect(ConcertGenres.recommend(candidates, taste: ["Метал"], maxPrice: 500, now: now).isEmpty,
           "концерт вне вкуса не попадает в подборку")

    let suite = "drxwnify.tests.concerts.\(UUID().uuidString)"
    let defaults = UserDefaults(suiteName: suite)!
    defer { defaults.removePersistentDomain(forName: suite) }
    ConcertAlertRules.save([rule], to: defaults)
    expect(ConcertAlertRules.load(from: defaults).first?.copyWithoutIdentity == rule.copyWithoutIdentity, "правила переживают сохранение")
}
