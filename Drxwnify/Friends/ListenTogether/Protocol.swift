import Foundation

/// Message types for Listen Together protocol (matching Android MessageTypes).
enum MessageTypes {
    // Client -> Server
    static let CREATE_ROOM = "create_room"
    static let JOIN_ROOM = "join_room"
    static let LEAVE_ROOM = "leave_room"
    static let APPROVE_JOIN = "approve_join"
    static let REJECT_JOIN = "reject_join"
    static let PLAYBACK_ACTION = "playback_action"
    static let BUFFER_READY = "buffer_ready"
    static let KICK_USER = "kick_user"
    static let TRANSFER_HOST = "transfer_host"
    static let PING = "ping"
    static let CHAT = "chat"
    static let REQUEST_SYNC = "request_sync"
    static let RECONNECT = "reconnect"
    static let SUGGEST_TRACK = "suggest_track"
    static let APPROVE_SUGGESTION = "approve_suggestion"
    static let REJECT_SUGGESTION = "reject_suggestion"

    // Server -> Client
    static let ROOM_CREATED = "room_created"
    static let JOIN_REQUEST = "join_request"
    static let JOIN_APPROVED = "join_approved"
    static let JOIN_REJECTED = "join_rejected"
    static let USER_JOINED = "user_joined"
    static let USER_LEFT = "user_left"
    static let SYNC_PLAYBACK = "sync_playback"
    static let BUFFER_WAIT = "buffer_wait"
    static let BUFFER_COMPLETE = "buffer_complete"
    static let ERROR = "error"
    static let PONG = "pong"
    static let HOST_CHANGED = "host_changed"
    static let KICKED = "kicked"
    static let SYNC_STATE = "sync_state"
    static let RECONNECTED = "reconnected"
    static let USER_RECONNECTED = "user_reconnected"
    static let USER_DISCONNECTED = "user_disconnected"
    static let SUGGESTION_RECEIVED = "suggestion_received"
    static let SUGGESTION_APPROVED = "suggestion_approved"
    static let SUGGESTION_REJECTED = "suggestion_rejected"
}

/// Playback action types.
enum PlaybackActions {
    static let PLAY = "play"
    static let PAUSE = "pause"
    static let SEEK = "seek"
    static let SKIP_NEXT = "skip_next"
    static let SKIP_PREV = "skip_prev"
    static let CHANGE_TRACK = "change_track"
    static let QUEUE_ADD = "queue_add"
    static let QUEUE_REMOVE = "queue_remove"
    static let QUEUE_CLEAR = "queue_clear"
    static let SYNC_QUEUE = "sync_queue"
    static let SET_VOLUME = "set_volume"
}

struct TrackInfo: Codable, Equatable, Identifiable {
    var id: String
    var title: String
    var artist: String
    var album: String? = nil
    var duration: Int64 = 0 // ms
    var thumbnail: String? = nil
    var suggestedBy: String? = nil

    enum CodingKeys: String, CodingKey {
        case id, title, artist, album, duration, thumbnail
        case suggestedBy = "suggested_by"
    }
}

struct UserInfo: Codable, Equatable, Identifiable {
    var userId: String
    var username: String
    var isHost: Bool
    var isConnected: Bool = true

    var id: String { userId }

    enum CodingKeys: String, CodingKey {
        case userId = "user_id"
        case username
        case isHost = "is_host"
        case isConnected = "is_connected"
    }
}

struct RoomState: Codable, Equatable {
    var roomCode: String
    var hostId: String
    var users: [UserInfo]
    var currentTrack: TrackInfo? = nil
    var isPlaying: Bool
    var position: Int64
    var lastUpdate: Int64
    var volume: Float = 1.0
    var queue: [TrackInfo] = []
    var revision: UInt64 = 0

    enum CodingKeys: String, CodingKey {
        case roomCode = "room_code"
        case hostId = "host_id"
        case users
        case currentTrack = "current_track"
        case isPlaying = "is_playing"
        case position
        case lastUpdate = "last_update"
        case volume
        case queue
        case revision
    }
}

