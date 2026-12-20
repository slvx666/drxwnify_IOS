import Foundation

private func id3Frame(_ wanted: String, in data: Data) -> Data? {
    guard data.count >= 10, data.prefix(3) == Data("ID3".utf8) else { return nil }
    let bytes = [UInt8](data)
    let tagSize = Int(bytes[6]) << 21 | Int(bytes[7]) << 14 | Int(bytes[8]) << 7 | Int(bytes[9])
    let end = min(data.count, 10 + tagSize)
    var offset = 10
    while offset + 10 <= end {
        guard let id = String(data: data.subdata(in: offset..<(offset + 4)), encoding: .ascii) else { return nil }
        let size = bytes[offset + 4..<offset + 8].reduce(0) { ($0 << 8) | Int($1) }
        let payloadStart = offset + 10
        let payloadEnd = payloadStart + size
        guard payloadEnd <= end else { return nil }
        if id == wanted { return data.subdata(in: payloadStart..<payloadEnd) }
        offset = payloadEnd
    }
    return nil
}

private func id3Text(_ id: String, in data: Data) -> String? {
    guard let payload = id3Frame(id, in: data), payload.first == 0x01 else { return nil }
    return String(data: payload.dropFirst(), encoding: .utf16)
}

func testPlaybackMetadata() {
    section("ID3v2.3 и SponsorBlock")

    let mp3 = FileManager.default.temporaryDirectory.appendingPathComponent("drxwnify-id3-test.mp3")
    let audio = Data([0xFF, 0xFB, 0x90, 0x64] + (0..<28).map { UInt8($0) })
    try? audio.write(to: mp3)
    let jpeg = Data([0xFF, 0xD8, 0xFF] + (0..<300).map { UInt8($0 & 0xFF) } + [0xFF, 0xD9])
    ID3TagWriter.write(to: mp3, title: "Песня № 1", artist: "Исполнитель Ё", album: "Альбом", artworkJPEG: jpeg, lyrics: "Первая строка\nВторая строка")

    let tagged = try? Data(contentsOf: mp3)
    expect(tagged?.prefix(3) == Data("ID3".utf8), "MP3 начинается с ID3")
    expect(tagged?[3] == 3 && tagged?[4] == 0, "версия тега ID3v2.3.0")
    expect(id3Text("TIT2", in: tagged ?? Data()) == "Песня № 1", "TIT2 сохраняет кириллицу")
    expect(id3Text("TPE1", in: tagged ?? Data()) == "Исполнитель Ё", "TPE1 сохраняет исполнителя")
    expect(id3Frame("TALB", in: tagged ?? Data()) != nil && id3Text("TALB", in: tagged ?? Data()) == "Альбом", "TALB сохраняет альбом")
    expect(id3Frame("USLT", in: tagged ?? Data()) != nil, "USLT сохраняет текст песни")
    expect(id3Frame("APIC", in: tagged ?? Data())?.suffix(jpeg.count) == jpeg, "APIC сохраняет JPEG целиком")
    expect(tagged?.suffix(audio.count) == audio, "аудиоданные после тега не изменены")
    if let tagged = tagged {
        let bytes = [UInt8](tagged)
        let declaredSize = Int(bytes[6]) << 21 | Int(bytes[7]) << 14 | Int(bytes[8]) << 7 | Int(bytes[9])
        expect(declaredSize == tagged.count - audio.count - 10, "размер ID3 соответствует всем фреймам")
        expect(bytes[6...9].allSatisfy { ($0 & 0x80) == 0 }, "размер ID3 записан четырьмя syncsafe-байтами")
    }

    ID3TagWriter.write(to: mp3, title: "Новое название", artist: "Исполнитель Ё", album: nil, artworkJPEG: nil)
    let rewritten = try? Data(contentsOf: mp3)
    expect(id3Text("TIT2", in: rewritten ?? Data()) == "Новое название", "повторная запись заменяет название")
    expect(id3Frame("TALB", in: rewritten ?? Data()) == nil, "удалённый альбом не остаётся в теге")
    expect(id3Frame("APIC", in: rewritten ?? Data()) == nil, "старая обложка не дублируется")
    expect(rewritten?.suffix(audio.count) == audio, "повторная запись не портит аудио")
    try? FileManager.default.removeItem(at: mp3)

    let suite = "drxwnify.tests.sponsorblock.\(UUID().uuidString)"
    let settings = TypedStore(suiteName: suite)
    defer { UserDefaults().removePersistentDomain(forName: suite) }
    expect(SponsorBlockManager.activeCategories(settings: settings) == Set(["music_offtopic"]), "SponsorBlock: категория по умолчанию")
    SponsorBlockManager.setActiveCategories(Set(["intro", "sponsor"]), settings: settings)
    expect(settings.get(PK.sponsorBlockCategories) == "sponsor,intro", "SponsorBlock: порядок категорий как Android")

    let manager = SponsorBlockManager.shared
    let sponsor = SponsorBlockManager.Segment(category: "sponsor", startSeconds: 10, endSeconds: 20, actionType: "skip")
    let outro = SponsorBlockManager.Segment(category: "outro", startSeconds: 30, endSeconds: 40, actionType: "skip")
    let segments = [sponsor, outro]
    expect(manager.segmentToSkip(at: 9.99, in: segments) == nil, "SponsorBlock: до начала не пропускает")
    expect(manager.segmentToSkip(at: 10, in: segments) == sponsor, "SponsorBlock: начало сегмента пропускается")
    expect(manager.segmentToSkip(at: 15, in: segments) == sponsor, "SponsorBlock: середина сегмента пропускается")
    expect(manager.segmentToSkip(at: 19.74, in: segments) == sponsor, "SponsorBlock: пропуск до последних 0,25 с")
    expect(manager.segmentToSkip(at: 19.75, in: segments) == nil, "SponsorBlock: конец не зацикливает перемотку")
    expect(manager.segmentToSkip(at: 20, in: segments) == nil, "SponsorBlock: после сегмента не пропускает")
    expect(manager.segmentToSkip(at: 35, in: segments) == outro, "SponsorBlock: следующий сегмент независим")

    let playlist = PlaybackRecoveryRules.isAudioPlaylist
    expect(playlist(Data("#EXTM3U\r\n#EXTINF:5,\r\npart.ts".utf8)), "HLS media playlist")
    expect(playlist(Data("#EXTM3U\n#EXT-X-STREAM-INF:BANDWIDTH=128000\na.m3u8".utf8)), "HLS master playlist")
    expect(!playlist(Data("#EXTM3U\n#EXTINF:5,".utf8)), "HLS without audio segments")
    expect(!playlist(Data("<html>error</html>".utf8)), "HTTP 200 error page")
    expect(PlaybackRecoveryRules.isNetworkError(URLError(.networkConnectionLost)), "обрыв соединения — сетевая ошибка")
    expect(PlaybackRecoveryRules.isNetworkError(URLError(.notConnectedToInternet)), "отсутствие сети — сетевая ошибка")
    expect(!PlaybackRecoveryRules.isNetworkError(URLError(.badServerResponse)), "ответ сервера не маскируется под обрыв сети")
    expect(!PlaybackRecoveryRules.isNetworkError(URLError(.cancelled)), "ручная отмена не запускает восстановление")
    expect(PlaybackRecoveryRules.shouldResumeAfterNetworkRestore(wantsPlay: true), "после сети продолжается запрошенная игра")
    expect(!PlaybackRecoveryRules.shouldResumeAfterNetworkRestore(wantsPlay: false), "пауза сохраняется после восстановления сети")
}
