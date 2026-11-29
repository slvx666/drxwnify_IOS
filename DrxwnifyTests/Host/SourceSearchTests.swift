import Foundation

private func sourceMatch(_ provider: AudioProviderId, _ id: String, _ title: String = "Get Lucky", _ artist: String = "Daft Punk", duration: Int = 369_000, cover: Bool = false) -> ProviderMatch {
    ProviderMatch(provider: provider, trackId: id, title: title, artist: artist, durationMs: duration,
                  confidence: 0, thumbnailUrl: cover ? "https://example.com/cover.jpg" : nil, qualityKbps: nil)
}

func testSourceSearchRules() {
    section("Прямой поиск по источникам")

    let exact = sourceMatch(.VK, "1")
    expect(SourceSearchRules.relevance("Daft Punk", exact) == 1.5, "точное имя исполнителя получает бонус Android")
    expect(SourceSearchRules.relevance("unrelated query", exact) == 0, "лишние слова не повышают ранг")
    expect(SourceSearchRules.dedupKey(sourceMatch(.VK, "1", "Get, Lucky!", "Daft-Punk")) ==
           SourceSearchRules.dedupKey(sourceMatch(.SOUNDCLOUD, "2")), "знаки не мешают объединению версий")
    expect(SourceSearchRules.dedupKey(sourceMatch(.VK, "1", duration: 369_000)) !=
           SourceSearchRules.dedupKey(sourceMatch(.VK, "1", duration: 390_000)), "разные длительности не склеиваются")

    let irrelevant = sourceMatch(.SOUNDCLOUD, "3", "Other song", "Other artist", cover: true)
    let ranked = SourceSearchRules.merge([irrelevant, exact], query: "Daft Punk Get Lucky", only: nil, order: [.VK, .SOUNDCLOUD])
    expect(ranked.first?.trackId == "1", "совпадение запроса важнее обложки")

    let vk = sourceMatch(.VK, "4", cover: true)
    let soundcloud = sourceMatch(.SOUNDCLOUD, "5", cover: true)
    let merged = SourceSearchRules.merge([soundcloud, vk], query: "Get Lucky", only: nil, order: [.VK, .SOUNDCLOUD])
    expect(merged.count == 1 && merged.first?.provider == .VK, "общий поиск оставляет источник выше в порядке пользователя")
    let separate = SourceSearchRules.merge([soundcloud, vk], query: "Get Lucky", only: .VK, order: [.VK, .SOUNDCLOUD])
    expect(separate.count == 2, "поиск одного источника не склеивает разные загрузки")
}
