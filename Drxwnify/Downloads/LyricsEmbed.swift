import Foundation
import AVFoundation
import GRDB

enum LyricsEmbed {
    static func text(for track: Track, database: AppDatabase) -> String? {
        guard let row = try? database.pool.read({ try Row.fetchOne($0, sql: "SELECT lyrics, provider FROM lyrics WHERE id = ?", arguments: [track.id]) }) else { return nil }
        let lyrics: String = row["lyrics"]
        let provider: String = row["provider"]
        guard !lyrics.isEmpty, lyrics != Lyrics.notFound else { return nil }
        let picked = UserDefaults(suiteName: "lyrics_picks")?.bool(forKey: track.id) ?? false
        return picked || provider == "LrcLib" ? lyrics : nil
    }

    static func embed(_ lyrics: String, in url: URL) async {
        switch url.pathExtension.lowercased() {
        case "mp3":
            guard var audio = try? Data(contentsOf: url), !audio.isEmpty else { return }
            if audio.count >= 10, audio.prefix(3) == Data("ID3".utf8) {
                let size = Int(audio[6] & 0x7F) << 21 | Int(audio[7] & 0x7F) << 14 | Int(audio[8] & 0x7F) << 7 | Int(audio[9] & 0x7F)
                if 10 + size < audio.count { audio = Data(audio.dropFirst(10 + size)) }
            }
            let stripped = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".mp3")
            try? audio.write(to: stripped)
            ID3TagWriter.write(to: stripped, title: "", artist: "", album: nil, artworkJPEG: nil, lyrics: lyrics)
            if let tagged = try? Data(contentsOf: stripped) { try? tagged.write(to: url, options: .atomic) }
            try? FileManager.default.removeItem(at: stripped)
        case "m4a", "mp4":
            await embedM4A(lyrics, in: url)
        default:
            break
        }
    }

    private static func embedM4A(_ lyrics: String, in url: URL) async {
        let asset = AVAsset(url: url)
        guard let exporter = AVAssetExportSession(asset: asset, presetName: AVAssetExportPresetPassthrough) else { return }
        let item = AVMutableMetadataItem()
        item.keySpace = .iTunes
        item.key = AVMetadataKey.iTunesMetadataKeyLyrics as NSString
        item.value = lyrics as NSString
        exporter.metadata = (asset.metadata + [item])
        exporter.outputFileType = .m4a
        let output = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".m4a")
        exporter.outputURL = output
        await withCheckedContinuation { continuation in
            exporter.exportAsynchronously { continuation.resume() }
        }
        if exporter.status == .completed {
            try? FileManager.default.removeItem(at: url)
            try? FileManager.default.moveItem(at: output, to: url)
        } else {
            try? FileManager.default.removeItem(at: output)
        }
    }
}
