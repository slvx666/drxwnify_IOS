import Foundation
import CryptoKit

/// Local progressive HLS streamer & cache (Android `HlsConcatDataSource.kt`).
/// Converts remote `.m3u8` playlists (VK / SoundCloud) into local progressive audio files (.m4a / .mp3),
/// which allows AVFoundation to expose discrete audio tracks and enables `MTAudioProcessingTap` (Equalizer) & silence skipping.
enum HlsStreamBridge {
    private static let cacheDir: URL = {
        let dir = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0].appendingPathComponent("hls_stream", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }()

    private static func cacheFileURL(for url: URL, isMp3: Bool) -> URL {
        let digest = Insecure.SHA1.hash(data: Data(url.absoluteString.utf8))
        let hash = digest.map { String(format: "%02x", $0) }.joined()
        let ext = isMp3 ? "mp3" : "m4a"
        return cacheDir.appendingPathComponent("\(hash).\(ext)")
    }

    /// Превращает удалённый HLS поток в локальный прогрессивный файл для плеера.
    static func prepare(stream: AudioStream) async -> AudioStream {
        guard stream.isHLS || Equalizer.isHls(stream.url) else { return stream }

        let isMp3 = stream.mimeType.contains("mpeg") || stream.url.absoluteString.contains(".mp3")
        let target = cacheFileURL(for: stream.url, isMp3: isMp3)

        // Если файл уже скачан и не пустой — сразу отдаём локальный URL
        if FileManager.default.fileExists(atPath: target.path),
           let attr = try? FileManager.default.attributesOfItem(atPath: target.path),
           let size = (attr[.size] as? NSNumber)?.intValue, size > 10000 {
            var localStream = stream
            localStream.url = target
            localStream.isHLS = false
            return localStream
        }

        // Скачиваем и склеиваем сегменты
        let temp = target.deletingPathExtension().appendingPathExtension("part")
        try? FileManager.default.removeItem(at: temp)

        do {
            let bytes = try await HLSDownloader.download(stream.url, headers: stream.headers, to: temp) { _ in }
            if bytes > 1000 {
                try? FileManager.default.removeItem(at: target)
                try FileManager.default.moveItem(at: temp, to: target)
                var localStream = stream
                localStream.url = target
                localStream.isHLS = false
                AudioDiagnostics.shared.log("HLS", "HLS stream bridged to local file (\(bytes / 1024) KB)")
                return localStream
            }
        } catch {
            try? FileManager.default.removeItem(at: temp)
            AudioDiagnostics.shared.log("HLS_WARN", "Failed to bridge HLS: \(error.localizedDescription); falling back to remote")
        }

        return stream
    }
}
