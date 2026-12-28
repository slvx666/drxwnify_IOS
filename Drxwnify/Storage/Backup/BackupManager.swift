import Foundation

/// Резервная копия в формате Android (SYS-200, SYS-201; `spec/CRITICAL.md` §4.1).
///
/// ZIP с записями `settings.preferences_pb`, `song.db`, `shared_prefs/<имя>.xml`, `covers/<файл>`.
final class BackupManager {
    static let settingsEntry = BackupContents.settingsEntry
    static let databaseEntry = BackupContents.databaseEntry
    static let prefsPrefix = BackupContents.prefsPrefix
    static let coversPrefix = BackupContents.coversPrefix

    struct Summary {
        var schemaVersion = 0
        var counts: [String: Int] = [:]
        var settingsCount = 0
        var sharedFiles: [String] = []
        var covers = 0
        var accounts: [String] = []
        var hasFriendsKey = false
        var youTubeAccount: String?
        var hasYouTubeSession = false
    }

    struct Preview: Identifiable {
        let id = UUID()
        let contents: BackupContents
        var summary: Summary
    }

    private let operation = NSLock()
    private let prefs: Prefs
    private let database: AppDatabase

    private let choices: VkLibraryChoices

    init(prefs: Prefs, database: AppDatabase, choices: VkLibraryChoices) {
        self.choices = choices
        self.prefs = prefs
        self.database = database
    }

