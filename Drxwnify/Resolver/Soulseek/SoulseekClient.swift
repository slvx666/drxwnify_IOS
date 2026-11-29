import Foundation
import Network

/// Minimal Soulseek Client for iOS (Android `SoulseekClient.kt`).
/// Handles TCP connection to `server.slsknet.org:2242`, file search and peer downloading.
final class SoulseekClient: @unchecked Sendable {
    static let serverHost = "server.slsknet.org"
    static let serverPort: UInt16 = 2242

    private let credentialsProvider: () -> (username: String, pass: String)?
    private let queue = DispatchQueue(label: "com.drxwnify.soulseek", qos: .utility)

    private var serverConn: NWConnection?
    private var loggedInUser: String?
    private var lastUsedAt: Date = .distantPast

    private var currentToken: Int32 = Int32.random(in: 1..<1000000)
    private var pendingSearches: [Int32: [SlskProtocol.SearchResponse]] = [:]
    private var pendingPeerAddresses: [String: CheckedContinuation<SlskProtocol.PeerAddress?, Never>] = [:]
    private var activeDownloads: [DownloadRequest] = []

    final class DownloadRequest: @unchecked Sendable {
        let username: String
        let filename: String
        let target: URL
        var transferToken: Int32?
        var expectedSize: UInt64?
        var continuation: CheckedContinuation<URL?, Never>?

        init(username: String, filename: String, target: URL) {
            self.username = username
            self.filename = filename
            self.target = target
        }
    }

    init(credentials: @escaping () -> (username: String, pass: String)?) {
        self.credentialsProvider = credentials
    }

    func disconnect() {
        queue.async {
            self.loggedInUser = nil
            self.serverConn?.cancel()
            self.serverConn = nil
        }
    }

    // MARK: - Server Connection

    private func ensureConnected() async throws -> String {
        return try await withCheckedThrowingContinuation { continuation in
            queue.async {
                if let u = self.loggedInUser, self.serverConn?.state == .ready {
                    self.lastUsedAt = Date()
                    continuation.resume(returning: u)
                    return
                }

                guard let creds = self.credentialsProvider(), !creds.username.isEmpty, !creds.pass.isEmpty else {
                    continuation.resume(throwing: NSError(domain: "Soulseek", code: 401, userInfo: [NSLocalizedDescriptionKey: "Soulseek credentials not configured"]))
                    return
                }

                AudioDiagnostics.shared.log("SOULSEEK", "Connecting to \(Self.serverHost):\(Self.serverPort) as \(creds.username)")
                let host = NWEndpoint.Host(Self.serverHost)
                let port = NWEndpoint.Port(rawValue: Self.serverPort)!
                let conn = NWConnection(host: host, port: port, using: .tcp)
                self.serverConn = conn

                var resumed = false
                conn.stateUpdateHandler = { state in
                    switch state {
                    case .ready:
                        AudioDiagnostics.shared.log("SOULSEEK", "Connected to server, sending login...")
                        let loginPkt = SlskProtocol.login(username: creds.username, pass: creds.pass)
                        conn.send(content: loginPkt, completion: .contentProcessed { sendErr in
                            if let sendErr = sendErr {
                                if !resumed { resumed = true; continuation.resume(throwing: sendErr) }
                                return
                            }
                            self.readServerMessages(conn: conn, credsUser: creds.username) { success, reason in
                                if !resumed {
                                    resumed = true
                                    if success {
                                        self.loggedInUser = creds.username
                                        self.lastUsedAt = Date()
                                        // Send online status & flags
                                        conn.send(content: SlskProtocol.setStatusOnline(), completion: .idempotent)
                                        conn.send(content: SlskProtocol.sharedFoldersFiles(folders: 0, files: 0), completion: .idempotent)
                                        conn.send(content: SlskProtocol.haveNoParent(), completion: .idempotent)
                                        continuation.resume(returning: creds.username)
                                    } else {
                                        continuation.resume(throwing: NSError(domain: "Soulseek", code: 403, userInfo: [NSLocalizedDescriptionKey: reason]))
                                    }
                                }
                            }
                        })
                    case .failed(let err):
                        if !resumed { resumed = true; continuation.resume(throwing: err) }
                    case .cancelled:
                        if !resumed { resumed = true; continuation.resume(throwing: NSError(domain: "Soulseek", code: -1, userInfo: [NSLocalizedDescriptionKey: "Connection cancelled"])) }
                    default:
                        break
                    }
                }
                self.queue.asyncAfter(deadline: .now() + 8) {
                    guard !resumed else { return }
                    resumed = true
                    conn.cancel()
                    continuation.resume(throwing: NSError(domain: "Soulseek", code: -1001,
                                                         userInfo: [NSLocalizedDescriptionKey: "Connection timed out"]))
                }
                conn.start(queue: self.queue)
            }
        }
    }

