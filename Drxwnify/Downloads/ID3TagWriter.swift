import Foundation

/// Чистый Swift ID3v2.3 теггер (TIT2, TPE1, TALB, APIC) для экспорта `.mp3` с метаданными и обложкой.
enum ID3TagWriter {
    static func write(to mp3URL: URL, title: String, artist: String, album: String?, artworkJPEG: Data?, lyrics: String? = nil) {
        guard var audio = try? Data(contentsOf: mp3URL), audio.count > 16 else { return }

        // Если в начале уже есть ID3v2-заголовок — срезаем его перед записью свежего.
        if audio.count >= 10, audio[0] == 0x49, audio[1] == 0x44, audio[2] == 0x33 {
            let s0 = Int(audio[6] & 0x7F) << 21
            let s1 = Int(audio[7] & 0x7F) << 14
            let s2 = Int(audio[8] & 0x7F) << 7
            let s3 = Int(audio[9] & 0x7F)
            let tagLen = 10 + s0 + s1 + s2 + s3
            if tagLen < audio.count {
                audio = Data(audio.dropFirst(tagLen))
            }
        }

        var frames = Data()
        if !title.isEmpty { frames.append(textFrame(id: "TIT2", value: title)) }
        if !artist.isEmpty { frames.append(textFrame(id: "TPE1", value: artist)) }
        if let album = album, !album.isEmpty { frames.append(textFrame(id: "TALB", value: album)) }
        if let lyrics = lyrics, !lyrics.isEmpty { frames.append(lyricsFrame(lyrics)) }
        if let jpeg = artworkJPEG, !jpeg.isEmpty { frames.append(apicFrame(jpeg: jpeg)) }

        var header = Data([0x49, 0x44, 0x33, 0x03, 0x00, 0x00]) // "ID3" v2.3.0 flags=0
        header.append(syncSafeInt(frames.count))

        var out = Data(capacity: header.count + frames.count + audio.count)
        out.append(header)
        out.append(frames)
        out.append(audio)
        try? out.write(to: mp3URL, options: .atomic)
    }

    private static func textFrame(id: String, value: String) -> Data {
        var payload = Data([0x01]) // UTF-16 with BOM (ID3v2.3 standard)
        if let encoded = value.data(using: .utf16) {
            payload.append(encoded)
        }
        return makeFrame(id: id, payload: payload)
    }

    private static func lyricsFrame(_ value: String) -> Data {
        var payload = Data([0x01])
        payload.append("eng".data(using: .ascii)!)
        payload.append(Data([0xFF, 0xFE, 0x00, 0x00, 0xFF, 0xFE]))
        if let encoded = value.data(using: .utf16LittleEndian) { payload.append(encoded) }
        return makeFrame(id: "USLT", payload: payload)
    }

    private static func apicFrame(jpeg: Data) -> Data {
        var payload = Data([0x00]) // ISO-8859-1
        payload.append("image/jpeg".data(using: .ascii)!)
        payload.append(0x00) // MIME null terminator
        payload.append(0x03) // Front cover
        payload.append(0x00) // Empty description terminator
        payload.append(jpeg)
        return makeFrame(id: "APIC", payload: payload)
    }

    private static func makeFrame(id: String, payload: Data) -> Data {
        var frame = Data()
        frame.append(id.data(using: .ascii)!)
        frame.append(bigEndianUInt32(UInt32(payload.count)))
        frame.append(contentsOf: [0x00, 0x00]) // flags
        frame.append(payload)
        return frame
    }

    private static func bigEndianUInt32(_ v: UInt32) -> Data {
        Data([UInt8((v >> 24) & 0xFF), UInt8((v >> 16) & 0xFF), UInt8((v >> 8) & 0xFF), UInt8(v & 0xFF)])
    }

    private static func syncSafeInt(_ v: Int) -> Data {
        Data([
            UInt8((v >> 21) & 0x7F),
            UInt8((v >> 14) & 0x7F),
            UInt8((v >> 7) & 0x7F),
            UInt8(v & 0x7F),
        ])
    }
}
