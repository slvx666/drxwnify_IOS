import Foundation
import JavaScriptCore

/// AST-базированный JS-солвер для YouTube на базе yt-dlp EJS (meriyah + astring + yt.solver.core.js).
/// Расшифровывает signatureCipher и преобразует n-параметр для потоковых URL YouTube.
actor YouTubeJsSolver {
    static let shared = YouTubeJsSolver()

    private var jsContext: JSContext?
    private var cachedPlayerJs: String?
    private var cachedPlayerHash: String?
    private var cachedPreprocessedPlayer: String?

    private static let iframeApiUrl = "https://www.youtube.com/iframe_api"
    private static let playerJsTemplate = "https://www.youtube.com/s/player/%@/player_ias.vflset/en_GB/base.js"
    private static let cacheTtlSeconds: TimeInterval = 6 * 3600 // 6 часов

    private init() {}

    private var cacheDir: URL {
        let base = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first!
        let dir = base.appendingPathComponent("cipher_cache", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    // MARK: - Преобразование n-параметра

    /// Преобразует параметр `n` в потоковом URL YouTube. Если `n` отсутствует или произошла ошибка — возвращает исходный URL.
    func transformNParamInUrl(_ urlString: String) async -> String {
        guard let nMatch = urlString.range(of: #"[?&]n=([^&]+)"#, options: .regularExpression) else {
            return urlString
        }
        let fullMatch = String(urlString[nMatch])
        let nValueRaw = fullMatch.components(separatedBy: "=").last ?? ""
        guard let nValue = nValueRaw.removingPercentEncoding, !nValue.isEmpty else {
            return urlString
        }

        do {
            let solvedN = try await solveN(nValue)
            guard let encodedSolvedN = solvedN.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) else {
                return urlString
            }
            let prefix = fullMatch.hasPrefix("?") ? "?n=" : "&n="
            return urlString.replacingCharacters(in: nMatch, with: prefix + encodedSolvedN)
        } catch {
            return urlString
        }
    }

    /// Решает challenge для `n` через JS-солвер.
    func solveN(_ nParam: String) async throws -> String {
        let (playerJs, _) = try await getPlayerJs()
        return try executeSolver(type: "n", challenge: nParam, playerJs: playerJs)
    }

    // MARK: - Расшифровка signatureCipher

    /// Расшифровывает строку `signatureCipher` (или `cipher`) и возвращает рабочий прямой URL потока.
    func deobfuscateStreamUrl(_ cipherString: String) async throws -> URL? {
        let params = parseQueryString(cipherString)
        guard let s = params["s"],
              let targetUrlString = params["url"],
              let targetUrl = URL(string: targetUrlString) else {
            return nil
        }
        let sp = params["sp"] ?? "sig"

        let (playerJs, _) = try await getPlayerJs()
        let solvedSig = try executeSolver(type: "sig", challenge: s, playerJs: playerJs)

        var comps = URLComponents(url: targetUrl, resolvingAgainstBaseURL: false)
        var items = comps?.queryItems ?? []
        items.append(URLQueryItem(name: sp, value: solvedSig))
        comps?.queryItems = items

        guard let finalUrl = comps?.url else { return nil }
        let withN = await transformNParamInUrl(finalUrl.absoluteString)
        return URL(string: withN)
    }

    // MARK: - JS Execution Core

    private func getContext() throws -> JSContext {
        if let ctx = jsContext { return ctx }
        guard let ctx = JSContext() else {
            throw NSError(domain: "YouTubeJsSolver", code: -1, userInfo: [NSLocalizedDescriptionKey: "Failed to init JSContext"])
        }

        ctx.exceptionHandler = { _, exception in
            _ = exception?.description
        }

        let meriyahUrl = findResource(name: "meriyah", ext: "js")
        let astringUrl = findResource(name: "astring", ext: "js")
        let solverUrl = findResource(name: "yt.solver.core", ext: "js")

        guard let mUrl = meriyahUrl, let aUrl = astringUrl, let sUrl = solverUrl,
              let mSrc = try? String(contentsOf: mUrl, encoding: .utf8),
              let aSrc = try? String(contentsOf: aUrl, encoding: .utf8),
              let sSrc = try? String(contentsOf: sUrl, encoding: .utf8) else {
            throw NSError(domain: "YouTubeJsSolver", code: -2, userInfo: [NSLocalizedDescriptionKey: "Failed to load solver JS bundle files"])
        }

        ctx.evaluateScript("var global = this; var window = this;")
        ctx.evaluateScript(mSrc)
        ctx.evaluateScript(aSrc)
        ctx.evaluateScript(sSrc)

        self.jsContext = ctx
        return ctx
    }

    private func findResource(name: String, ext: String) -> URL? {
        return Bundle.main.url(forResource: name, withExtension: ext, subdirectory: "YouTube/solver")
            ?? Bundle.main.url(forResource: name, withExtension: ext, subdirectory: "solver")
            ?? Bundle.main.url(forResource: name, withExtension: ext)
    }

    private func executeSolver(type: String, challenge: String, playerJs: String) throws -> String {
        let ctx = try getContext()
        guard let jsc = ctx.objectForKeyedSubscript("jsc"), !jsc.isUndefined else {
            throw NSError(domain: "YouTubeJsSolver", code: -3, userInfo: [NSLocalizedDescriptionKey: "jsc function not found in context"])
        }

        let inputDict: [String: Any]
        if let preprocessed = cachedPreprocessedPlayer {
            inputDict = [
                "type": "preprocessed_player",
                "preprocessed_player": preprocessed,
                "requests": [
                    ["type": type, "challenges": [challenge]]
                ]
            ]
        } else {
            inputDict = [
                "type": "player",
                "player": playerJs,
                "requests": [
                    ["type": type, "challenges": [challenge]]
                ],
                "output_preprocessed": true
            ]
        }

        guard let resultVal = jsc.call(withArguments: [inputDict]),
              let resultObj = resultVal.toDictionary() as? [String: Any] else {
            throw NSError(domain: "YouTubeJsSolver", code: -4, userInfo: [NSLocalizedDescriptionKey: "jsc call failed"])
        }

        if let pre = resultObj["preprocessed_player"] as? String {
            self.cachedPreprocessedPlayer = pre
        }

        guard let responses = resultObj["responses"] as? [[String: Any]],
              let first = responses.first,
              let resData = first["data"] as? [String: Any],
              let solved = resData[challenge] as? String else {
            let errorMsg = ((resultObj["responses"] as? [[String: Any]])?.first?["error"] as? String) ?? "unknown solver failure"
            throw NSError(domain: "YouTubeJsSolver", code: -5, userInfo: [NSLocalizedDescriptionKey: errorMsg])
        }

        return solved
    }

    // MARK: - Player.js Fetching & Caching

    private func getPlayerJs(forceRefresh: Bool = false) async throws -> (playerJs: String, hash: String) {
        if !forceRefresh, let js = cachedPlayerJs, let hash = cachedPlayerHash {
            return (js, hash)
        }

        let hashFile = cacheDir.appendingPathComponent("current_hash.txt")
        if !forceRefresh, FileManager.default.fileExists(atPath: hashFile.path),
           let content = try? String(contentsOf: hashFile, encoding: .utf8) {
            let lines = content.components(separatedBy: "\n").filter { !$0.isEmpty }
            if lines.count >= 2, let ts = Double(lines[1]), Date().timeIntervalSince1970 - ts < Self.cacheTtlSeconds {
                let h = lines[0]
                let jsFile = cacheDir.appendingPathComponent("player_\(h).js")
                if let js = try? String(contentsOf: jsFile, encoding: .utf8), !js.isEmpty {
                    self.cachedPlayerJs = js
                    self.cachedPlayerHash = h
                    return (js, h)
                }
            }
        }

        let hash = try await fetchPlayerHash()
        let js = try await downloadPlayerJs(hash: hash)

        try? js.write(to: cacheDir.appendingPathComponent("player_\(hash).js"), atomically: true, encoding: .utf8)
        let hashContent = "\(hash)\n\(Date().timeIntervalSince1970)\n"
        try? hashContent.write(to: hashFile, atomically: true, encoding: .utf8)

        self.cachedPlayerJs = js
        self.cachedPlayerHash = hash
        self.cachedPreprocessedPlayer = nil

        return (js, hash)
    }

    private func fetchPlayerHash() async throws -> String {
        guard let url = URL(string: Self.iframeApiUrl) else {
            throw NSError(domain: "YouTubeJsSolver", code: -6, userInfo: [NSLocalizedDescriptionKey: "Invalid iframe API URL"])
        }
        var req = URLRequest(url: url)
        req.setValue("Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36", forHTTPHeaderField: "User-Agent")
        req.timeoutInterval = 8

        let (data, _) = try await URLSession.shared.data(for: req)
        guard let text = String(data: data, encoding: .utf8) else {
            throw NSError(domain: "YouTubeJsSolver", code: -7, userInfo: [NSLocalizedDescriptionKey: "Failed to read iframe API"])
        }

        let pattern = #"(?:\/s\/player\/|\/player\/)([a-zA-Z0-9_-]+)\/"#
        guard let regex = try? NSRegularExpression(pattern: pattern),
              let match = regex.firstMatch(in: text, range: NSRange(location: 0, length: text.utf16.count)),
              let range = Range(match.range(at: 1), in: text) else {
            throw NSError(domain: "YouTubeJsSolver", code: -8, userInfo: [NSLocalizedDescriptionKey: "Player hash not found in iframe API"])
        }

        return String(text[range])
    }

    private func downloadPlayerJs(hash: String) async throws -> String {
        let urlStr = String(format: Self.playerJsTemplate, hash)
        guard let url = URL(string: urlStr) else {
            throw NSError(domain: "YouTubeJsSolver", code: -9, userInfo: [NSLocalizedDescriptionKey: "Invalid player JS URL"])
        }
        var req = URLRequest(url: url)
        req.setValue("Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36", forHTTPHeaderField: "User-Agent")
        req.timeoutInterval = 12

        let (data, _) = try await URLSession.shared.data(for: req)
        guard let js = String(data: data, encoding: .utf8), !js.isEmpty else {
            throw NSError(domain: "YouTubeJsSolver", code: -10, userInfo: [NSLocalizedDescriptionKey: "Empty player.js"])
        }
        return js
    }

    private func parseQueryString(_ query: String) -> [String: String] {
        var result: [String: String] = [:]
        for part in query.components(separatedBy: "&") {
            let pair = part.components(separatedBy: "=")
            if pair.count >= 2 {
                let key = pair[0]
                let val = pair[1...].joined(separator: "=").removingPercentEncoding ?? pair[1]
                result[key] = val
            }
        }
        return result
    }
}
