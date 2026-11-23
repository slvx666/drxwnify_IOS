import Foundation
import Compression

/// Protobuf-based message codec for ListenTogether.
final class MessageCodec {
    var compressionEnabled: Bool = false

    private static let compressionThreshold = 100

    enum CodecError: Error {
        case truncated
        case badWireType
        case badUTF8
        case unknownMessageType(String)
    }

    // MARK: - Protobuf Primitives

    struct Writer {
        private(set) var bytes: [UInt8] = []

        mutating func varint(_ val: UInt64) {
            var v = val
            while v >= 0x80 {
                bytes.append(UInt8(v & 0x7F) | 0x80)
                v >>= 7
            }
            bytes.append(UInt8(v & 0x7F))
        }

        mutating func tag(_ field: Int, _ wire: Int) {
            varint(UInt64((field << 3) | (wire & 7)))
        }

        mutating func lengthDelimited(_ data: [UInt8]) {
            varint(UInt64(data.count))
            bytes.append(contentsOf: data)
        }

        mutating func string(_ str: String) {
            lengthDelimited(Array(str.utf8))
        }

        mutating func fixed32(_ val: UInt32) {
            bytes.append(UInt8(val & 0xFF))
            bytes.append(UInt8((val >> 8) & 0xFF))
            bytes.append(UInt8((val >> 16) & 0xFF))
            bytes.append(UInt8((val >> 24) & 0xFF))
        }

        mutating func fixed64(_ val: UInt64) {
            for i in 0..<8 {
                bytes.append(UInt8((val >> (i * 8)) & 0xFF))
            }
        }

        mutating func bool(_ val: Bool) {
            varint(val ? 1 : 0)
        }

        mutating func float(_ val: Float) {
            fixed32(val.bitPattern)
        }
    }

    struct Reader {
        private let buf: [UInt8]
        private var pos = 0

        init(_ buf: [UInt8]) { self.buf = buf }

        var atEnd: Bool { pos >= buf.count }

        mutating func varint() throws -> UInt64 {
            var result: UInt64 = 0
            var shift: UInt64 = 0
            while true {
                guard pos < buf.count, shift < 64 else { throw CodecError.truncated }
                let b = buf[pos]
                pos += 1
                result |= UInt64(b & 0x7F) << shift
                if b & 0x80 == 0 { return result }
                shift += 7
            }
        }

        mutating func tag() throws -> (field: Int, wire: Int) {
            let t = try varint()
            return (Int(t >> 3), Int(t & 7))
        }

        mutating func bytes() throws -> [UInt8] {
            let n = Int(try varint())
            guard n >= 0, pos + n <= buf.count else { throw CodecError.truncated }
            defer { pos += n }
            return Array(buf[pos..<pos + n])
        }

        mutating func string() throws -> String {
            guard let s = String(bytes: try bytes(), encoding: .utf8) else { throw CodecError.badUTF8 }
            return s
        }

        mutating func bool() throws -> Bool {
            return (try varint()) != 0
        }

        mutating func fixed32() throws -> UInt32 {
            guard pos + 4 <= buf.count else { throw CodecError.truncated }
            defer { pos += 4 }
            return UInt32(buf[pos]) | UInt32(buf[pos + 1]) << 8 | UInt32(buf[pos + 2]) << 16 | UInt32(buf[pos + 3]) << 24
        }

        mutating func fixed64() throws -> UInt64 {
            guard pos + 8 <= buf.count else { throw CodecError.truncated }
            defer { pos += 8 }
            var v: UInt64 = 0
            for i in 0..<8 { v |= UInt64(buf[pos + i]) << UInt64(8 * i) }
            return v
        }

        mutating func float() throws -> Float {
            return Float(bitPattern: try fixed32())
        }

        mutating func skip(_ wire: Int) throws {
            switch wire {
            case 0: _ = try varint()
            case 1: _ = try fixed64()
            case 2: _ = try bytes()
            case 5: _ = try fixed32()
            default: throw CodecError.badWireType
            }
        }
    }

    // MARK: - Envelope Encoding / Decoding

