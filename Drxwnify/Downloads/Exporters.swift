import SwiftUI
import UIKit
import Nuke

/// Экспорт плейлиста (DL-016, CRITICAL §4.2): CSV `Title,Artist,Album,YouTube Video ID` и M3U с `#EXTINF` и `#YTM:<id>`.
enum PlaylistExporter {
    private static func quote(_ s: String) -> String { "\"" + s.replacingOccurrences(of: "\"", with: "\"\"") + "\"" }

    static func csv(_ tracks: [Track]) -> String {
        var out = "Title,Artist,Album,YouTube Video ID\n"
        for t in tracks {
            out += quote(t.title) + "," + quote(t.artists.map { $0.name }.joined(separator: "; ")) + ","
                + quote(t.albumName ?? "") + "," + t.id + "\n"
        }
        return out
    }

    static func m3u(_ tracks: [Track]) -> String {
        var out = "#EXTM3U\n"
        for t in tracks {
            out += "#EXTINF:\(t.durationMs / 1000),\(t.artists.map { $0.name }.joined(separator: " - ")) - \(t.title)\n"
            out += "#YTM:\(t.id)\n"
        }
        return out
    }

    static func file(_ text: String, name: String, ext: String) -> URL? {
        let safe = name.components(separatedBy: CharacterSet(charactersIn: "/\\:?%*|\"<>")).joined(separator: "_")
        let url = FileManager.default.temporaryDirectory.appendingPathComponent((safe.isEmpty ? "Drxwnify" : safe) + "." + ext)
        do { try text.write(to: url, atomically: true, encoding: .utf8) } catch { return nil }
        return url
    }
}

extension DownloadManager {
    /// Копии скачанных файлов с понятными именами «Исполнитель - Название.ext» и встроенными ID3v2.3 тегами/обложкой (для MP3).
    func exportCopies(_ tracks: [Track]) -> [URL] {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("export", isDirectory: true)
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        var out: [URL] = []
        for t in tracks {
            guard let src = fileURL(t.id) else { continue }
            let base = "\(t.artistNames) - \(t.title)".components(separatedBy: CharacterSet(charactersIn: "/\\:?%*|\"<>")).joined(separator: "_")
            let ext = src.pathExtension.lowercased()
            let dst = dir.appendingPathComponent(String(base.prefix(120)) + "." + src.pathExtension)
            if (try? FileManager.default.copyItem(at: src, to: dst)) != nil {
                if ext == "mp3" {
                    let jpeg = Self.cachedCoverJPEG(for: t.artworkUrl)
                    ID3TagWriter.write(to: dst, title: t.title, artist: t.artistNames, album: t.albumName, artworkJPEG: jpeg)
                }
                out.append(dst)
            }
        }
        return out
    }

    private static func cachedCoverJPEG(for rawURL: String?) -> Data? {
        for u in SpotifyImageCDN.candidates(SpotifyImageCDN.large(rawURL)) + SpotifyImageCDN.candidates(rawURL) {
            if let img = ImagePipeline.shared.cache.cachedImage(for: ImageRequest(url: u))?.image,
               let data = img.jpegData(compressionQuality: 0.85) {
                return data
            }
        }
        return nil
    }
}

/// Сохранить файлы в «Файлы» (UIDocumentPicker в режиме экспорта).
struct ExportToFiles: UIViewControllerRepresentable {
    let urls: [URL]

    func makeUIViewController(context: Context) -> UIDocumentPickerViewController {
        UIDocumentPickerViewController(forExporting: urls, asCopy: true)
    }

    func updateUIViewController(_ controller: UIDocumentPickerViewController, context: Context) {}
}
