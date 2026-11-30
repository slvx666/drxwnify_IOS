import Foundation

func testLyricsMatch() {
    section("Совпадение текстов LrcLib")
    expect(LyricsMatch.isSameSong(candidateTitle: "Get Lucky", candidateArtist: "Daft Punk",
                                  title: "Get Lucky (Radio Edit)", artists: ["Daft Punk", "Pharrell Williams"]), "версия и второй исполнитель принимаются")
    expect(!LyricsMatch.isSameSong(candidateTitle: "Get Lucky", candidateArtist: "DJ Hamida",
                                   title: "Get Lucky", artists: ["Daft Punk"]), "одинаковое название другого исполнителя отклоняется")
    expect(!LyricsMatch.isSameSong(candidateTitle: "Lucky You", candidateArtist: "Daft Punk",
                                   title: "Get Lucky", artists: ["Daft Punk"]), "другая песня того же исполнителя отклоняется")
    expect(!LyricsMatch.isSameSong(candidateTitle: "", candidateArtist: "Daft Punk",
                                   title: "Get Lucky", artists: ["Daft Punk"]), "пустые метаданные отклоняются")
}
