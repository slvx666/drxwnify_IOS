import Foundation

/// Detects audio containers and demuxes single-audio MPEG-TS HLS payloads (MP3 and ADTS AAC)
/// so local downloads and cached streams are never saved or played as raw transport packets.
enum TransportAudio {
    enum Failure: Error, LocalizedError {
        case invalidPacket
        case incompleteAudio
        case unsupportedAudio

        var errorDescription: String? {
            switch self {
            case .invalidPacket: return "HLS: invalid MPEG-TS packet"
            case .incompleteAudio: return "HLS: incomplete MPEG-TS audio stream"
            case .unsupportedAudio: return "HLS: unsupported audio container"
            }
        }
    }

    struct Extracted {
        let data: Data
        let fileExtension: String
    }

    static let packetSize = 188

    static func isTransportStream(_ data: Data) -> Bool {
        guard data.count >= packetSize * 2 else { return false }
        return data[data.startIndex] == 0x47 && data[data.startIndex.advanced(by: packetSize)] == 0x47
    }

    static func isTransportStreamFile(_ url: URL) -> Bool {
        guard let handle = try? FileHandle(forReadingFrom: url) else { return false }
        defer { try? handle.close() }
        guard let head = try? handle.read(upToCount: packetSize * 2) else { return false }
        return isTransportStream(head)
    }

    /// Chooses an initial extension from MIME type and URL without mistaking
    /// `application/vnd.apple.mpegurl` for `audio/mpeg`.
    static func preferredExtension(mimeType: String, url: URL) -> String {
        let mime = mimeType.lowercased()
        if mime.contains("flac") { return "flac" }
        if mime.contains("audio/mpeg") || mime.contains("audio/mp3") { return "mp3" }
        if mime.contains("aac") || mime.contains("adts") { return "aac" }
        if mime.contains("audio/mp4") || mime.contains("audio/x-m4a") { return "m4a" }
        switch url.pathExtension.lowercased() {
        case "mp3", "flac", "aac", "m4a", "wav":
            return url.pathExtension.lowercased()
        default:
            return "m4a"
        }
    }

    static func mimeType(forExtension ext: String) -> String {
        switch ext.lowercased() {
        case "mp3": return "audio/mpeg"
        case "aac": return "audio/aac"
        case "flac": return "audio/flac"
        case "wav": return "audio/wav"
        default: return "audio/mp4"
        }
    }

    /// Extracts elementary MP3 or ADTS AAC audio from a single-audio MPEG-TS payload.
    /// Returns `nil` when `data` is not an MPEG-TS stream.
    static func extract(_ data: Data) throws -> Extracted? {
        guard isTransportStream(data) else { return nil }
        let bytes = [UInt8](data)
        guard bytes.count.isMultiple(of: packetSize) else { throw Failure.invalidPacket }

        var audioPID: Int?
        var continuityCounter: Int?
        var remainingPESBytes = 0
        var unboundedPES = false
        var output = Data()
        output.reserveCapacity(bytes.count)

        for start in stride(from: 0, to: bytes.count, by: packetSize) {
            let end = start + packetSize
            guard bytes[start] == 0x47, bytes[start + 1] & 0x80 == 0 else {
                throw Failure.invalidPacket
            }
            let packetID = Int(bytes[start + 1] & 0x1F) * 256 + Int(bytes[start + 2])
            if let audioPID, packetID != audioPID { continue }

            let payloadUnitStart = (bytes[start + 1] & 0x40) != 0
            let flags = bytes[start + 3]
            let hasAdaptation = (flags & 0x20) != 0
            let hasPayload = (flags & 0x10) != 0

            var i = start + 4
            var discontinuity = false
            if hasAdaptation {
                guard i < end else { throw Failure.invalidPacket }
                let adaptationLength = Int(bytes[i])
                i += 1
                guard i + adaptationLength <= end else { throw Failure.invalidPacket }
                if adaptationLength > 0 {
                    discontinuity = (bytes[i] & 0x80) != 0
                }
                i += adaptationLength
            }

            guard hasPayload else { continue }
            let cc = Int(flags & 0x0F)
            if audioPID != nil {
                if let continuityCounter, !discontinuity, cc != (continuityCounter + 1) % 16 {
                    throw Failure.incompleteAudio
                }
                continuityCounter = cc
            }
            if i == end {
                if payloadUnitStart && audioPID != nil { throw Failure.invalidPacket }
                continue
            }

            if payloadUnitStart {
                guard i + 9 <= end,
                      bytes[i] == 0x00, bytes[i + 1] == 0x00, bytes[i + 2] == 0x01,
                      (0xC0...0xDF).contains(bytes[i + 3]) else {
                    if audioPID != nil { throw Failure.invalidPacket }
                    continue
                }
                guard unboundedPES || remainingPESBytes == 0 else {
                    throw Failure.incompleteAudio
                }
                audioPID = packetID
                continuityCounter = cc
                let pesPacketLength = Int(bytes[i + 4]) * 256 + Int(bytes[i + 5])
                let pesHeaderLength = 3 + Int(bytes[i + 8])
                i += 6 + pesHeaderLength
                guard i <= end else { throw Failure.invalidPacket }
                if pesPacketLength == 0 {
                    unboundedPES = true
                    remainingPESBytes = 0
                } else {
                    let payloadLength = pesPacketLength - pesHeaderLength
                    guard payloadLength > 0 else { throw Failure.invalidPacket }
                    unboundedPES = false
                    remainingPESBytes = payloadLength
                }
            }

            guard audioPID != nil else { continue }

            let chunkLength = end - i
            if !unboundedPES {
                guard remainingPESBytes >= chunkLength else { throw Failure.invalidPacket }
                remainingPESBytes -= chunkLength
            }
            output.append(contentsOf: bytes[i..<end])
        }

        guard audioPID != nil, (unboundedPES || remainingPESBytes == 0) else {
            throw Failure.incompleteAudio
        }
        guard let ext = detectElementaryExtension(output) else {
            throw Failure.unsupportedAudio
        }
        return Extracted(data: output, fileExtension: ext)
    }