    private func readServerMessages(conn: NWConnection, credsUser: String, onLogin: @escaping (Bool, String) -> Void) {
        func readFrame() {
            conn.receive(minimumIncompleteLength: 4, maximumLength: 4) { headerData, _, isComplete, error in
                guard let h = headerData, h.count == 4, error == nil else {
                    return
                }
                guard let len = SlskProtocol.Reader(h).u32(), len >= 4, len < 64 * 1024 * 1024 else {
                    return
                }
                let bodyLen = Int(len)
                conn.receive(minimumIncompleteLength: bodyLen, maximumLength: bodyLen) { bodyData, _, isComp, err in
                    guard let b = bodyData, b.count == bodyLen, err == nil else {
                        return
                    }
                    let r = SlskProtocol.Reader(b)
                    guard let code = r.i32() else { readFrame(); return }
                    let payload = b.subdata(in: 4..<b.count)

                    switch Int(code) {
                    case SlskProtocol.S_LOGIN:
                        let res = SlskProtocol.parseLogin(payload)
                        switch res {
                        case .success:
                            AudioDiagnostics.shared.log("SOULSEEK", "Logged in as \(credsUser)")
                            onLogin(true, "")
                        case .failure(let reason):
                            AudioDiagnostics.shared.log("SOULSEEK", "Login failed: \(reason)")
                            onLogin(false, reason)
                        }
                    case SlskProtocol.S_GET_PEER_ADDRESS:
                        if let addr = SlskProtocol.parsePeerAddress(payload) {
                            if let cont = self.pendingPeerAddresses.removeValue(forKey: addr.username) {
                                cont.resume(returning: addr)
                            }
                        }
                    case SlskProtocol.S_CONNECT_TO_PEER:
                        if let req = SlskProtocol.parseConnectToPeer(payload) {
                            self.answerConnectRequest(req)
                        }
                    default:
                        break
                    }
                    readFrame()
                }
            }
        }
        readFrame()
    }

    // MARK: - Search

    func search(query: String, windowSeconds: TimeInterval = 6.0) async throws -> [SlskProtocol.SearchResponse] {
        _ = try await ensureConnected()

        return await withCheckedContinuation { continuation in
            queue.async {
                self.currentToken &+= 1
                let token = self.currentToken
                self.pendingSearches[token] = []

                let searchPkt = SlskProtocol.fileSearch(token: token, query: query)
                self.serverConn?.send(content: searchPkt, completion: .contentProcessed { _ in })

                self.queue.asyncAfter(deadline: .now() + windowSeconds) {
                    let results = self.pendingSearches.removeValue(forKey: token) ?? []
                    let fileCount = results.reduce(0) { $0 + $1.files.count }
                    AudioDiagnostics.shared.log("SOULSEEK", "Search '\(query)' returned \(results.count) peer responses, \(fileCount) files")
                    continuation.resume(returning: results)
                }
            }
        }
    }

    // MARK: - Peer Connections

