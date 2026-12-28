import Foundation

func testBackupStaging(fixture: URL, database: Data) throws {
    section("Предпросмотр и откат резервной копии")
    let fm = FileManager.default
    let scratch = fm.temporaryDirectory.appendingPathComponent("test-" + UUID().uuidString)
    try fm.createDirectory(at: scratch, withIntermediateDirectories: false)
    defer { try? fm.removeItem(at: scratch) }

    expect((try? BackupContents(url: fixture, temporaryDirectory: scratch)) == nil,
           "Отказ от Android-архива с выходом за пределы shared_prefs")
    let sanitized = scratch.appendingPathComponent("valid.backup")
    let input = try ZipReader(url: fixture)
    let output = try ZipWriter(url: sanitized)
    for entry in input.entries where !entry.name.contains("..") {
        try output.add(name: entry.name, data: input.data(for: entry))
    }
    try output.finish()
    let stage = try BackupContents(url: sanitized, temporaryDirectory: scratch)
    expect(stage.shared["friends"]?["name"] != nil, "Предпросмотр не требует установки настроек")
    expect(stage.coverCount == 1, "Отдельный каталог обложек")
    let live = scratch.appendingPathComponent("live")
    try fm.createDirectory(at: live, withIntermediateDirectories: false)
    let original = live.appendingPathComponent("before.png")
    try Data([1]).write(to: original)
    enum TestFailure: Error { case rollback }
    do {
        try stage.replacingCovers(at: live) { throw TestFailure.rollback }
        expect(false, "Сбой последней операции передан вызывающему коду")
    } catch TestFailure.rollback {
        expect(fm.fileExists(atPath: original.path), "Ошибка установки вернула старые обложки")
    }
    try stage.replacingCovers(at: live) {}
    expect(!fm.fileExists(atPath: original.path) && fm.fileExists(atPath: live.appendingPathComponent("cover_1.jpg").path),
           "Успешная замена не оставляет лишних обложек")

    func archive(_ extra: [(String, Data)]) throws -> URL {
        let url = scratch.appendingPathComponent(UUID().uuidString + ".backup")
        let writer = try ZipWriter(url: url)
        try writer.add(name: "settings.preferences_pb", data: PreferencesProto.encode([
            "innerTubeCookie": .string("synthetic"), "accountEmail": .string("synthetic@example.invalid"),
            "appThemePreset": .string("SATANIC")
        ]))
        try writer.add(name: "song.db", data: database)
        for (name, data) in extra { try writer.add(name: name, data: data) }
        try writer.finish()
        return url
    }
    let complete = try archive([])
    let noShared = try BackupContents(url: complete, temporaryDirectory: scratch)
    expect(noShared.shared.isEmpty && noShared.coverCount == 0, "Старая копия без SharedPreferences")
    expect(noShared.settings(clearYouTube: true) == ["appThemePreset": .string("SATANIC")], "Исключение сессии сохраняет тему")
    expect(noShared.settings(clearYouTube: false)["innerTubeCookie"] != nil, "Сессия остаётся при обычном переносе")

    func rejected(_ url: URL) -> Bool {
        do { _ = try BackupContents(url: url, temporaryDirectory: scratch); return false } catch { return true }
    }
    let empty = Data()
    for (name, payload) in [("song.db", database), ("covers/../other", empty), ("shared_prefs/.xml", empty),
                            ("shared_prefs/chat.xml", Data("<map><string name=\"a\">oops".utf8)),
                            ("shared_prefs/friends.xml", Data("<wrong/>".utf8))] {
        let url = try archive([(name, payload)])
        expect(rejected(url), "Отказ до замены данных: " + name)
    }
    let bad = try archive([("covers/last.png", Data([42]))])
    var bytes = try Data(contentsOf: bad)
    if let marker = bytes.range(of: Data([0x50, 0x4b, 0x01, 0x02]), options: .backwards) {
        bytes[marker.lowerBound + 16] ^= 1
        try bytes.write(to: bad)
        expect(rejected(bad), "CRC последней обложки проверен до установки")
        bytes[marker.lowerBound + 16] ^= 1
        bytes[marker.lowerBound + 24] ^= 1
        try bytes.write(to: bad)
        expect(rejected(bad), "Неверная распакованная длина")
    }
    let oversized = Data([0x0a] + Array(repeating: UInt8(0xff), count: 9) + [1])
    expect((try? PreferencesProto.decode(oversized)) == nil, "Некорректная длина protobuf не вызывает падения")
}
