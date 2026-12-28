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

    expect(PlaybackRecoveryRules.action(offline: true, retried: true, elapsed: 640) == .waitForNetwork, "Офлайн очередь сохраняется")
    expect(PlaybackRecoveryRules.action(offline: false, retried: false, elapsed: 5) == .retry, "Сбой одного хоста не останавливает очередь")
    expect(PlaybackRecoveryRules.action(offline: false, retried: true, elapsed: 10) == .finish, "Нет бесконечных повторов")
    expect(PlaybackRecoveryRules.action(offline: false, retried: false, elapsed: 30) == .finish, "Общий предел ожидания")
    expect(!PlaybackRecoveryRules.shouldAdvance(requested: false, enabled: true, failures: 1, count: 2), "Пауза не отменяется")
    expect(!PlaybackRecoveryRules.shouldAdvance(requested: true, enabled: true, failures: 2, count: 2), "Нет зацикливания нерабочей очереди")
    expect(PlaybackRecoveryRules.shouldAdvance(requested: true, enabled: true, failures: 1, count: 2), "Продолжение очереди")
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

    section("TransportAudio (MPEG-TS / контейнер)")
    expect(TransportAudio.preferredExtension(mimeType: "application/vnd.apple.mpegurl", url: URL(string: "https://example.com/index.m3u8")!) == "m4a", "mpegurl не определяется как mp3")
    expect(TransportAudio.preferredExtension(mimeType: "audio/mpeg", url: URL(string: "https://example.com/a")!) == "mp3", "audio/mpeg определяется как mp3")
    expect(TransportAudio.preferredExtension(mimeType: "audio/flac", url: URL(string: "https://example.com/a")!) == "flac", "audio/flac определяется как flac")
    expect(TransportAudio.preferredExtension(mimeType: "audio/aac", url: URL(string: "https://example.com/a")!) == "aac", "audio/aac определяется как aac")
    expect(TransportAudio.detectExtension(Data([0, 0, 0, 24] + Array("ftypisom".utf8))) == "m4a", "fMP4 определяется как m4a")
    expect(TransportAudio.detectExtension(Data(Array("fLaC".utf8) + [0, 0, 0, 0])) == "flac", "FLAC определяется как flac")
    expect(TransportAudio.detectExtension(Data([0xFF, 0xFB, 0xE0, 0x00, 0x00])) == "mp3", "MP3 определяется как mp3")
    expect(TransportAudio.detectExtension(Data([0xFF, 0xF1, 0x50, 0x80, 0x00])) == "aac", "ADTS AAC определяется как aac")
    expect(TransportAudio.detectExtension(Data([0xAA, 0x58, 0xFF, 0xCC, 0x01, 0x02, 0x03, 0x04])) == nil, "повреждённый файл отклоняется")

    func makeTSPacket(pid: Int, pusi: Bool = false, cc: Int = 0, discontinuity: Bool = false, payload: [UInt8]) -> [UInt8] {
        var packet = [UInt8](repeating: 0xFF, count: 188)
        packet[0] = 0x47
        packet[1] = UInt8((pusi ? 0x40 : 0) | ((pid >> 8) & 0x1F))
        packet[2] = UInt8(pid & 0xFF)
        let padNeeded = 184 - payload.count
        if padNeeded > 0 {
            packet[3] = UInt8(0x30 | (cc & 0x0F))
            packet[4] = UInt8(padNeeded - 1)
            if padNeeded > 1 {
                packet[5] = discontinuity ? 0x80 : 0x00
                for j in 6..<(4 + padNeeded) { packet[j] = 0xFF }
            }
            let start = 4 + padNeeded
            for j in 0..<payload.count { packet[start + j] = payload[j] }
        } else {
            packet[3] = UInt8(0x10 | (cc & 0x0F))
            for j in 0..<payload.count { packet[4 + j] = payload[j] }
        }
        return packet
    }

    func makePES(_ body: [UInt8]) -> [UInt8] {
        let len = body.count + 3
        return [0x00, 0x00, 0x01, 0xC0, UInt8((len >> 8) & 0xFF), UInt8(len & 0xFF), 0x80, 0x00, 0x00] + body
    }

    let mp3Payload: [UInt8] = [0xFF, 0xFB, 0xE0, 0x00] + (0..<20).map { UInt8($0) }
    let aacPayload1: [UInt8] = [0xFF, 0xF1, 0x50, 0x80] + (0..<12).map { UInt8($0) }
    let aacPayload2: [UInt8] = [0xFF, 0xF1, 0x50, 0x80] + (0..<12).map { UInt8($0 + 16) }

    var tsMP3 = Data()
    tsMP3.append(contentsOf: makeTSPacket(pid: 0, pusi: true, cc: 0, payload: [0x00, 0x00, 0x00]))
    tsMP3.append(contentsOf: makeTSPacket(pid: 256, pusi: true, cc: 0, payload: makePES(mp3Payload)))
    let extractedMP3 = try? TransportAudio.extract(tsMP3)
    expect(extractedMP3?.fileExtension == "mp3" && extractedMP3?.data == Data(mp3Payload), "MPEG-TS с MP3 извлекается побайтно")

    var tsAAC = Data()
    tsAAC.append(contentsOf: makeTSPacket(pid: 256, pusi: true, cc: 7, payload: makePES(aacPayload1)))
    tsAAC.append(contentsOf: makeTSPacket(pid: 256, pusi: true, cc: 0, discontinuity: true, payload: makePES(aacPayload2)))
    let extractedAAC = try? TransportAudio.extract(tsAAC)
    expect(extractedAAC?.fileExtension == "aac" && extractedAAC?.data == Data(aacPayload1 + aacPayload2), "MPEG-TS с ADTS AAC и discontinuity извлекается")

    var tsBadCC = Data()
    tsBadCC.append(contentsOf: makeTSPacket(pid: 256, pusi: true, cc: 7, payload: makePES(aacPayload1)))
    tsBadCC.append(contentsOf: makeTSPacket(pid: 256, pusi: true, cc: 0, discontinuity: false, payload: makePES(aacPayload2)))
    var ccRejected = false
    do { _ = try TransportAudio.extract(tsBadCC) } catch { ccRejected = true }
    expect(ccRejected, "разрыв CC без discontinuity отклоняется")

    var tsStuffing = Data()
    tsStuffing.append(contentsOf: makeTSPacket(pid: 256, pusi: true, cc: 14, payload: makePES(mp3Payload)))
    var stuffing = [UInt8](repeating: 0xFF, count: 188)
    stuffing[0] = 0x47
    stuffing[1] = 0x01
    stuffing[2] = 0x00
    stuffing[3] = 0x3F // hasAdaptation | hasPayload, cc = 15
    stuffing[4] = 183  // adaptation field consumes all remaining 183 bytes
    stuffing[5] = 0x00
    tsStuffing.append(contentsOf: stuffing)
    tsStuffing.append(contentsOf: makeTSPacket(pid: 256, pusi: true, cc: 0, payload: makePES(mp3Payload)))
    let extractedStuffing = try? TransportAudio.extract(tsStuffing)
    expect(extractedStuffing?.fileExtension == "mp3" && extractedStuffing?.data == Data(mp3Payload + mp3Payload), "пустой stuffing-пакет сохраняет счётчик CC")

    var tsGarbage = Data()
    tsGarbage.append(contentsOf: makeTSPacket(pid: 256, pusi: true, cc: 0, payload: makePES([0xAA, 0xBB, 0xCC, 0xDD, 0xEE, 0xFF])))
    tsGarbage.append(contentsOf: makeTSPacket(pid: 0, pusi: true, cc: 0, payload: [0x00, 0x00]))
    var garbageRejected = false
    do { _ = try TransportAudio.extract(tsGarbage) } catch { garbageRejected = true }
    expect(garbageRejected, "неизвестное аудио внутри MPEG-TS отклоняется")
    expect((try? TransportAudio.extract(Data([0xFF, 0xFB, 0x90, 0x64]))) == nil, "обычный MP3 не считается MPEG-TS")
}

func testPlaybackDeadlines() async {
    do {
        let value = try await PlaybackRecoveryRules.withDeadline(seconds: 2) { 42 }
        expect(value == 42, "Быстрый ответ без ожидания таймера")
    } catch { expect(false, "Быстрый ответ источника") }
    let started = ProcessInfo.processInfo.systemUptime
    do {
        _ = try await PlaybackRecoveryRules.withDeadline(seconds: 0.05) {
            await withCheckedContinuation { continuation in
                DispatchQueue.global().asyncAfter(deadline: .now() + 2) { continuation.resume(returning: 1) }
            }
        }
        expect(false, "Медленный источник должен уступить место следующему")
    } catch {
        expect((error as? URLError)?.code == .timedOut && ProcessInfo.processInfo.systemUptime - started < 1.5,
               "Тайм-аут не ждёт завершения зависшего запроса")
    }
    let cancelled = Task {
        try await PlaybackRecoveryRules.withDeadline(seconds: 5) { try await Task.sleep(nanoseconds: 10_000_000_000) }
    }
    cancelled.cancel()
    do { try await cancelled.value; expect(false, "Ручная отмена") }
    catch { expect(error is CancellationError, "Ручная отмена не превращается в тайм-аут") }
}