    private func answerConnectRequest(_ req: SlskProtocol.ConnectToPeer) {
        guard let port = NWEndpoint.Port(rawValue: UInt16(req.port)) else { return }
        let endpointHost = NWEndpoint.Host(req.ip)
        let conn = NWConnection(host: endpointHost, port: port, using: .tcp)

        conn.stateUpdateHandler = { state in
            switch state {
            case .ready:
                let pierce = SlskProtocol.pierceFirewall(token: req.token)
                conn.send(content: pierce, completion: .contentProcessed { _ in
                    if req.type == "P" {
                        self.readPeerLoop(conn: conn, username: req.username)
                    } else if req.type == "F" {
                        self.receiveFile(conn: conn, username: req.username)
                    }
                })
            case .failed(let error):
                AudioDiagnostics.shared.log("SOULSEEK", "Peer \(req.username) connection failed: \(error.localizedDescription)")
            default:
                break
            }
        }
        conn.start(queue: queue)
    }

    private func readPeerLoop(conn: NWConnection, username: String) {
        func readFrame() {
            conn.receive(minimumIncompleteLength: 4, maximumLength: 4) { hData, _, _, err in
                guard let h = hData, h.count == 4, err == nil else { conn.cancel(); return }
                guard let len = SlskProtocol.Reader(h).u32(), len >= 4, len < 64 * 1024 * 1024 else { conn.cancel(); return }
                let bodyLen = Int(len)
                conn.receive(minimumIncompleteLength: bodyLen, maximumLength: bodyLen) { bData, _, _, err in
                    guard let b = bData, b.count == bodyLen, err == nil else { conn.cancel(); return }
                    let r = SlskProtocol.Reader(b)
                    guard let code = r.i32() else { readFrame(); return }
                    let payload = b.subdata(in: 4..<b.count)

                    switch Int(code) {
                    case SlskProtocol.P_SEARCH_RESPONSE:
                        if let resp = SlskProtocol.parseSearchResponse(payload) {
                            if var arr = self.pendingSearches[resp.token] {
                                arr.append(resp)
                                self.pendingSearches[resp.token] = arr
                            }
                        } else {
                            AudioDiagnostics.shared.log("SOULSEEK", "Could not decode search response from \(username)")
                        }
                    case SlskProtocol.P_TRANSFER_REQUEST:
                        if let req = SlskProtocol.parseTransferRequest(payload), req.direction == 1 {
                            if let dl = self.activeDownloads.first(where: { $0.username == username && $0.filename == req.filename }) {
                                dl.transferToken = req.token
                                dl.expectedSize = req.size
                                let allow = SlskProtocol.transferResponseAllowed(token: req.token)
                                conn.send(content: allow, completion: .idempotent)
                            }
                        }
                    case SlskProtocol.P_UPLOAD_FAILED, SlskProtocol.P_UPLOAD_DENIED:
                        if let dl = self.activeDownloads.first(where: { $0.username == username }) {
                            dl.continuation?.resume(returning: nil)
                            dl.continuation = nil
                        }
                    default:
                        break
                    }
                    readFrame()
                }
            }
        }
        readFrame()
    }

