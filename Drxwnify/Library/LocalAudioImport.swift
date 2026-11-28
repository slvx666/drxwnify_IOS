import SwiftUI
import UniformTypeIdentifiers
import AVFoundation
import CommonCrypto
import GRDB

/// Импорт собственных аудиофайлов (Android 1.3.0–2.3.0 `LocalAudioImport.kt`):
/// выбор файлов через системный DocumentPicker, чтение метаданных через AVURLAsset,
/// сохранение в Application Support/local_audio и добавление в таблицу song базы song.db.
struct AudioDocumentPicker: UIViewControllerRepresentable {
    var onPick: ([URL]) -> Void
    var onCancel: () -> Void = {}

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeUIViewController(context: Context) -> UIDocumentPickerViewController {
        let picker: UIDocumentPickerViewController
        if #available(iOS 14.0, *) {
            picker = UIDocumentPickerViewController(forOpeningContentTypes: [.audio], asCopy: true)
        } else {
            picker = UIDocumentPickerViewController(documentTypes: ["public.audio"], in: .import)
        }
        picker.allowsMultipleSelection = true
        picker.delegate = context.coordinator
        return picker
    }

    func updateUIViewController(_ uiViewController: UIDocumentPickerViewController, context: Context) {}

    class Coordinator: NSObject, UIDocumentPickerDelegate {
        let parent: AudioDocumentPicker
        init(_ parent: AudioDocumentPicker) { self.parent = parent }

        func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
            parent.onPick(urls)
        }

        func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) {
            parent.onCancel()
        }
    }
}

enum LocalAudioImporter {
    /// Импортирует переданные URL аудиофайлов.
    @discardableResult
    static func importFiles(_ urls: [URL], database: AppDatabase, library: LibraryStore) async -> Int {
        let fileManager = FileManager.default
        let appSupport = fileManager.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        let audioDir = appSupport.appendingPathComponent("local_audio")
        let artworkDir = appSupport.appendingPathComponent("artwork")
        try? fileManager.createDirectory(at: audioDir, withIntermediateDirectories: true)
        try? fileManager.createDirectory(at: artworkDir, withIntermediateDirectories: true)

        var importedCount = 0

        for url in urls {
            let accessing = url.startAccessingSecurityScopedResource()
            defer { if accessing { url.stopAccessingSecurityScopedResource() } }

            let filename = url.lastPathComponent
            guard !filename.isEmpty else { continue }
            let destURL = audioDir.appendingPathComponent(filename)
            if fileManager.fileExists(atPath: destURL.path) {
                try? fileManager.removeItem(at: destURL)
            }
            do {
                try fileManager.copyItem(at: url, to: destURL)
            } catch {
                continue
            }

            let asset = AVURLAsset(url: destURL)
            let duration = Int(CMTimeGetSeconds(asset.duration))
            var title: String?
            var artist: String?
            var album: String?
            var artworkData: Data?

            for item in asset.commonMetadata {
                guard let key = item.commonKey?.rawValue else { continue }
                if key == AVMetadataKey.commonKeyTitle.rawValue {
                    title = item.stringValue
                } else if key == AVMetadataKey.commonKeyArtist.rawValue {
                    artist = item.stringValue
                } else if key == AVMetadataKey.commonKeyAlbumName.rawValue {
                    album = item.stringValue
                } else if key == AVMetadataKey.commonKeyArtwork.rawValue {
                    artworkData = item.dataValue
                }
            }

            let nameWithoutExt = url.deletingPathExtension().lastPathComponent
            if title == nil || title?.trimmingCharacters(in: .whitespaces).isEmpty == true {
                if nameWithoutExt.contains(" - ") {
                    let parts = nameWithoutExt.components(separatedBy: " - ")
                    artist = artist ?? parts[0].trimmingCharacters(in: .whitespaces)
                    title = parts.dropFirst().joined(separator: " - ").trimmingCharacters(in: .whitespaces)
                } else {
                    title = nameWithoutExt
                }
            }
            let finalTitle = title?.trimmingCharacters(in: .whitespaces).isEmpty == false ? title! : nameWithoutExt
            let finalArtist = artist?.trimmingCharacters(in: .whitespaces) ?? ""
            let finalAlbum = album

            let hash = sha1(destURL.lastPathComponent)
            let songId = "local:doc:" + String(hash.prefix(24))

            var artworkURLString: String? = nil
            if let data = artworkData {
                let artFile = artworkDir.appendingPathComponent(songId.replacingOccurrences(of: ":", with: "_") + ".jpg")
                try? data.write(to: artFile)
                artworkURLString = artFile.absoluteString
            }

            let now = SongStore.nowMs()
            let artwork = artworkURLString
            do {
                try await database.pool.write { db in
                    try db.execute(sql: """
                        INSERT INTO song (id, title, duration, thumbnailUrl, albumName, explicit, liked, totalPlayTime, inLibrary, isLocal, localPath)
                        VALUES (?, ?, ?, ?, ?, 0, 0, 0, ?, 1, ?)
                        ON CONFLICT(id) DO UPDATE SET title = excluded.title, duration = excluded.duration,
                            thumbnailUrl = COALESCE(excluded.thumbnailUrl, song.thumbnailUrl),
                            albumName = excluded.albumName, isLocal = 1, localPath = excluded.localPath
                        """, arguments: [songId, finalTitle, duration, artwork, finalAlbum, now, destURL.path])

                    if !finalArtist.isEmpty {
                        let artistObj = Track.Artist(id: nil, name: finalArtist)
                        let artId = SongStore.artistId(artistObj)
                        try db.execute(sql: "INSERT OR IGNORE INTO artist (id, name, lastUpdateTime) VALUES (?, ?, ?)",
                                       arguments: [artId, finalArtist, now])
                        try db.execute(sql: "INSERT OR IGNORE INTO song_artist_map (songId, artistId, position) VALUES (?, ?, 0)",
                                       arguments: [songId, artId])
                    }
                }
                importedCount += 1
            } catch {
                print("Failed to save local track: \(error)")
            }
        }

        await MainActor.run {
            library.changed()
        }
        return importedCount
    }

    private static func sha1(_ text: String) -> String {
        guard let data = text.data(using: .utf8) else { return UUID().uuidString }
        var digest = [UInt8](repeating: 0, count: Int(CC_SHA1_DIGEST_LENGTH))
        data.withUnsafeBytes { _ = CC_SHA1($0.baseAddress, CC_LONG(data.count), &digest) }
        return digest.map { String(format: "%02x", $0) }.joined()
    }
}
