import Foundation
import WebKit
import CoreGraphics

struct PoTokenResult {
    let playerRequestPoToken: String
    let streamingDataPoToken: String
}

enum PoTokenError: Error, LocalizedError {
    case missingHtml
    case timeout
    case challengeFailed
    case integrityTokenFailed
    case minterCreationFailed
    case mintTokenFailed(String)

    var errorDescription: String? {
        switch self {
        case .missingHtml: return "po_token.html not found in bundle"
        case .timeout: return "poToken generation timed out after 8s"
        case .challengeFailed: return "Botguard Create challenge failed"
        case .integrityTokenFailed: return "Botguard GenerateIT failed"
        case .minterCreationFailed: return "createPoTokenMinter failed"
        case .mintTokenFailed(let reason): return "obtainPoToken failed: \(reason)"
        }
    }
}

/// Генератор PoToken через скрытый WKWebView (1×1).
/// Соответствует PoTokenGenerator.kt и PoTokenWebView.kt на Android.
@MainActor
final class YouTubePoToken: NSObject, WKScriptMessageHandler, WKNavigationDelegate {
    static let shared = YouTubePoToken()

    private var webView: WKWebView?
    private var isMinterReady = false
    private var expirationInstant: Date?
    private var cachedSessionId: String?
    private var cachedStreamingPot: String?

    private var initContinuation: CheckedContinuation<Void, Error>?
    private var tokenContinuations: [String: CheckedContinuation<String, Error>] = [:]

    private static let googleApiKey = "AIzaSyDyT5W0Jh49F30Pqqtyfdf7pDLFKLJoAnw"
    private static let requestKey = "O43z0dpjhgX20SCx4KAo"
    private static let userAgent =
        "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0.0.0 Safari/537.36"
    private static let timeoutSeconds: TimeInterval = 8.0

    private override init() {
        super.init()
    }

    var isExpired: Bool {
        guard let exp = expirationInstant else { return true }
        return Date() >= exp
    }

    /// Получение PoToken с защитой строгим 8-секундным таймаутом (как POTOKEN_TIMEOUT_MS на Android).
    /// При таймауте возвращает nil, очищает WebView и не блокирует запасные клиенты (ANDROID_VR, VISIONOS).
    static func getPoToken(videoId: String, sessionId: String) async -> PoTokenResult? {
        return await withTaskGroup(of: PoTokenResult?.self) { group in
            group.addTask { @MainActor in
                do {
                    return try await shared.obtainTokens(videoId: videoId, sessionId: sessionId)
                } catch {
                    shared.cleanup()
                    return nil
                }
            }
            group.addTask {
                try? await Task.sleep(nanoseconds: UInt64(timeoutSeconds * 1_000_000_000))
                return nil
            }
            let first = await group.next() ?? nil
            group.cancelAll()
            if first == nil {
                await MainActor.run {
                    shared.cleanup()
                }
            }
            return first
        }
    }

    private func obtainTokens(videoId: String, sessionId: String) async throws -> PoTokenResult {
        if let pot = cachedStreamingPot, cachedSessionId == sessionId, !isExpired {
            return PoTokenResult(playerRequestPoToken: pot, streamingDataPoToken: pot)
        }

        if webView == nil || isExpired || cachedSessionId != sessionId {
            cleanup()
            try await setupAndInitMinter(sessionId: sessionId)
        }

        let streamingPot = try await mintToken(identifier: sessionId)
        cachedStreamingPot = streamingPot
        cachedSessionId = sessionId

        return PoTokenResult(
            playerRequestPoToken: streamingPot,
            streamingDataPoToken: streamingPot
        )
    }

