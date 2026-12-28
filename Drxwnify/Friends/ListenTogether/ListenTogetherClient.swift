import Foundation
import Combine

/// WebSocket client for ListenTogether rooms.
final class ListenTogetherClient: ObservableObject {
    static let shared = ListenTogetherClient()

    @Published var connectionState: ConnectionState = .disconnected
    @Published var roomState: RoomState? = nil
    @Published var role: RoomRole = .none
    @Published var userId: String? = nil
    @Published var pendingJoinRequests: [JoinRequestPayload] = []
    @Published var suggestions: [SuggestionReceivedPayload] = []
    @Published var errorMessage: String? = nil

    var onPlaybackAction: ((PlaybackActionPayload) -> Void)?
    var onSyncState: ((SyncStatePayload) -> Void)?

    private var webSocket: URLSessionWebSocketTask?
    private let codec = MessageCodec()
    private var pingTimer: Timer?
    private var sessionToken: String?
    private var storedUsername: String?
    private var settings: TypedStore?
    private(set) var serverUrl: String = ListenTogetherServers.defaultServerUrl
    private var reconnectAttempts = 0
    private let maxReconnectAttempts = 5

    init() {
        if let savedUrl = UserDefaults.standard.string(forKey: "listen_together_server_url"), !savedUrl.isEmpty {
            self.serverUrl = savedUrl
        }
    }

    func configure(_ settings: TypedStore) {
        self.settings = settings
        serverUrl = settings.get(PK.listenTogetherServerUrl) ?? ListenTogetherServers.defaultServerUrl
    }

    func setServerUrl(_ url: String) {
        serverUrl = url
        if let settings { settings.set(PK.listenTogetherServerUrl, url) } else { UserDefaults.standard.set(url, forKey: "listen_together_server_url") }
    }

    var preferredUsername: String { settings?.get(PK.listenTogetherUsername) ?? "" }

    // MARK: - Connection

    func connect(to urlString: String? = nil) {
        if let u = urlString, !u.isEmpty {
            serverUrl = u
        }
        guard let url = URL(string: serverUrl) else {
            errorMessage = "Invalid server URL"
            connectionState = .error
            return
        }

        disconnect()
        connectionState = .connecting

        let config = URLSessionConfiguration.default
        ProxyConfig.apply(to: config)
        let session = URLSession(configuration: config)
        webSocket = session.webSocketTask(with: url)
        webSocket?.resume()

        connectionState = .connected
        startPingTimer()
        listenForMessages()

        // If we have an active session to resume
        if let token = sessionToken {
            send(type: MessageTypes.RECONNECT, payload: ReconnectPayload(sessionToken: token))
        }
    }

    func disconnect() {
        stopPingTimer()
        webSocket?.cancel(with: .normalClosure, reason: nil)
        webSocket = nil
        connectionState = .disconnected
    }

    private func startPingTimer() {
        stopPingTimer()
        DispatchQueue.main.async { [weak self] in
            self?.pingTimer = Timer.scheduledTimer(withTimeInterval: 15.0, repeats: true) { [weak self] _ in
                self?.send(type: MessageTypes.PING, payload: nil)
            }
        }
    }

    private func stopPingTimer() {
        pingTimer?.invalidate()
        pingTimer = nil
    }

    // MARK: - Sending

    func send(type: String, payload: Any?) {
        guard let ws = webSocket, connectionState == .connected else { return }
        let data = codec.encode(type: type, payload: payload)
        let message = URLSessionWebSocketTask.Message.data(data)
        ws.send(message) { error in
            if let error = error {
                print("ListenTogether send error: \(error.localizedDescription)")
            }
        }
    }

    // MARK: - Receiving

    private func listenForMessages() {
        webSocket?.receive { [weak self] result in
            guard let self = self else { return }
            switch result {
            case .failure(let error):
                DispatchQueue.main.async {
                    self.handleDisconnect(error: error)
                }
            case .success(let message):
                switch message {
                case .data(let data):
                    self.handleIncomingData(data)
                case .string(let text):
                    if let d = text.data(using: .utf8) {
                        self.handleIncomingData(d)
                    }
                @unknown default:
                    break
                }
                self.listenForMessages()
            }
        }
    }

