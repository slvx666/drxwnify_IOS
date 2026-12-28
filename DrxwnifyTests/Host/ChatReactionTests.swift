import Foundation

func testChatReactions() {
    section("Совместимость реакций и видео в чате")
    let keys = ChatReactionRules.normalize(["❤️", "e:❤️", "s:cat", "e:🔥", "s:dog"])
    expect(keys == ["e:❤️", "s:cat", "e:🔥"], "Старые ключи iOS, устранение дублей, максимум три")
    expect(ChatReactionRules.toggle(keys, "❤️") == ["s:cat", "e:🔥"], "Снятие старой реакции")
    expect(ChatReactionRules.toggle(keys, "s:dog") == ["s:cat", "e:🔥", "s:dog"], "Вытеснение старейшей реакции")
    expect(ChatReactionRules.normalize(["e:", "s:\nx", "s:" + String(repeating: "x", count: 48), "text", "s:future"]) == ["s:future"], "Проверка ключей и сохранение новых стикеров")
    expect(ChatReactionRules.top(quick: "s:cat", use: #"{"e:🔥":2,"e:👍":2,"s:dog":5,"s:bad":6}"#,
                                 known: { $0 != "s:bad" }) == ["s:cat", "s:dog", "e:👍", "e:🔥", "e:❤️", "e:😂", "e:😭"], "Быстрая, частые и стандартные реакции")
    expect(ChatReactionRules.top(quick: nil, use: "?", known: { _ in true }) == ChatReactionRules.defaults, "Повреждённая статистика")
    expect(ChatReactionRules.timestamp(Int64.max, created: 100) == 160_000, "Защита от далёкой будущей метки")
    expect(ChatReactionRules.timestamp(-1, created: 100) == 100_000, "Отрицательная метка")
    let id = "uY4a_B-7890"
    for path in ["youtu.be/\(id)?t=30", "music.youtube.com/watch?list=z&v=\(id)", "youtube.com/shorts/\(id)",
                 "m.youtube.com/watch?v=\(id)&t=4", "www.youtube.com/embed/\(id)", "youtube.com/live/\(id)"] {
        let v = ChatVideoLink("🎬 https://" + path)
        expect(v?.id == id && v?.caption == "🎬", "Видео \(path)")
    }
    expect(ChatVideoLink("https://fake.youtube.com/watch?v=\(id)") == nil, "Отказ от чужого домена")
    expect(ChatVideoLink("https://youtu.be/\(id)x") == nil, "Неверная длина ID")
    expect(ChatVideoLink("https://youtu.be/\(id) https://youtu.be/\(id)")?.caption == "https://youtu.be/\(id)", "Вторая ссылка остаётся в тексте")
}