    private func setupAndInitMinter(sessionId: String) async throws {
        let url = Bundle.main.url(forResource: "po_token", withExtension: "html", subdirectory: "YouTube")
            ?? Bundle.main.url(forResource: "po_token", withExtension: "html")
        guard let url = url, var html = try? String(contentsOf: url, encoding: .utf8) else {
            throw PoTokenError.missingHtml
        }

        let config = WKWebViewConfiguration()
        let ucc = WKUserContentController()
        ucc.add(self, name: "poTokenBridge")
        config.userContentController = ucc

        let wv = WKWebView(frame: CGRect(x: 0, y: 0, width: 1, height: 1), configuration: config)
        wv.customUserAgent = Self.userAgent
        wv.navigationDelegate = self
        self.webView = wv

        let bridgeScript = """
        window.PoTokenWebView = {
            downloadAndRunBotguard: function() {
                window.webkit.messageHandlers.poTokenBridge.postMessage({ action: 'downloadAndRunBotguard' });
            },
            onRunBotguardResult: function(res) {
                window.webkit.messageHandlers.poTokenBridge.postMessage({ action: 'onRunBotguardResult', data: res });
            },
            onJsInitializationError: function(err) {
                window.webkit.messageHandlers.poTokenBridge.postMessage({ action: 'onJsInitializationError', error: String(err) });
            },
            onMinterCreated: function() {
                window.webkit.messageHandlers.poTokenBridge.postMessage({ action: 'onMinterCreated' });
            },
            onObtainPoTokenResult: function(id, pot) {
                window.webkit.messageHandlers.poTokenBridge.postMessage({ action: 'onObtainPoTokenResult', identifier: id, poToken: pot });
            },
            onObtainPoTokenError: function(id, err) {
                window.webkit.messageHandlers.poTokenBridge.postMessage({ action: 'onObtainPoTokenError', identifier: id, error: String(err) });
            }
        };
        """
        html = html.replacingOccurrences(of: "</script>", with: "\n\(bridgeScript)\nwindow.PoTokenWebView.downloadAndRunBotguard();\n</script>")

        try await withCheckedThrowingContinuation { cont in
            self.initContinuation = cont
            wv.loadHTMLString(html, baseURL: URL(string: "https://www.youtube.com"))
        }
    }

    private func mintToken(identifier: String) async throws -> String {
        guard let wv = webView, isMinterReady else {
            throw PoTokenError.minterCreationFailed
        }

        let u8 = "new Uint8Array([" + identifier.utf8.map(String.init).joined(separator: ",") + "])"
        let js = """
        try {
            var id = "\(identifier)";
            var u8Id = \(u8);
            obtainPoToken(u8Id).then(function(poTokenU8) {
                window.PoTokenWebView.onObtainPoTokenResult(id, poTokenU8.join(","));
            }).catch(function(error) {
                window.PoTokenWebView.onObtainPoTokenError(id, (error ? error.message || error : 'unknown error'));
            });
        } catch(e) {
            window.PoTokenWebView.onObtainPoTokenError("\(identifier)", String(e));
        }
        """

        return try await withCheckedThrowingContinuation { cont in
            self.tokenContinuations[identifier] = cont
            wv.evaluateJavaScript(js, completionHandler: nil)
        }
    }

    func cleanup() {
        webView?.stopLoading()
        webView?.configuration.userContentController.removeScriptMessageHandler(forName: "poTokenBridge")
        webView = nil
        isMinterReady = false
        cachedStreamingPot = nil
        cachedSessionId = nil
        expirationInstant = nil

        initContinuation?.resume(throwing: PoTokenError.timeout)
        initContinuation = nil

        for (_, cont) in tokenContinuations {
            cont.resume(throwing: PoTokenError.timeout)
        }
        tokenContinuations.removeAll()
    }

    // MARK: - WKScriptMessageHandler

