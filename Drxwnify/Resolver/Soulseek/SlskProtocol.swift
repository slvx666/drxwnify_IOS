import Foundation
import CryptoKit
import Compression

/// Soulseek wire protocol (Android `SlskProtocol.kt`).
/// Little-endian integers, uint32 length-prefixed strings, peer init / message framing.
enum SlskProtocol {
    // Server message codes
    static let S_LOGIN = 1
    static let S_GET_PEER_ADDRESS = 3
    static let S_CONNECT_TO_PEER = 18
    static let S_FILE_SEARCH = 26
    static let S_SET_STATUS = 28
    static let S_PING = 32
    static let S_SHARED_FOLDERS_FILES = 35
    static let S_HAVE_NO_PARENT = 71

    // Peer init codes
    static let I_PIERCE_FIREWALL = 0
    static let I_PEER_INIT = 1

    // Peer message codes
    static let P_SEARCH_RESPONSE = 9
    static let P_TRANSFER_REQUEST = 40
    static let P_TRANSFER_RESPONSE = 41
    static let P_QUEUE_UPLOAD = 43
    static let P_PLACE_IN_QUEUE = 44
    static let P_UPLOAD_FAILED = 46
    static let P_UPLOAD_DENIED = 50

    static let CLIENT_VERSION: UInt32 = 160
    static let CLIENT_MINOR_VERSION: UInt32 = 1

    // MARK: - Writer

    final class Writer {
        var data = Data()

        func u8(_ v: UInt8) -> Writer {
            data.append(v)
            return self
        }

        func bool(_ v: Bool) -> Writer {
            u8(v ? 1 : 0)
        }

        func u32(_ v: UInt32) -> Writer {
            var val = v.littleEndian
            withUnsafeBytes(of: &val) { data.append(contentsOf: $0) }
            return self
        }

        func i32(_ v: Int32) -> Writer {
            u32(UInt32(bitPattern: v))
        }

        func u64(_ v: UInt64) -> Writer {
            var val = v.littleEndian
            withUnsafeBytes(of: &val) { data.append(contentsOf: $0) }
            return self
        }

        func str(_ s: String) -> Writer {
            let utf8 = Data(s.utf8)
            _ = u32(UInt32(utf8.count))
            data.append(utf8)
            return self
        }

        func bytes() -> Data { data }
    }

    // MARK: - Reader

    final class Reader {
        let data: Data
        var pos = 0

        init(_ data: Data) { self.data = data }

        var remaining: Int { data.count - pos }

        func u8() -> UInt8? {
            guard pos < data.count else { return nil }
            let b = data[pos]
            pos += 1
            return b
        }

        func bool() -> Bool? {
            guard let b = u8() else { return nil }
            return b != 0
        }

        func u32() -> UInt32? {
            guard pos + 4 <= data.count else { return nil }
            var val: UInt32 = 0
            _ = withUnsafeMutableBytes(of: &val) { dest in
                data.copyBytes(to: dest, from: pos..<(pos + 4))
            }
            pos += 4
            return UInt32(littleEndian: val)
        }

        func i32() -> Int32? {
            guard let u = u32() else { return nil }
            return Int32(bitPattern: u)
        }

        func u64() -> UInt64? {
            guard pos + 8 <= data.count else { return nil }
            var val: UInt64 = 0
            _ = withUnsafeMutableBytes(of: &val) { dest in
                data.copyBytes(to: dest, from: pos..<(pos + 8))
            }
            pos += 8
            return UInt64(littleEndian: val)
        }

        func str() -> String? {
            guard let len = u32() else { return nil }
            let length = Int(len)
            guard length >= 0, pos + length <= data.count else { return nil }
            let sub = data.subdata(in: pos..<(pos + length))
            pos += length
            return String(data: sub, encoding: .utf8) ?? ""
        }

        func ip() -> String? {
            guard let v = u32() else { return nil }
            return "\((v >> 24) & 0xFF).\((v >> 16) & 0xFF).\((v >> 8) & 0xFF).\(v & 0xFF)"
        }
    }