    /// Detects the container/extension of a complete local audio file.
    static func detectExtension(_ data: Data) -> String? {
        if data.count >= 8 {
            let s = data.startIndex
            let box = [data[s.advanced(by: 4)], data[s.advanced(by: 5)], data[s.advanced(by: 6)], data[s.advanced(by: 7)]]
            if box == Array("ftyp".utf8) || box == Array("moov".utf8) || box == Array("styp".utf8) || box == Array("sidx".utf8) {
                return "m4a"
            }
        }
        if data.count >= 4 {
            let s = data.startIndex
            if [data[s], data[s.advanced(by: 1)], data[s.advanced(by: 2)], data[s.advanced(by: 3)]] == Array("fLaC".utf8) {
                return "flac"
            }
            if [data[s], data[s.advanced(by: 1)], data[s.advanced(by: 2)], data[s.advanced(by: 3)]] == Array("RIFF".utf8) {
                return "wav"
            }
        }
        return detectElementaryExtension(data)
    }

    private static func detectElementaryExtension(_ data: Data) -> String? {
        let count = data.count
        let start = data.startIndex
        var offset = 0
        while offset + 10 <= count,
              data[start.advanced(by: offset)] == 0x49,
              data[start.advanced(by: offset + 1)] == 0x44,
              data[start.advanced(by: offset + 2)] == 0x33 {
            let s0 = data[start.advanced(by: offset + 6)]
            let s1 = data[start.advanced(by: offset + 7)]
            let s2 = data[start.advanced(by: offset + 8)]
            let s3 = data[start.advanced(by: offset + 9)]
            guard (s0 | s1 | s2 | s3) & 0x80 == 0 else { break }
            let tagSize = (Int(s0) << 21) | (Int(s1) << 14) | (Int(s2) << 7) | Int(s3)
            offset += 10 + tagSize
        }
        guard offset + 4 <= count else { return nil }
        let b0 = data[start.advanced(by: offset)]
        let b1 = data[start.advanced(by: offset + 1)]
        let b2 = data[start.advanced(by: offset + 2)]
        guard b0 == 0xFF else { return nil }
        // MPEG-1/2/2.5 Layer III (MP3)
        if b1 & 0xE6 == 0xE2, b1 & 0x18 != 0x08, (1...14).contains(b2 >> 4), b2 & 0x0C != 0x0C {
            return "mp3"
        }
        // ADTS AAC (MPEG-2 or MPEG-4)
        if b1 & 0xF6 == 0xF0, ((b2 >> 2) & 0x0F) < 13 {
            return "aac"
        }
        return nil
    }

    /// Demuxes MPEG-TS files atomically in place and validates recognized audio containers.
    static func normalizeFile(at url: URL) throws -> (bytes: Int, fileExtension: String) {
        let data = try Data(contentsOf: url, options: .mappedIfSafe)
        if let extracted = try extract(data) {
            try extracted.data.write(to: url, options: .atomic)
            return (extracted.data.count, extracted.fileExtension)
        }
        guard let ext = detectExtension(data) else {
            throw Failure.unsupportedAudio
        }
        return (data.count, ext)
    }
}