    nonisolated func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
        Task { @MainActor in
            guard let body = message.body as? [String: Any], let action = body["action"] as? String else { return }
            switch action {
            case "downloadAndRunBotguard":
                await self.handleDownloadAndRunBotguard()
            case "onRunBotguardResult":
                let data = body["data"] as? String ?? ""
                await self.handleRunBotguardResult(data)
            case "onJsInitializationError":
                let err = body["error"] as? String ?? "JS error"
                self.failInit(PoTokenError.mintTokenFailed(err))
            case "onMinterCreated":
                self.isMinterReady = true
                self.initContinuation?.resume()
                self.initContinuation = nil
            case "onObtainPoTokenResult":
                let id = body["identifier"] as? String ?? ""
                let poU8 = body["poToken"] as? String ?? ""
                self.handleObtainPoTokenResult(identifier: id, poTokenU8: poU8)
            case "onObtainPoTokenError":
                let id = body["identifier"] as? String ?? ""
                let err = body["error"] as? String ?? "obtain error"
                self.tokenContinuations.removeValue(forKey: id)?.resume(throwing: PoTokenError.mintTokenFailed(err))
            default:
                break
            }
        }
    }

    private func handleDownloadAndRunBotguard() async {
        do {
            var req = URLRequest(url: URL(string: "https://www.youtube.com/api/jnn/v1/Create")!)
            req.httpMethod = "POST"
            req.setValue(Self.userAgent, forHTTPHeaderField: "User-Agent")
            req.setValue("application/json", forHTTPHeaderField: "Accept")
            req.setValue("application/json+protobuf", forHTTPHeaderField: "Content-Type")
            req.setValue(Self.googleApiKey, forHTTPHeaderField: "x-goog-api-key")
            req.setValue("grpc-web-javascript/0.1", forHTTPHeaderField: "x-user-agent")
            req.httpBody = "[ \"\(Self.requestKey)\" ]".data(using: .utf8)
            req.timeoutInterval = 7

            let (data, resp) = try await URLSession.shared.data(for: req)
            guard (resp as? HTTPURLResponse)?.statusCode == 200,
                  let raw = String(data: data, encoding: .utf8) else {
                throw PoTokenError.challengeFailed
            }

            let challengeDataJson = try parseChallengeData(raw)
            let js = """
            try {
                var cData = \(challengeDataJson);
                runBotGuard(cData).then(function(result) {
                    window.webPoSignalOutput = result.webPoSignalOutput;
                    window.PoTokenWebView.onRunBotguardResult(result.botguardResponse);
                }, function(error) {
                    window.PoTokenWebView.onJsInitializationError(error + "\\n" + (error.stack || ''));
                });
            } catch (error) {
                window.PoTokenWebView.onJsInitializationError(error + "\\n" + (error.stack || ''));
            }
            """
            guard let webView = webView else { return }
            await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
                webView.evaluateJavaScript(js) { _, _ in continuation.resume() }
            }
        } catch {
            failInit(error)
        }
    }

    private func handleRunBotguardResult(_ botguardResponse: String) async {
        do {
            var req = URLRequest(url: URL(string: "https://www.youtube.com/api/jnn/v1/GenerateIT")!)
            req.httpMethod = "POST"
            req.setValue(Self.userAgent, forHTTPHeaderField: "User-Agent")
            req.setValue("application/json", forHTTPHeaderField: "Accept")
            req.setValue("application/json+protobuf", forHTTPHeaderField: "Content-Type")
            req.setValue(Self.googleApiKey, forHTTPHeaderField: "x-goog-api-key")
            req.setValue("grpc-web-javascript/0.1", forHTTPHeaderField: "x-user-agent")

            let escapedResponse = botguardResponse
                .replacingOccurrences(of: "\\", with: "\\\\")
                .replacingOccurrences(of: "\"", with: "\\\"")
                .replacingOccurrences(of: "\n", with: "\\n")
            req.httpBody = "[ \"\(Self.requestKey)\", \"\(escapedResponse)\" ]".data(using: .utf8)
            req.timeoutInterval = 7

            let (data, resp) = try await URLSession.shared.data(for: req)
            guard (resp as? HTTPURLResponse)?.statusCode == 200,
                  let raw = String(data: data, encoding: .utf8) else {
                throw PoTokenError.integrityTokenFailed
            }

            let (u8ArrayJs, expiresSec) = try parseIntegrityTokenData(raw)
            self.expirationInstant = Date().addingTimeInterval(expiresSec - 600)

            let js = """
            try {
                var it = \(u8ArrayJs);
                createPoTokenMinter(window.webPoSignalOutput, it).then(function() {
                    window.PoTokenWebView.onMinterCreated();
                }).catch(function(error) {
                    window.PoTokenWebView.onJsInitializationError(error + "\\n" + (error.stack || ''));
                });
            } catch(error) {
                window.PoTokenWebView.onJsInitializationError(error + "\\n" + (error.stack || ''));
            }
            """
            guard let webView = webView else { return }
            await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
                webView.evaluateJavaScript(js) { _, _ in continuation.resume() }
            }
        } catch {
            failInit(error)
        }
    }

    private func handleObtainPoTokenResult(identifier: String, poTokenU8: String) {
        let parts = poTokenU8.split(separator: ",").compactMap { UInt8($0) }
        guard !parts.isEmpty else {
            tokenContinuations.removeValue(forKey: identifier)?.resume(throwing: PoTokenError.mintTokenFailed("empty bytes"))
            return
        }
        let data = Data(parts)
        let token = data.base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
        tokenContinuations.removeValue(forKey: identifier)?.resume(returning: token)
    }

    private func failInit(_ error: Error) {
        initContinuation?.resume(throwing: error)
        initContinuation = nil
        cleanup()
    }

    // MARK: - Challenge & Token Parsing (1-в-1 с JavaScriptUtil.kt)

    private func parseChallengeData(_ raw: String) throws -> String {
        guard let data = raw.data(using: .utf8),
              let scrambled = try JSONSerialization.jsonObject(with: data) as? [Any],
              !scrambled.isEmpty else {
            throw PoTokenError.challengeFailed
        }

        let challengeData: [Any]
        if scrambled.count > 1, let s = scrambled[1] as? String {
            let descrambledStr = descramble(s)
            guard let dData = descrambledStr.data(using: .utf8),
                  let dArray = try? JSONSerialization.jsonObject(with: dData) as? [Any] else {
                throw PoTokenError.challengeFailed
            }
            challengeData = dArray
        } else if let first = scrambled[0] as? [Any] {
            challengeData = first
        } else {
            throw PoTokenError.challengeFailed
        }

        let messageId = (challengeData.count > 0 ? challengeData[0] as? String : nil) ?? ""
        let safeScript: String? = {
            guard challengeData.count > 1, let arr = challengeData[1] as? [Any] else { return nil }
            return arr.first(where: { $0 is String }) as? String
        }()
        let trustedUrl: String? = {
            guard challengeData.count > 2, let arr = challengeData[2] as? [Any] else { return nil }
            return arr.first(where: { $0 is String }) as? String
        }()
        let interpreterHash = (challengeData.count > 3 ? challengeData[3] as? String : nil) ?? ""
        let program = (challengeData.count > 4 ? challengeData[4] as? String : nil) ?? ""
        let globalName = (challengeData.count > 5 ? challengeData[5] as? String : nil) ?? ""
        let clientBlob = (challengeData.count > 7 ? challengeData[7] as? String : nil) ?? ""

        var interpObj: [String: Any] = [:]
        if let s = safeScript { interpObj["privateDoNotAccessOrElseSafeScriptWrappedValue"] = s }
        if let t = trustedUrl { interpObj["privateDoNotAccessOrElseTrustedResourceUrlWrappedValue"] = t }

        let resultObj: [String: Any] = [
            "messageId": messageId,
            "interpreterJavascript": interpObj,
            "interpreterHash": interpreterHash,
            "program": program,
            "globalName": globalName,
            "clientExperimentsStateBlob": clientBlob,
        ]

        let encoded = try JSONSerialization.data(withJSONObject: resultObj)
        return String(data: encoded, encoding: .utf8) ?? "{}"
    }

    private func descramble(_ scrambled: String) -> String {
        let b64 = scrambled
            .replacingOccurrences(of: "-", with: "+")
            .replacingOccurrences(of: "_", with: "/")
            .replacingOccurrences(of: ".", with: "=")
        let padLen = (4 - (b64.count % 4)) % 4
        let padded = b64 + String(repeating: "=", count: padLen)
        guard let data = Data(base64Encoded: padded) else { return "" }
        let shifted = data.map { UInt8((Int($0) + 97) & 0xFF) }
        return String(data: Data(shifted), encoding: .utf8) ?? ""
    }

    private func parseIntegrityTokenData(_ raw: String) throws -> (u8ArrayJs: String, expiresSec: Double) {
        guard let data = raw.data(using: .utf8),
              let array = try JSONSerialization.jsonObject(with: data) as? [Any],
              array.count >= 2,
              let b64 = array[0] as? String else {
            throw PoTokenError.integrityTokenFailed
        }

        let seconds = (array[1] as? NSNumber)?.doubleValue ?? 3600
        let normalized = b64
            .replacingOccurrences(of: "-", with: "+")
            .replacingOccurrences(of: "_", with: "/")
            .replacingOccurrences(of: ".", with: "=")
        let padLen = (4 - (normalized.count % 4)) % 4
        let padded = normalized + String(repeating: "=", count: padLen)
        guard let decoded = Data(base64Encoded: padded) else {
            throw PoTokenError.integrityTokenFailed
        }

        let u8 = "new Uint8Array([" + decoded.map(String.init).joined(separator: ",") + "])"
        return (u8, seconds)
    }
}