    // MARK: - Framing

    static func message(code: Int32, payload: (Writer) -> Void = { _ in }) -> Data {
        let w = Writer()
        _ = w.i32(code)
        payload(w)
        let body = w.bytes()
        let out = Writer()
        _ = out.u32(UInt32(body.count))
        out.data.append(body)
        return out.bytes()
    }

    static func initMessage(code: UInt8, payload: (Writer) -> Void) -> Data {
        let w = Writer()
        _ = w.u8(code)
        payload(w)
        let body = w.bytes()
        let out = Writer()
        _ = out.u32(UInt32(body.count))
        out.data.append(body)
        return out.bytes()
    }

    private static func md5Hex(_ s: String) -> String {
        let digest = Insecure.MD5.hash(data: Data(s.utf8))
        return digest.map { String(format: "%02x", $0) }.joined()
    }

    // MARK: - Server Messages

    static func login(username: String, pass: String) -> Data {
        message(code: Int32(S_LOGIN)) { w in
            _ = w.str(username).str(pass).u32(CLIENT_VERSION).str(md5Hex(username + pass)).u32(CLIENT_MINOR_VERSION)
        }
    }

    static func setStatusOnline() -> Data {
        message(code: Int32(S_SET_STATUS)) { w in _ = w.u32(2) }
    }

    static func sharedFoldersFiles(folders: Int, files: Int) -> Data {
        message(code: Int32(S_SHARED_FOLDERS_FILES)) { w in _ = w.u32(UInt32(folders)).u32(UInt32(files)) }
    }

    static func haveNoParent() -> Data {
        message(code: Int32(S_HAVE_NO_PARENT)) { w in _ = w.bool(true) }
    }

    static func ping() -> Data {
        message(code: Int32(S_PING))
    }

    static func fileSearch(token: Int32, query: String) -> Data {
        message(code: Int32(S_FILE_SEARCH)) { w in _ = w.i32(token).str(query) }
    }

    static func getPeerAddress(username: String) -> Data {
        message(code: Int32(S_GET_PEER_ADDRESS)) { w in _ = w.str(username) }
    }

    // MARK: - Peer Messages

    static func peerInit(username: String, type: String, token: Int32 = 0) -> Data {
        initMessage(code: UInt8(I_PEER_INIT)) { w in _ = w.str(username).str(type).i32(token) }
    }

    static func pierceFirewall(token: Int32) -> Data {
        initMessage(code: UInt8(I_PIERCE_FIREWALL)) { w in _ = w.i32(token) }
    }

    static func queueUpload(filename: String) -> Data {
        message(code: Int32(P_QUEUE_UPLOAD)) { w in _ = w.str(filename) }
    }

    static func transferResponseAllowed(token: Int32) -> Data {
        message(code: Int32(P_TRANSFER_RESPONSE)) { w in _ = w.i32(token).bool(true) }
    }

    // MARK: - Parsed Models

    enum LoginResult {
        case success(greeting: String)
        case failure(reason: String)
    }

    static func parseLogin(_ payload: Data) -> LoginResult {
        let r = Reader(payload)
        if r.bool() ?? false {
            return .success(greeting: r.str() ?? "")
        } else {
            return .failure(reason: r.str() ?? "login rejected")
        }
    }

    struct ConnectToPeer {
        let username: String
        let type: String
        let ip: String
        let port: Int32
        let token: Int32
    }

    static func parseConnectToPeer(_ payload: Data) -> ConnectToPeer? {
        let r = Reader(payload)
        guard let u = r.str(), let t = r.str(), let ip = r.ip(), let p = r.i32(), let tok = r.i32() else { return nil }
        return ConnectToPeer(username: u, type: t, ip: ip, port: p, token: tok)
    }

    struct PeerAddress {
        let username: String
        let ip: String
        let port: Int32
    }

