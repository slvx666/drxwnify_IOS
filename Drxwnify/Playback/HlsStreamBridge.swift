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

    private static let cacheExtensions = ["m4a", "mp3", "aac"]

    private static func cacheHash(for url: URL) -> String {
        let digest = Insecure.SHA1.hash(data: Data(url.absoluteString.utf8))
        return digest.map { String(format: "%02x", $0) }.joined()
    }

    private static func cacheFileURL(hash: String, ext: String) -> URL {
        cacheDir.appendingPathComponent("\(hash).\(ext)")
    }

    private static func existingValidCache(hash: String) -> (url: URL, ext: String)? {
        for ext in cacheExtensions {
            let candidate = cacheFileURL(hash: hash, ext: ext)
            guard FileManager.default.fileExists(atPath: candidate.path),
                  let attr = try? FileManager.default.attributesOfItem(atPath: candidate.path),
                  let size = (attr[.size] as? NSNumber)?.intValue, size > 10000 else { continue }
            if TransportAudio.isTransportStreamFile(candidate) {
                do {
                    let normalized = try TransportAudio.normalizeFile(at: candidate)
                    let finalURL = cacheFileURL(hash: hash, ext: normalized.fileExtension)
                    if finalURL != candidate {
                        try? FileManager.default.removeItem(at: finalURL)
                        try FileManager.default.moveItem(at: candidate, to: finalURL)
                    }
                    return (finalURL, normalized.fileExtension)
                } catch {
                    try? FileManager.default.removeItem(at: candidate)
                    continue
                }
            }
            if let data = try? Data(contentsOf: candidate, options: .mappedIfSafe) {
                guard let detected = TransportAudio.detectExtension(data) else {
                    try? FileManager.default.removeItem(at: candidate)
                    continue
                }
                return (candidate, detected)
            }
        }
        return nil
    }

    /// Превращает удалённый HLS поток в локальный прогрессивный файл для плеера.
    static func prepare(stream: AudioStream) async -> AudioStream {
        guard stream.isHLS || Equalizer.isHls(stream.url) else { return stream }

        let hash = cacheHash(for: stream.url)
        if let cached = existingValidCache(hash: hash) {
            var localStream = stream
            localStream.url = cached.url
            localStream.mimeType = TransportAudio.mimeType(forExtension: cached.ext)
            localStream.isHLS = false
            return localStream
        }

        // Скачиваем, склеиваем сегменты и при необходимости извлекаем аудио из MPEG-TS.
        let temp = cacheFileURL(hash: hash, ext: "part")
        try? FileManager.default.removeItem(at: temp)

        do {
            let result = try await HLSDownloader.downloadAudio(stream.url, headers: stream.headers, to: temp) { _ in }
            if result.bytes > 1000 {
                let target = cacheFileURL(hash: hash, ext: result.fileExtension)
                try? FileManager.default.removeItem(at: target)
                try FileManager.default.moveItem(at: temp, to: target)
                var localStream = stream
                localStream.url = target
                localStream.mimeType = TransportAudio.mimeType(forExtension: result.fileExtension)
                localStream.isHLS = false
                AudioDiagnostics.shared.log("HLS", "HLS stream bridged to local \(result.fileExtension) (\(result.bytes / 1024) KB)")
                return localStream
            }
            try? FileManager.default.removeItem(at: temp)
        } catch {
            try? FileManager.default.removeItem(at: temp)
            AudioDiagnostics.shared.log("HLS_WARN", "Failed to bridge HLS: \(error.localizedDescription); falling back to remote")
        }

        return stream
    }
}