    func encode(type: String, payload: Any?) -> Data {
        var payloadBytes: [UInt8] = []
        if let p = payload {
            payloadBytes = encodePayloadToBytes(type: type, payload: p)
        }

        var compressed = false
        if compressionEnabled && payloadBytes.count > Self.compressionThreshold {
            if let comp = compressGzip(Data(payloadBytes)), comp.count < payloadBytes.count {
                payloadBytes = [UInt8](comp)
                compressed = true
            }
        }

        var w = Writer()
        // field 1: string type
        w.tag(1, 2); w.string(type)
        // field 2: bytes payload
        w.tag(2, 2); w.lengthDelimited(payloadBytes)
        // field 3: bool compressed
        if compressed {
            w.tag(3, 0); w.bool(compressed)
        }
        return Data(w.bytes)
    }

    func decode(data: Data) throws -> (type: String, payload: Any?) {
        var r = Reader([UInt8](data))
        var msgType = ""
        var payloadBytes: [UInt8] = []
        var compressed = false

        while !r.atEnd {
            let (field, wire) = try r.tag()
            switch field {
            case 1 where wire == 2:
                msgType = try r.string()
            case 2 where wire == 2:
                payloadBytes = try r.bytes()
            case 3 where wire == 0:
                compressed = try r.bool()
            default:
                try r.skip(wire)
            }
        }

        var rawPayload = Data(payloadBytes)
        if compressed {
            if let decomp = decompressGzip(rawPayload) {
                rawPayload = decomp
            }
        }

        let payload = decodePayloadFromBytes(type: msgType, data: rawPayload)
        return (msgType, payload)
    }

    // MARK: - Compression Helpers