    private func receiveFile(conn: NWConnection, username: String) {
        conn.receive(minimumIncompleteLength: 4, maximumLength: 4) { tokData, _, _, err in
            guard let td = tokData, td.count == 4, err == nil else { conn.cancel(); return }
            guard let token = SlskProtocol.Reader(td).i32() else { conn.cancel(); return }

            guard let dl = self.activeDownloads.first(where: { $0.username == username && $0.transferToken == token }),
                  let totalSize = dl.expectedSize else {
                conn.cancel()
                return
            }

            // Acknowledge with offset 0 (8 bytes)
            let ack = SlskProtocol.Writer().u64(0).bytes()
            conn.send(content: ack, completion: .idempotent)

            let tempFile = dl.target.deletingPathExtension().appendingPathExtension("part")
            try? FileManager.default.removeItem(at: tempFile)
            FileManager.default.createFile(atPath: tempFile.path, contents: nil)
            guard let handle = try? FileHandle(forWritingTo: tempFile) else {
                conn.cancel()
                dl.continuation?.resume(returning: nil)
                return
            }

            var received: UInt64 = 0
            func readChunk() {
                let remaining = totalSize - received
                conn.receive(minimumIncompleteLength: 1, maximumLength: Int(min(64 * 1024, remaining))) { chunk, _, isComplete, cErr in
                    if let data = chunk, !data.isEmpty {
                        handle.write(data)
                        received += UInt64(data.count)
                    }
                    if received >= totalSize {
                        try? handle.close()
                        try? FileManager.default.removeItem(at: dl.target)
                        try? FileManager.default.moveItem(at: tempFile, to: dl.target)
                        conn.cancel()
                        dl.continuation?.resume(returning: dl.target)
                        dl.continuation = nil
                    } else if isComplete || cErr != nil {
                        try? handle.close()
                        try? FileManager.default.removeItem(at: tempFile)
                        conn.cancel()
                        dl.continuation?.resume(returning: nil)
                        dl.continuation = nil
                    } else {
                        readChunk()
                    }
                }
            }
            readChunk()
        }
    }

    // MARK: - Download

    func download(username: String, filename: String, target: URL, timeoutSeconds: TimeInterval = 60.0) async -> URL? {
        if FileManager.default.fileExists(atPath: target.path),
           let sz = try? FileManager.default.attributesOfItem(atPath: target.path)[.size] as? NSNumber, sz.intValue > 0 {
            return target
        }

        let dl = DownloadRequest(username: username, filename: filename, target: target)
        self.activeDownloads.append(dl)
        defer {
            self.activeDownloads.removeAll { $0 === dl }
        }

        return await withTaskCancellationHandler {
            await withCheckedContinuation { continuation in
                dl.continuation = continuation

                queue.async {
                    Task {
                        do {
                            let me = try await self.ensureConnected()
                            let addr = await self.lookupPeerAddress(username: username)
                            guard let peerAddr = addr, peerAddr.port > 0, peerAddr.ip != "0.0.0.0",
                                  let port = NWEndpoint.Port(rawValue: UInt16(peerAddr.port)) else {
                                AudioDiagnostics.shared.log("SOULSEEK", "Peer \(username) unreachable (firewalled or offline)")
                                continuation.resume(returning: nil)
                                return
                            }

                            let pConn = NWConnection(host: NWEndpoint.Host(peerAddr.ip), port: port, using: .tcp)
                            pConn.stateUpdateHandler = { state in
                                if state == .ready {
                                    let initPkt = SlskProtocol.peerInit(username: me, type: "P")
                                    pConn.send(content: initPkt, completion: .contentProcessed { _ in
                                        let queuePkt = SlskProtocol.queueUpload(filename: filename)
                                        pConn.send(content: queuePkt, completion: .idempotent)
                                        self.readPeerLoop(conn: pConn, username: username)
                                    })
                                }
                            }
                            pConn.start(queue: self.queue)
                        } catch {
                            continuation.resume(returning: nil)
                        }
                    }

                    self.queue.asyncAfter(deadline: .now() + timeoutSeconds) {
                        if dl.continuation != nil {
                            AudioDiagnostics.shared.log("SOULSEEK", "Download timeout from \(username)")
                            dl.continuation?.resume(returning: nil)
                            dl.continuation = nil
                        }
                    }
                }
            }
        } onCancel: {
            dl.continuation?.resume(returning: nil)
            dl.continuation = nil
        }
    }

    private func lookupPeerAddress(username: String) async -> SlskProtocol.PeerAddress? {
        await withCheckedContinuation { continuation in
            queue.async {
                self.pendingPeerAddresses[username] = continuation
                let pkt = SlskProtocol.getPeerAddress(username: username)
                self.serverConn?.send(content: pkt, completion: .contentProcessed { _ in })
                self.queue.asyncAfter(deadline: .now() + 5.0) {
                    if let c = self.pendingPeerAddresses.removeValue(forKey: username) {
                        c.resume(returning: nil)
                    }
                }
            }
        }
    }
}
