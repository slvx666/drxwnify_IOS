import Foundation

/// A verified private copy of the input. File Provider URLs can expire or change between
/// picking a file, previewing its contents and confirming the restore.
final class BackupContents {
    static let settingsEntry = "settings.preferences_pb"
    static let databaseEntry = "song.db"
    static let prefsPrefix = "shared_prefs/"
    static let coversPrefix = "covers/"

    let directory: URL
    let database: URL
    let covers: URL
    let settings: [String: PrefValue]
    let shared: [String: [String: PrefValue]]
    let coverCount: Int

    private static func safeName(_ name: String) -> Bool {
        !name.isEmpty && name != "." && name != ".." && !name.contains("/") && !name.contains("\\")
            && !name.utf8.contains(0) && name.utf8.count <= 255
    }

    init(url: URL, temporaryDirectory: URL = FileManager.default.temporaryDirectory) throws {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        let zip = try ZipReader(url: url)
        let fm = FileManager.default
        let root = temporaryDirectory.appendingPathComponent("restore-" + UUID().uuidString, isDirectory: true)
        let db = root.appendingPathComponent(Self.databaseEntry)
        let art = root.appendingPathComponent("covers", isDirectory: true)
        var keep = false
        defer { if !keep { try? fm.removeItem(at: root) } }
        try fm.createDirectory(at: art, withIntermediateDirectories: true)
        var settings: [String: PrefValue]?
        var shared: [String: [String: PrefValue]] = [:]
        var coverCount = 0
        var unpacked = 0, metadata = 0
        var names = Set<String>()

        for entry in zip.entries where !entry.isDirectory {
            let name = entry.name
            guard names.insert(name.lowercased()).inserted else { throw ZipError.badEntry(name) }
            unpacked += entry.uncompressedSize
            guard unpacked <= 4 * 1024 * 1024 * 1024 else { throw ZipError.badEntry(name) }
            if name == Self.settingsEntry || name.hasPrefix(Self.prefsPrefix) {
                metadata += entry.uncompressedSize
                guard metadata <= 128 * 1024 * 1024 else { throw ZipError.badEntry(name) }
            }
            if name == Self.settingsEntry {
                settings = try PreferencesProto.decode(try zip.data(for: entry))
            } else if name == Self.databaseEntry {
                guard entry.uncompressedSize > 0 else { throw ZipError.badEntry(name) }
                try zip.extract(entry, to: db)
            } else if name.hasPrefix(Self.coversPrefix) {
                let file = String(name.dropFirst(Self.coversPrefix.count))
                guard Self.safeName(file) else { throw ZipError.badEntry(name) }
                try zip.extract(entry, to: art.appendingPathComponent(file))
                coverCount += 1
            } else if name.hasPrefix(Self.prefsPrefix) {
                let file = String(name.dropFirst(Self.prefsPrefix.count))
                guard file.hasSuffix(".xml"), Self.safeName(file), Self.safeName(String(file.dropLast(4))) else {
                    throw ZipError.badEntry(name)
                }
                shared[String(file.dropLast(4))] = try AndroidPrefsXML.decodeChecked(try zip.data(for: entry))
            } else {
                // Check the CRC of future entries too. Never use an unknown path as a destination.
                try zip.read(entry) { _ in }
            }
        }
        guard let settings else { throw ZipError.badEntry(Self.settingsEntry) }
        guard fm.fileExists(atPath: db.path) else { throw ZipError.badEntry(Self.databaseEntry) }
        self.directory = root
        self.database = db
        self.covers = art
        self.settings = settings
        self.shared = shared
        self.coverCount = coverCount
        keep = true
    }

    deinit { try? FileManager.default.removeItem(at: directory) }

    static let sessionKeys = ["innerTubeCookie", "visitorData", "dataSyncId", "accountName", "accountEmail", "accountChannelHandle"]

    func settings(clearYouTube: Bool) -> [String: PrefValue] {
        clearYouTube ? settings.filter { !Self.sessionKeys.contains($0.key) } : settings
    }

    /// Keep the previous covers until the last fallible operation (SQLite backup) commits.
    func replacingCovers(at live: URL, install: () throws -> Void) throws {
        let fm = FileManager.default
        let previous = live.deletingLastPathComponent().appendingPathComponent("old-covers-" + UUID().uuidString)
        let hadCovers = fm.fileExists(atPath: live.path)
        if hadCovers { try fm.moveItem(at: live, to: previous) }
        var installed = false
        do {
            try fm.moveItem(at: covers, to: live)
            installed = true
            try install()
        } catch {
            if installed { try fm.moveItem(at: live, to: covers) }
            if hadCovers { try fm.moveItem(at: previous, to: live) }
            throw error
        }
        if hadCovers { try? fm.removeItem(at: previous) }
    }
}