    /// Папка обложек своих плейлистов (Android: `filesDir/playlist_covers`).
    static var coversDirectory: URL {
        let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("playlist_covers", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    /// Parse and validate the entire archive, including the last cover, before offering to install it.
    func preview(from url: URL) throws -> Preview {
        let staged = try BackupContents(url: url)
        let info = try AppDatabase.inspect(staged.database)
        guard info.version >= AppDatabase.schemaVersion else { throw DatabaseError2.schemaTooOld(info.version) }
        var summary = Summary()
        summary.schemaVersion = info.version
        summary.counts = info.counts
        summary.settingsCount = staged.settings.count
        summary.sharedFiles = staged.shared.keys.sorted()
        summary.covers = staged.coverCount
        fillAccounts(&summary, settings: staged.settings, friends: staged.shared["friends"] ?? [:])
        return Preview(contents: staged, summary: summary)
    }

    @discardableResult
    func restore(from url: URL, clearAuthData: Bool = false) throws -> Summary {
        try restore(preview(from: url), clearAuthData: clearAuthData)
    }

    @discardableResult
    func restore(_ preview: Preview, clearAuthData: Bool) throws -> Summary {
        operation.lock()
        defer { operation.unlock() }
        return try choices.replacingLibrary { try install(preview, clearAuthData: clearAuthData) }
    }

    private func install(_ preview: Preview, clearAuthData: Bool) throws -> Summary {
        let staged = preview.contents
        let settings = staged.settings(clearYouTube: clearAuthData)
        let previous = prefs.settings.allValues()
        let oldShared = Dictionary(uniqueKeysWithValues: prefs.sharedFileNames.map { ($0, prefs.shared($0).allValues()) })
        let affected = Set(oldShared.keys).union(staged.shared.keys)
        let oldYouTube = Self.youTubeSession()

        try staged.replacingCovers(at: Self.coversDirectory) {
            do {
                // Keep each store object alive: ChatHub and other services observe these instances.
                try prefs.settings.replaceForRestore(settings)
                for name in affected {
                    try prefs.shared(name).replaceForRestore(staged.shared[name] ?? [:])
                }
                try Self.applyYouTube(settings)
                // SQLite is last. A failed backup transaction leaves the original database intact.
                try database.replace(withFileAt: staged.database)
            } catch {
                prefs.settings.replaceAll(previous)
                for name in affected { prefs.shared(name).replaceAll(oldShared[name] ?? [:]) }
                try? Self.applyYouTube(oldYouTube)
                throw error
            }
        }
        var summary = preview.summary
        summary.settingsCount = settings.count
        fillAccounts(&summary, settings: settings, friends: staged.shared["friends"] ?? [:])
        return summary
    }

    /// The iOS login form keeps its live YouTube session outside the Android preference suite.
    private static func youTubeSession() -> [String: PrefValue] {
        guard let cookies = YouTubeAuth.cookies, !cookies.isEmpty else { return [:] }
        let values = ["innerTubeCookie": cookies, "visitorData": YouTubeAuth.savedVisitorData ?? "",
                      "dataSyncId": YouTubeAuth.savedDataSyncId ?? "", "accountName": YouTubeAuth.accountName,
                      "accountEmail": YouTubeAuth.accountEmail, "accountChannelHandle": YouTubeAuth.channelHandle]
        return values.filter { !$0.value.isEmpty }.mapValues(PrefValue.string)
    }

    private static func applyYouTube(_ values: [String: PrefValue]) throws {
        func text(_ key: String) -> String? { values[key].flatMap(String.fromPref) }
        YouTubeAuth.logout()
        if let cookies = text("innerTubeCookie"), !cookies.isEmpty {
            YouTubeAuth.saveSession(cookies: cookies, visitorData: text("visitorData"), dataSyncId: text("dataSyncId"))
            YouTubeAuth.saveAccountInfo(name: text("accountName") ?? "", email: text("accountEmail") ?? "",
                                        channelHandle: text("accountChannelHandle") ?? "")
            guard YouTubeAuth.cookies == cookies else { throw CocoaError(.fileWriteUnknown) }
        } else if YouTubeAuth.cookies != nil { throw CocoaError(.fileWriteUnknown) }
    }

    private func exportSettings() -> [String: PrefValue] {
        var settings = prefs.settings.allValues()
        for key in BackupContents.sessionKeys { settings.removeValue(forKey: key) }
        settings.merge(Self.youTubeSession(), uniquingKeysWith: { _, live in live })
        return settings
    }

    // MARK: Создание

    /// Пишет копию во временный файл и возвращает его адрес. Вызывать не с главного потока.
    func create() throws -> URL {
        operation.lock()
        defer { operation.unlock() }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyyMMddHHmmss"
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("Drxwnify_\(formatter.string(from: Date())).backup")

        let snapshot = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".db")
        var saved = false
        defer {
            try? FileManager.default.removeItem(at: snapshot)
            if !saved { try? FileManager.default.removeItem(at: url) }
        }
        let zip = try ZipWriter(url: url)
        try zip.add(name: Self.settingsEntry, data: PreferencesProto.encode(exportSettings()))
        try database.snapshot(to: snapshot)
        try zip.add(name: Self.databaseEntry, fileAt: snapshot)
        let vk = choices.backupValues()
        for name in prefs.sharedFileNames {
            let values = vk[name] ?? prefs.shared(name).allValues()
            if values.isEmpty { continue }
            try zip.add(name: Self.prefsPrefix + name + ".xml", data: AndroidPrefsXML.encode(values))
        }
        let files = (try? FileManager.default.contentsOfDirectory(at: Self.coversDirectory, includingPropertiesForKeys: nil)) ?? []
        for file in files where !file.hasDirectoryPath {
            try zip.add(name: Self.coversPrefix + file.lastPathComponent, fileAt: file)
        }
        try zip.finish()
        saved = true
        return url
    }

    // MARK: Сводка

    /// Что сейчас лежит в приложении.
    func currentSummary() -> Summary {
        var summary = Summary()
        summary.schemaVersion = AppDatabase.schemaVersion
        summary.counts = database.counts()
        summary.settingsCount = prefs.settings.allValues().count
        summary.sharedFiles = prefs.sharedFileNames.filter { !prefs.shared($0).isEmpty }
        summary.covers = ((try? FileManager.default.contentsOfDirectory(atPath: Self.coversDirectory.path)) ?? []).count
        fillAccounts(&summary, settings: exportSettings(), friends: prefs.shared("friends").allValues())
        return summary
    }

    private func fillAccounts(_ summary: inout Summary, settings: [String: PrefValue], friends: [String: PrefValue]) {
        func value(_ key: String) -> String? {
            guard let text = settings[key].flatMap(String.fromPref), !text.isEmpty else { return nil }
            return text
        }
        let services = [("spotifySpDc", "Spotify"), ("yandexAccessToken", "Яндекс Музыка"), ("vkAccessToken", "VK"),
                        ("innerTubeCookie", "YouTube"), ("lastfmSession", "Last.fm")]
        summary.accounts = services.compactMap { key, title in value(key) == nil ? nil : title }
        summary.hasFriendsKey = !(friends["sk"].flatMap(String.fromPref) ?? "").isEmpty
        summary.hasYouTubeSession = value("innerTubeCookie") != nil
        summary.youTubeAccount = summary.hasYouTubeSession ? value("accountName") ?? value("accountChannelHandle") : nil
    }
}