// Client payloads
struct CreateRoomPayload: Codable {
    var username: String
}

struct JoinRoomPayload: Codable {
    var roomCode: String
    var username: String
}

struct ApproveJoinPayload: Codable {
    var userId: String
}

struct RejectJoinPayload: Codable {
    var userId: String
    var reason: String?
}

struct PlaybackActionPayload: Codable {
    var action: String
    var trackId: String? = nil
    var position: Int64? = nil
    var trackInfo: TrackInfo? = nil
    var insertNext: Bool? = nil
    var queue: [TrackInfo]? = nil
    var queueTitle: String? = nil
    var volume: Float? = nil
    var serverTime: Int64? = nil
    var revision: UInt64? = nil
    var capturedAtServerTime: Int64? = nil
}

struct BufferReadyPayload: Codable {
    var trackId: String
}

struct KickUserPayload: Codable {
    var userId: String
    var reason: String?
}

struct TransferHostPayload: Codable {
    var newHostId: String
}

struct SuggestTrackPayload: Codable {
    var trackInfo: TrackInfo
}

struct ApproveSuggestionPayload: Codable {
    var suggestionId: String
}

struct RejectSuggestionPayload: Codable {
    var suggestionId: String
    var reason: String?
}

struct ReconnectPayload: Codable {
    var sessionToken: String
}

// Server payloads
struct RoomCreatedPayload: Codable {
    var roomCode: String
    var userId: String
    var sessionToken: String
}

struct JoinRequestPayload: Codable {
    var userId: String
    var username: String
}

struct JoinApprovedPayload: Codable {
    var roomCode: String
    var userId: String
    var sessionToken: String
    var state: RoomState
}

struct JoinRejectedPayload: Codable {
    var reason: String
}

struct UserJoinedPayload: Codable {
    var userId: String
    var username: String
}

struct UserLeftPayload: Codable {
    var userId: String
    var username: String
}

struct BufferWaitPayload: Codable {
    var trackId: String
    var waitingFor: [String]
}

struct BufferCompletePayload: Codable {
    var trackId: String
}

struct ErrorPayload: Codable {
    var code: String
    var message: String
}

struct HostChangedPayload: Codable {
    var newHostId: String
    var newHostName: String
}

struct KickedPayload: Codable {
    var reason: String
}

struct SyncStatePayload: Codable {
    var currentTrack: TrackInfo?
    var isPlaying: Bool
    var position: Int64
    var lastUpdate: Int64
    var queue: [TrackInfo]
    var volume: Float
    var revision: UInt64
}

struct PongPayload: Codable {
    var clientTime: Int64
    var serverReceiveTime: Int64
    var serverSendTime: Int64
    var sequence: UInt64
}

struct ReconnectedPayload: Codable {
    var roomCode: String
    var userId: String
    var state: RoomState
    var isHost: Bool
}

struct SuggestionReceivedPayload: Codable, Identifiable {
    var suggestionId: String
    var fromUserId: String
    var fromUsername: String
    var trackInfo: TrackInfo

    var id: String { suggestionId }
}

struct SuggestionApprovedPayload: Codable {
    var suggestionId: String
    var trackInfo: TrackInfo
}

struct SuggestionRejectedPayload: Codable {
    var suggestionId: String
    var reason: String?
}

enum ConnectionState: String {
    case disconnected, connecting, connected, reconnecting, error
}

enum RoomRole {
    case host, guest, none
}

struct ListenTogetherServer: Codable, Identifiable {
    var name: String
    var url: String
    var location: String
    var operatorName: String

    var id: String { url }

    enum CodingKeys: String, CodingKey {
        case name, url, location
        case operatorName = "operator"
    }
}

enum ListenTogetherServers {
    static let defaultServerUrl = "wss://metroserverx.meowery.eu/ws"
    static let servers: [ListenTogetherServer] = [
        ListenTogetherServer(name: "The Meowery", url: "wss://metroserverx.meowery.eu/ws", location: "Poland", operatorName: "Nyx")
    ]
}