    private func handleIncomingData(_ data: Data) {
        guard let (type, payload) = try? codec.decode(data: data) else { return }

        DispatchQueue.main.async { [weak self] in
            guard let self = self else { return }
            self.processMessage(type: type, payload: payload)
        }
    }

    private func processMessage(type: String, payload: Any?) {
        switch type {
        case MessageTypes.ROOM_CREATED:
            if let p = payload as? RoomCreatedPayload {
                userId = p.userId
                role = .host
                sessionToken = p.sessionToken
                roomState = RoomState(
                    roomCode: p.roomCode,
                    hostId: p.userId,
                    users: [UserInfo(userId: p.userId, username: storedUsername ?? "Host", isHost: true)],
                    isPlaying: false,
                    position: 0,
                    lastUpdate: Int64(Date().timeIntervalSince1970 * 1000)
                )
            }

        case MessageTypes.JOIN_REQUEST:
            if let p = payload as? JoinRequestPayload {
                let blocked = (settings?.get(PK.listenTogetherBlockedUsers) ?? "").split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }
                if blocked.contains(p.username) {
                    rejectJoin(userId: p.userId, reason: "Blocked")
                } else if settings?.get(PK.listenTogetherAutoApproval) == true {
                    approveJoin(userId: p.userId)
                } else if !pendingJoinRequests.contains(where: { $0.userId == p.userId }) {
                    pendingJoinRequests.append(p)
                }
            }

        case MessageTypes.JOIN_APPROVED:
            if let p = payload as? JoinApprovedPayload {
                userId = p.userId
                role = .guest
                sessionToken = p.sessionToken
                roomState = p.state
                pendingJoinRequests.removeAll()
            }

        case MessageTypes.JOIN_REJECTED:
            if let p = payload as? JoinRejectedPayload {
                errorMessage = p.reason
                role = .none
                roomState = nil
                disconnect()
            }

        case MessageTypes.USER_JOINED:
            if let p = payload as? UserJoinedPayload {
                if var state = roomState {
                    if !state.users.contains(where: { $0.userId == p.userId }) {
                        state.users.append(UserInfo(userId: p.userId, username: p.username, isHost: false))
                        roomState = state
                    }
                }
            }

        case MessageTypes.USER_LEFT:
            if let p = payload as? UserLeftPayload {
                if var state = roomState {
                    state.users.removeAll { $0.userId == p.userId }
                    roomState = state
                }
            }

        case MessageTypes.SYNC_PLAYBACK:
            if let p = payload as? PlaybackActionPayload {
                if var state = roomState {
                    if let pos = p.position { state.position = pos }
                    if let ti = p.trackInfo { state.currentTrack = ti }
                    if let q = p.queue { state.queue = q }
                    if let vol = p.volume { state.volume = vol }
                    if p.action == PlaybackActions.PLAY { state.isPlaying = true }
                    if p.action == PlaybackActions.PAUSE { state.isPlaying = false }
                    roomState = state
                }
                onPlaybackAction?(p)
            }

        case MessageTypes.SYNC_STATE:
            if let p = payload as? SyncStatePayload {
                if var state = roomState {
                    state.currentTrack = p.currentTrack
                    state.isPlaying = p.isPlaying
                    state.position = p.position
                    state.lastUpdate = p.lastUpdate
                    state.queue = p.queue
                    state.volume = p.volume
                    roomState = state
                }
                onSyncState?(p)
            }

        case MessageTypes.HOST_CHANGED:
            if let p = payload as? HostChangedPayload {
                if var state = roomState {
                    state.hostId = p.newHostId
                    for i in 0..<state.users.count {
                        state.users[i].isHost = (state.users[i].userId == p.newHostId)
                    }
                    roomState = state
                    role = (p.newHostId == userId) ? .host : .guest
                }
            }

        case MessageTypes.KICKED:
            if let p = payload as? KickedPayload {
                errorMessage = p.reason
                leaveRoom()
            }

        case MessageTypes.SUGGESTION_RECEIVED:
            if let p = payload as? SuggestionReceivedPayload {
                if settings?.get(PK.listenTogetherAutoApproveSuggestions) == true {
                    approveSuggestion(id: p.suggestionId)
                } else if !suggestions.contains(where: { $0.suggestionId == p.suggestionId }) {
                    suggestions.append(p)
                }
            }

        case MessageTypes.SUGGESTION_APPROVED:
            if let p = payload as? SuggestionApprovedPayload {
                suggestions.removeAll { $0.suggestionId == p.suggestionId }
            }

        case MessageTypes.SUGGESTION_REJECTED:
            if let p = payload as? SuggestionRejectedPayload {
                suggestions.removeAll { $0.suggestionId == p.suggestionId }
            }

        case MessageTypes.RECONNECTED:
            if let p = payload as? ReconnectedPayload {
                userId = p.userId
                role = p.isHost ? .host : .guest
                roomState = p.state
            }

        case MessageTypes.ERROR:
            if let p = payload as? ErrorPayload {
                errorMessage = p.message
            }

        default:
            break
        }
    }

    private func handleDisconnect(error: Error?) {
        stopPingTimer()
        if sessionToken != nil && reconnectAttempts < maxReconnectAttempts {
            reconnectAttempts += 1
            connectionState = .reconnecting
            DispatchQueue.main.asyncAfter(deadline: .now() + Double(reconnectAttempts * 2)) { [weak self] in
                self?.connect()
            }
        } else {
            connectionState = .error
            errorMessage = error?.localizedDescription ?? "Disconnected"
        }
    }

    // MARK: - Actions

    func createRoom(username: String) {
        storedUsername = username
        settings?.set(PK.listenTogetherUsername, username)
        if connectionState != .connected {
            connect()
        }
        send(type: MessageTypes.CREATE_ROOM, payload: CreateRoomPayload(username: username))
    }

    func joinRoom(roomCode: String, username: String) {
        storedUsername = username
        settings?.set(PK.listenTogetherUsername, username)
        if connectionState != .connected {
            connect()
        }
        send(type: MessageTypes.JOIN_ROOM, payload: JoinRoomPayload(roomCode: roomCode.uppercased(), username: username))
    }

    func leaveRoom() {
        send(type: MessageTypes.LEAVE_ROOM, payload: nil)
        roomState = nil
        role = .none
        sessionToken = nil
        pendingJoinRequests.removeAll()
        suggestions.removeAll()
        disconnect()
    }

    func approveJoin(userId: String) {
        pendingJoinRequests.removeAll { $0.userId == userId }
        send(type: MessageTypes.APPROVE_JOIN, payload: ApproveJoinPayload(userId: userId))
    }

    func rejectJoin(userId: String, reason: String? = nil) {
        pendingJoinRequests.removeAll { $0.userId == userId }
        send(type: MessageTypes.REJECT_JOIN, payload: RejectJoinPayload(userId: userId, reason: reason))
    }

    func kickUser(userId: String, reason: String? = nil) {
        send(type: MessageTypes.KICK_USER, payload: KickUserPayload(userId: userId, reason: reason))
    }

    func transferHost(newHostId: String) {
        send(type: MessageTypes.TRANSFER_HOST, payload: TransferHostPayload(newHostId: newHostId))
    }

    func suggestTrack(_ track: TrackInfo) {
        send(type: MessageTypes.SUGGEST_TRACK, payload: SuggestTrackPayload(trackInfo: track))
    }

    func approveSuggestion(id: String) {
        send(type: MessageTypes.APPROVE_SUGGESTION, payload: ApproveSuggestionPayload(suggestionId: id))
    }

    func rejectSuggestion(id: String, reason: String? = nil) {
        send(type: MessageTypes.REJECT_SUGGESTION, payload: RejectSuggestionPayload(suggestionId: id, reason: reason))
    }

    func sendPlaybackAction(
        action: String,
        trackId: String? = nil,
        position: Int64? = nil,
        trackInfo: TrackInfo? = nil,
        insertNext: Bool? = nil,
        queue: [TrackInfo]? = nil,
        queueTitle: String? = nil,
        volume: Float? = nil
    ) {
        let payload = PlaybackActionPayload(
            action: action,
            trackId: trackId,
            position: position,
            trackInfo: trackInfo,
            insertNext: insertNext,
            queue: queue,
            queueTitle: queueTitle,
            volume: volume,
            serverTime: Int64(Date().timeIntervalSince1970 * 1000)
        )
        send(type: MessageTypes.PLAYBACK_ACTION, payload: payload)
    }

    func sendBufferReady(trackId: String) {
        send(type: MessageTypes.BUFFER_READY, payload: BufferReadyPayload(trackId: trackId))
    }
}
