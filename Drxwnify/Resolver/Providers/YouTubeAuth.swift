import Foundation
import CryptoKit

/// Управление авторизацией в YouTube / YouTube Music (Google-аккаунт).
/// Сохраняет cookies в Keychain, вычисляет SAPISIDHASH заголовок авторизации.
enum YouTubeAuth {
    static let keychainCookiesKey = "youtubeCookies"
    static let accountNameKey = "youtube_account_name"
    static let accountEmailKey = "youtube_account_email"
    static let channelHandleKey = "youtube_channel_handle"
    static let visitorDataKey = "youtube_visitor_data"
    static let dataSyncIdKey = "youtube_data_sync_id"

    static var cookies: String? {
        Keychain.string(keychainCookiesKey)
    }

    static var isLoggedIn: Bool {
        guard let c = cookies, !c.isEmpty else { return false }
        return c.contains("SAPISID=") || c.contains("__Secure-3PAPISID=")
    }

    static var accountName: String {
        UserDefaults.standard.string(forKey: accountNameKey) ?? ""
    }

    static var accountEmail: String {
        UserDefaults.standard.string(forKey: accountEmailKey) ?? ""
    }

    static var channelHandle: String {
        UserDefaults.standard.string(forKey: channelHandleKey) ?? ""
    }

    static var savedVisitorData: String? {
        UserDefaults.standard.string(forKey: visitorDataKey)
    }

    static var savedDataSyncId: String? {
        UserDefaults.standard.string(forKey: dataSyncIdKey)
    }

    /// Формирует заголовок `Authorization: SAPISIDHASH <time>_<sha1>` как в Android InnerTube.
    static var authorizationHeader: String? {
        guard let c = cookies,
              let sapisid = parseCookie(c, name: "SAPISID") ?? parseCookie(c, name: "__Secure-3PAPISID") else {
            return nil
        }
        let currentTime = Int(Date().timeIntervalSince1970)
        let origin = "https://music.youtube.com"
        let payload = "\(currentTime) \(sapisid) \(origin)"
        let hash = Insecure.SHA1.hash(data: Data(payload.utf8)).map { String(format: "%02x", $0) }.joined()
        return "SAPISIDHASH \(currentTime)_\(hash)"
    }

    static func parseCookie(_ cookieString: String, name: String) -> String? {
        for part in cookieString.components(separatedBy: ";") {
            let trimmed = part.trimmingCharacters(in: .whitespaces)
            let kv = trimmed.split(separator: "=", maxSplits: 1).map(String.init)
            if kv.count == 2 && kv[0] == name {
                return kv[1]
            }
        }
        return nil
    }

    static func saveSession(cookies: String, visitorData: String?, dataSyncId: String?) {
        Keychain.set(cookies, for: keychainCookiesKey)
        if let v = visitorData, !v.isEmpty {
            UserDefaults.standard.set(v, forKey: visitorDataKey)
        }
        if let d = dataSyncId, !d.isEmpty {
            UserDefaults.standard.set(d, forKey: dataSyncIdKey)
        }
    }

    static func saveAccountInfo(name: String, email: String, channelHandle: String) {
        UserDefaults.standard.set(name, forKey: accountNameKey)
        UserDefaults.standard.set(email, forKey: accountEmailKey)
        UserDefaults.standard.set(channelHandle, forKey: channelHandleKey)
    }

    static func logout() {
        Keychain.remove(keychainCookiesKey)
        UserDefaults.standard.removeObject(forKey: accountNameKey)
        UserDefaults.standard.removeObject(forKey: accountEmailKey)
        UserDefaults.standard.removeObject(forKey: channelHandleKey)
        UserDefaults.standard.removeObject(forKey: visitorDataKey)
        UserDefaults.standard.removeObject(forKey: dataSyncIdKey)
    }

    /// Запрашивает профиль пользователя из account_menu YouTube Music.
    static func fetchAccountInfo() async {
        guard isLoggedIn else { return }
        var headers: [String: String] = [
            "User-Agent": "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/140.0.0.0 Safari/537.36",
            "Origin": "https://music.youtube.com",
            "Referer": "https://music.youtube.com/",
            "X-YouTube-Client-Name": "67",
            "X-YouTube-Client-Version": "1.20260213.01.00",
        ]
        if let c = cookies { headers["Cookie"] = c }
        if let a = authorizationHeader { headers["Authorization"] = a }

        var req = URLRequest(url: URL(string: "https://music.youtube.com/youtubei/v1/account/account_menu?prettyPrint=false")!)
        req.httpMethod = "POST"
        for (k, v) in headers { req.setValue(v, forHTTPHeaderField: k) }
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.httpBody = JSON.data([
            "context": [
                "client": [
                    "clientName": "WEB_REMIX",
                    "clientVersion": "1.20260213.01.00",
                    "hl": "ru",
                    "gl": "US"
                ]
            ]
        ])

        guard let r = try? await HTTP.send(req), r.isSuccess, let obj = JSON.object(r.data) else {
            return
        }

        let header = obj.obj("actions")?.objects("openPopupAction").first?.obj("popup")?.obj("multiPageMenuRenderer")?.obj("header")?.obj("activeAccountHeaderRenderer")
        let name = header?.obj("accountName")?.objects("runs").first?.str("text") ?? ""
        let email = header?.obj("email")?.objects("runs").first?.str("text") ?? ""
        let handle = header?.obj("channelHandle")?.objects("runs").first?.str("text") ?? ""

        if !name.isEmpty {
            saveAccountInfo(name: name, email: email, channelHandle: handle)
        }
    }
}