    static func parsePeerAddress(_ payload: Data) -> PeerAddress? {
        let r = Reader(payload)
        guard let u = r.str(), let ip = r.ip(), let p = r.i32() else { return nil }
        return PeerAddress(username: u, ip: ip, port: p)
    }

    struct SearchFile {
        let filename: String
        let size: UInt64
        let bitrate: Int?
        let durationSec: Int?
        let sampleRate: Int?
        let bitDepth: Int?

        var extensionName: String {
            (filename as NSString).pathExtension.lowercased()
        }

        var segments: [String] {
            filename.components(separatedBy: CharacterSet(charactersIn: "\\/")).filter { !$0.isEmpty }
        }
    }

    struct SearchResponse {
        let username: String
        let token: Int32
        let files: [SearchFile]
        let freeSlot: Bool
        let speed: UInt32
        let queueLength: UInt32
    }

    static func parseSearchResponse(_ compressed: Data) -> SearchResponse? {
        guard let uncompressed = inflate(data: compressed) else { return nil }
        let r = Reader(uncompressed)
        guard let username = r.str(), let token = r.i32(), let count = r.u32() else { return nil }
        let fileCount = min(Int(count), 500)
        var files: [SearchFile] = []
        files.reserveCapacity(fileCount)

        for _ in 0..<min(Int(count), 5000) {
            _ = r.u8()
            guard let name = r.str(), let size = r.u64() else { break }
            _ = r.str() // extension
            var bitrate: Int?
            var duration: Int?
            var sampleRate: Int?
            var bitDepth: Int?
            let attrCount = min(Int(r.u32() ?? 0), 32)
            for _ in 0..<attrCount {
                guard let code = r.i32(), let value = r.i32() else { break }
                switch code {
                case 0: bitrate = Int(value)
                case 1: duration = Int(value)
                case 4: sampleRate = Int(value)
                case 5: bitDepth = Int(value)
                default: break
                }
            }
            if files.count < fileCount {
                files.append(SearchFile(filename: name, size: size, bitrate: bitrate, durationSec: duration, sampleRate: sampleRate, bitDepth: bitDepth))
            }
        }

        let freeSlot = r.bool() ?? false
        let speed = r.u32() ?? 0
        let queue = r.u32() ?? 0
        return SearchResponse(username: username, token: token, files: files, freeSlot: freeSlot, speed: speed, queueLength: queue)
    }

    struct TransferRequest {
        let direction: Int32
        let token: Int32
        let filename: String
        let size: UInt64?
    }

    static func parseTransferRequest(_ payload: Data) -> TransferRequest? {
        let r = Reader(payload)
        guard let dir = r.i32(), let tok = r.i32(), let name = r.str() else { return nil }
        let size = (dir == 1 && r.remaining >= 8) ? r.u64() : nil
        return TransferRequest(direction: dir, token: tok, filename: name, size: size)
    }

    // MARK: - Zlib Inflate

    static func inflate(data: Data) -> Data? {
        guard !data.isEmpty else { return Data() }
        var destCapacity = max(data.count * 4, 32 * 1024)
        var output = Data(count: destCapacity)

        // RFC 1950 zlib stream: COMPRESSION_ZLIB
        while destCapacity <= 16 * 1024 * 1024 {
            let decoded = output.withUnsafeMutableBytes { (destPtr: UnsafeMutableRawBufferPointer) -> Int in
                data.withUnsafeBytes { (srcPtr: UnsafeRawBufferPointer) -> Int in
                    compression_decode_buffer(
                        destPtr.baseAddress!.assumingMemoryBound(to: UInt8.self),
                        destCapacity,
                        srcPtr.baseAddress!.assumingMemoryBound(to: UInt8.self),
                        data.count,
                        nil,
                        COMPRESSION_ZLIB
                    )
                }
            }
            if decoded > 0 {
                output.count = decoded
                return output
            }
            destCapacity *= 2
            output = Data(count: destCapacity)
        }
        return nil
    }
}