    private func compressGzip(_ data: Data) -> Data? {
        if #available(iOS 13.0, *) {
            return try? (data as NSData).compressed(using: .zlib) as Data
        }
        return nil
    }

    private func decompressGzip(_ data: Data) -> Data? {
        if #available(iOS 13.0, *) {
            return try? (data as NSData).decompressed(using: .zlib) as Data
        }
        return nil
    }

    // MARK: - Submessage Encoders

    static func encodeTrackInfo(_ t: TrackInfo) -> [UInt8] {
        var w = Writer()
        if !t.id.isEmpty { w.tag(1, 2); w.string(t.id) }
        if !t.title.isEmpty { w.tag(2, 2); w.string(t.title) }
        if !t.artist.isEmpty { w.tag(3, 2); w.string(t.artist) }
        if let alb = t.album, !alb.isEmpty { w.tag(4, 2); w.string(alb) }
        if t.duration > 0 { w.tag(5, 0); w.varint(UInt64(t.duration)) }
        if let th = t.thumbnail, !th.isEmpty { w.tag(6, 2); w.string(th) }
        if let sb = t.suggestedBy, !sb.isEmpty { w.tag(7, 2); w.string(sb) }
        return w.bytes
    }

    static func decodeTrackInfo(_ bytes: [UInt8]) throws -> TrackInfo {
        var r = Reader(bytes)
        var id = "", title = "", artist = ""
        var album: String? = nil
        var duration: Int64 = 0
        var thumbnail: String? = nil
        var suggestedBy: String? = nil

        while !r.atEnd {
            let (f, w) = try r.tag()
            switch (f, w) {
            case (1, 2): id = try r.string()
            case (2, 2): title = try r.string()
            case (3, 2): artist = try r.string()
            case (4, 2): album = try r.string()
            case (5, 0): duration = Int64(try r.varint())
            case (6, 2): thumbnail = try r.string()
            case (7, 2): suggestedBy = try r.string()
            default: try r.skip(w)
            }
        }
        return TrackInfo(id: id, title: title, artist: artist, album: album, duration: duration, thumbnail: thumbnail, suggestedBy: suggestedBy)
    }

    static func encodeUserInfo(_ u: UserInfo) -> [UInt8] {
        var w = Writer()
        if !u.userId.isEmpty { w.tag(1, 2); w.string(u.userId) }
        if !u.username.isEmpty { w.tag(2, 2); w.string(u.username) }
        if u.isHost { w.tag(3, 0); w.bool(true) }
        if u.isConnected { w.tag(4, 0); w.bool(true) }
        return w.bytes
    }

    static func decodeUserInfo(_ bytes: [UInt8]) throws -> UserInfo {
        var r = Reader(bytes)
        var userId = "", username = ""
        var isHost = false, isConnected = false
        while !r.atEnd {
            let (f, w) = try r.tag()
            switch (f, w) {
            case (1, 2): userId = try r.string()
            case (2, 2): username = try r.string()
            case (3, 0): isHost = try r.bool()
            case (4, 0): isConnected = try r.bool()
            default: try r.skip(w)
            }
        }
        return UserInfo(userId: userId, username: username, isHost: isHost, isConnected: isConnected)
    }

    static func encodeRoomState(_ s: RoomState) -> [UInt8] {
        var w = Writer()
        if !s.roomCode.isEmpty { w.tag(1, 2); w.string(s.roomCode) }
        if !s.hostId.isEmpty { w.tag(2, 2); w.string(s.hostId) }
        for u in s.users {
            w.tag(3, 2); w.lengthDelimited(encodeUserInfo(u))
        }
        if let ct = s.currentTrack {
            w.tag(4, 2); w.lengthDelimited(encodeTrackInfo(ct))
        }
        if s.isPlaying { w.tag(5, 0); w.bool(true) }
        if s.position > 0 { w.tag(6, 0); w.varint(UInt64(s.position)) }
        if s.lastUpdate > 0 { w.tag(7, 0); w.varint(UInt64(s.lastUpdate)) }
        if s.volume > 0 { w.tag(8, 5); w.float(s.volume) }
        for t in s.queue {
            w.tag(9, 2); w.lengthDelimited(encodeTrackInfo(t))
        }
        if s.revision > 0 { w.tag(10, 0); w.varint(s.revision) }
        return w.bytes
    }

    static func decodeRoomState(_ bytes: [UInt8]) throws -> RoomState {
        var r = Reader(bytes)
        var roomCode = "", hostId = ""
        var users: [UserInfo] = []
        var currentTrack: TrackInfo? = nil
        var isPlaying = false
        var position: Int64 = 0
        var lastUpdate: Int64 = 0
        var volume: Float = 1.0
        var queue: [TrackInfo] = []
        var revision: UInt64 = 0

        while !r.atEnd {
            let (f, w) = try r.tag()
            switch (f, w) {
            case (1, 2): roomCode = try r.string()
            case (2, 2): hostId = try r.string()
            case (3, 2): users.append(try decodeUserInfo(try r.bytes()))
            case (4, 2): currentTrack = try decodeTrackInfo(try r.bytes())
            case (5, 0): isPlaying = try r.bool()
            case (6, 0): position = Int64(try r.varint())
            case (7, 0): lastUpdate = Int64(try r.varint())
            case (8, 5): volume = try r.float()
            case (9, 2): queue.append(try decodeTrackInfo(try r.bytes()))
            case (10, 0): revision = try r.varint()
            default: try r.skip(w)
            }
        }
        return RoomState(roomCode: roomCode, hostId: hostId, users: users, currentTrack: currentTrack, isPlaying: isPlaying, position: position, lastUpdate: lastUpdate, volume: volume, queue: queue, revision: revision)
    }

    // MARK: - Payload Encoders

    private func encodePayloadToBytes(type: String, payload: Any) -> [UInt8] {
        var w = Writer()
        switch (type, payload) {
        case (MessageTypes.CREATE_ROOM, let p as CreateRoomPayload):
            w.tag(1, 2); w.string(p.username)

        case (MessageTypes.JOIN_ROOM, let p as JoinRoomPayload):
            w.tag(1, 2); w.string(p.roomCode)
            w.tag(2, 2); w.string(p.username)

        case (MessageTypes.APPROVE_JOIN, let p as ApproveJoinPayload):
            w.tag(1, 2); w.string(p.userId)

        case (MessageTypes.REJECT_JOIN, let p as RejectJoinPayload):
            w.tag(1, 2); w.string(p.userId)
            if let r = p.reason { w.tag(2, 2); w.string(r) }

        case (MessageTypes.PLAYBACK_ACTION, let p as PlaybackActionPayload):
            w.tag(1, 2); w.string(p.action)
            if let tid = p.trackId { w.tag(2, 2); w.string(tid) }
            if let pos = p.position { w.tag(3, 0); w.varint(UInt64(pos)) }
            if let ti = p.trackInfo { w.tag(4, 2); w.lengthDelimited(Self.encodeTrackInfo(ti)) }
            if let ins = p.insertNext { w.tag(5, 0); w.bool(ins) }
            if let q = p.queue {
                for item in q { w.tag(6, 2); w.lengthDelimited(Self.encodeTrackInfo(item)) }
            }
            if let qt = p.queueTitle { w.tag(7, 2); w.string(qt) }
            if let vol = p.volume { w.tag(8, 5); w.float(vol) }
            if let st = p.serverTime { w.tag(9, 0); w.varint(UInt64(st)) }
            if let rev = p.revision { w.tag(10, 0); w.varint(rev) }
            if let cat = p.capturedAtServerTime { w.tag(11, 0); w.varint(UInt64(cat)) }

        case (MessageTypes.BUFFER_READY, let p as BufferReadyPayload):
            w.tag(1, 2); w.string(p.trackId)

        case (MessageTypes.KICK_USER, let p as KickUserPayload):
            w.tag(1, 2); w.string(p.userId)
            if let r = p.reason { w.tag(2, 2); w.string(r) }

        case (MessageTypes.TRANSFER_HOST, let p as TransferHostPayload):
            w.tag(1, 2); w.string(p.newHostId)

        case (MessageTypes.SUGGEST_TRACK, let p as SuggestTrackPayload):
            w.tag(1, 2); w.lengthDelimited(Self.encodeTrackInfo(p.trackInfo))

        case (MessageTypes.APPROVE_SUGGESTION, let p as ApproveSuggestionPayload):
            w.tag(1, 2); w.string(p.suggestionId)

        case (MessageTypes.REJECT_SUGGESTION, let p as RejectSuggestionPayload):
            w.tag(1, 2); w.string(p.suggestionId)
            if let r = p.reason { w.tag(2, 2); w.string(r) }

        case (MessageTypes.RECONNECT, let p as ReconnectPayload):
            w.tag(1, 2); w.string(p.sessionToken)

        case (MessageTypes.PING, _):
            let now = Int64(Date().timeIntervalSince1970 * 1000)
            w.tag(1, 0); w.varint(UInt64(now))
            w.tag(2, 0); w.varint(1)

        default:
            break
        }
        return w.bytes
    }

    // MARK: - Payload Decoders

    private func decodePayloadFromBytes(type: String, data: Data) -> Any? {
        guard !data.isEmpty else { return nil }
        var r = Reader([UInt8](data))

        do {
            switch type {
            case MessageTypes.ROOM_CREATED:
                var code = "", uid = "", token = ""
                while !r.atEnd {
                    let (f, w) = try r.tag()
                    switch (f, w) {
                    case (1, 2): code = try r.string()
                    case (2, 2): uid = try r.string()
                    case (3, 2): token = try r.string()
                    default: try r.skip(w)
                    }
                }
                return RoomCreatedPayload(roomCode: code, userId: uid, sessionToken: token)

            case MessageTypes.JOIN_REQUEST:
                var uid = "", uname = ""
                while !r.atEnd {
                    let (f, w) = try r.tag()
                    switch (f, w) {
                    case (1, 2): uid = try r.string()
                    case (2, 2): uname = try r.string()
                    default: try r.skip(w)
                    }
                }
                return JoinRequestPayload(userId: uid, username: uname)

            case MessageTypes.JOIN_APPROVED:
                var code = "", uid = "", token = ""
                var state = RoomState(roomCode: "", hostId: "", users: [], isPlaying: false, position: 0, lastUpdate: 0)
                while !r.atEnd {
                    let (f, w) = try r.tag()
                    switch (f, w) {
                    case (1, 2): code = try r.string()
                    case (2, 2): uid = try r.string()
                    case (3, 2): token = try r.string()
                    case (4, 2): state = try Self.decodeRoomState(try r.bytes())
                    default: try r.skip(w)
                    }
                }
                return JoinApprovedPayload(roomCode: code, userId: uid, sessionToken: token, state: state)

            case MessageTypes.JOIN_REJECTED:
                var reason = ""
                while !r.atEnd {
                    let (f, w) = try r.tag()
                    if f == 1 && w == 2 { reason = try r.string() } else { try r.skip(w) }
                }
                return JoinRejectedPayload(reason: reason)

            case MessageTypes.USER_JOINED:
                var uid = "", uname = ""
                while !r.atEnd {
                    let (f, w) = try r.tag()
                    switch (f, w) {
                    case (1, 2): uid = try r.string()
                    case (2, 2): uname = try r.string()
                    default: try r.skip(w)
                    }
                }
                return UserJoinedPayload(userId: uid, username: uname)

            case MessageTypes.USER_LEFT:
                var uid = "", uname = ""
                while !r.atEnd {
                    let (f, w) = try r.tag()
                    switch (f, w) {
                    case (1, 2): uid = try r.string()
                    case (2, 2): uname = try r.string()
                    default: try r.skip(w)
                    }
                }
                return UserLeftPayload(userId: uid, username: uname)

            case MessageTypes.SYNC_PLAYBACK:
                var action = ""
                var trackId: String? = nil
                var position: Int64? = nil
                var trackInfo: TrackInfo? = nil
                var insertNext: Bool? = nil
                var queue: [TrackInfo] = []
                var queueTitle: String? = nil
                var volume: Float? = nil
                var serverTime: Int64? = nil
                var revision: UInt64? = nil
                var capturedAt: Int64? = nil

                while !r.atEnd {
                    let (f, w) = try r.tag()
                    switch (f, w) {
                    case (1, 2): action = try r.string()
                    case (2, 2): trackId = try r.string()
                    case (3, 0): position = Int64(try r.varint())
                    case (4, 2): trackInfo = try Self.decodeTrackInfo(try r.bytes())
                    case (5, 0): insertNext = try r.bool()
                    case (6, 2): queue.append(try Self.decodeTrackInfo(try r.bytes()))
                    case (7, 2): queueTitle = try r.string()
                    case (8, 5): volume = try r.float()
                    case (9, 0): serverTime = Int64(try r.varint())
                    case (10, 0): revision = try r.varint()
                    case (11, 0): capturedAt = Int64(try r.varint())
                    default: try r.skip(w)
                    }
                }
                return PlaybackActionPayload(
                    action: action,
                    trackId: trackId,
                    position: position,
                    trackInfo: trackInfo,
                    insertNext: insertNext,
                    queue: queue.isEmpty ? nil : queue,
                    queueTitle: queueTitle,
                    volume: volume,
                    serverTime: serverTime,
                    revision: revision,
                    capturedAtServerTime: capturedAt
                )

            case MessageTypes.BUFFER_WAIT:
                var trackId = ""
                var waitingFor: [String] = []
                while !r.atEnd {
                    let (f, w) = try r.tag()
                    switch (f, w) {
                    case (1, 2): trackId = try r.string()
                    case (2, 2): waitingFor.append(try r.string())
                    default: try r.skip(w)
                    }
                }
                return BufferWaitPayload(trackId: trackId, waitingFor: waitingFor)

            case MessageTypes.BUFFER_COMPLETE:
                var trackId = ""
                while !r.atEnd {
                    let (f, w) = try r.tag()
                    if f == 1 && w == 2 { trackId = try r.string() } else { try r.skip(w) }
                }
                return BufferCompletePayload(trackId: trackId)

            case MessageTypes.ERROR:
                var code = "", msg = ""
                while !r.atEnd {
                    let (f, w) = try r.tag()
                    switch (f, w) {
                    case (1, 2): code = try r.string()
                    case (2, 2): msg = try r.string()
                    default: try r.skip(w)
                    }
                }
                return ErrorPayload(code: code, message: msg)

            case MessageTypes.HOST_CHANGED:
                var hid = "", hname = ""
                while !r.atEnd {
                    let (f, w) = try r.tag()
                    switch (f, w) {
                    case (1, 2): hid = try r.string()
                    case (2, 2): hname = try r.string()
                    default: try r.skip(w)
                    }
                }
                return HostChangedPayload(newHostId: hid, newHostName: hname)

            case MessageTypes.KICKED:
                var reason = ""
                while !r.atEnd {
                    let (f, w) = try r.tag()
                    if f == 1 && w == 2 { reason = try r.string() } else { try r.skip(w) }
                }
                return KickedPayload(reason: reason)

            case MessageTypes.SYNC_STATE:
                var currentTrack: TrackInfo? = nil
                var isPlaying = false
                var position: Int64 = 0
                var lastUpdate: Int64 = 0
                var queue: [TrackInfo] = []
                var volume: Float = 1.0
                var revision: UInt64 = 0

                while !r.atEnd {
                    let (f, w) = try r.tag()
                    switch (f, w) {
                    case (1, 2): currentTrack = try Self.decodeTrackInfo(try r.bytes())
                    case (2, 0): isPlaying = try r.bool()
                    case (3, 0): position = Int64(try r.varint())
                    case (4, 0): lastUpdate = Int64(try r.varint())
                    case (5, 2): queue.append(try Self.decodeTrackInfo(try r.bytes()))
                    case (6, 5): volume = try r.float()
                    case (7, 0): revision = try r.varint()
                    default: try r.skip(w)
                    }
                }
                return SyncStatePayload(currentTrack: currentTrack, isPlaying: isPlaying, position: position, lastUpdate: lastUpdate, queue: queue, volume: volume, revision: revision)

            case MessageTypes.PONG:
                var ct: Int64 = 0, srt: Int64 = 0, sst: Int64 = 0, seq: UInt64 = 0
                while !r.atEnd {
                    let (f, w) = try r.tag()
                    switch (f, w) {
                    case (1, 0): ct = Int64(try r.varint())
                    case (2, 0): srt = Int64(try r.varint())
                    case (3, 0): sst = Int64(try r.varint())
                    case (4, 0): seq = try r.varint()
                    default: try r.skip(w)
                    }
                }
                return PongPayload(clientTime: ct, serverReceiveTime: srt, serverSendTime: sst, sequence: seq)

            case MessageTypes.RECONNECTED:
                var code = "", uid = ""
                var state = RoomState(roomCode: "", hostId: "", users: [], isPlaying: false, position: 0, lastUpdate: 0)
                var isHost = false

                while !r.atEnd {
                    let (f, w) = try r.tag()
                    switch (f, w) {
                    case (1, 2): code = try r.string()
                    case (2, 2): uid = try r.string()
                    case (3, 2): state = try Self.decodeRoomState(try r.bytes())
                    case (4, 0): isHost = try r.bool()
                    default: try r.skip(w)
                    }
                }
                return ReconnectedPayload(roomCode: code, userId: uid, state: state, isHost: isHost)

            case MessageTypes.SUGGESTION_RECEIVED:
                var sid = "", fuid = "", funame = ""
                var ti = TrackInfo(id: "", title: "", artist: "", duration: 0)

                while !r.atEnd {
                    let (f, w) = try r.tag()
                    switch (f, w) {
                    case (1, 2): sid = try r.string()
                    case (2, 2): fuid = try r.string()
                    case (3, 2): funame = try r.string()
                    case (4, 2): ti = try Self.decodeTrackInfo(try r.bytes())
                    default: try r.skip(w)
                    }
                }
                return SuggestionReceivedPayload(suggestionId: sid, fromUserId: fuid, fromUsername: funame, trackInfo: ti)

            case MessageTypes.SUGGESTION_APPROVED:
                var sid = ""
                var ti = TrackInfo(id: "", title: "", artist: "", duration: 0)
                while !r.atEnd {
                    let (f, w) = try r.tag()
                    switch (f, w) {
                    case (1, 2): sid = try r.string()
                    case (2, 2): ti = try Self.decodeTrackInfo(try r.bytes())
                    default: try r.skip(w)
                    }
                }
                return SuggestionApprovedPayload(suggestionId: sid, trackInfo: ti)

            case MessageTypes.SUGGESTION_REJECTED:
                var sid = "", reason: String? = nil
                while !r.atEnd {
                    let (f, w) = try r.tag()
                    switch (f, w) {
                    case (1, 2): sid = try r.string()
                    case (2, 2): reason = try r.string()
                    default: try r.skip(w)
                    }
                }
                return SuggestionRejectedPayload(suggestionId: sid, reason: reason)

            default:
                return nil
            }
        } catch {
            return nil
        }
    }
}
