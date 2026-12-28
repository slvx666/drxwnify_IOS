import Foundation
import CFNetwork

/// Настройки прокси (Android `ContentSettings.kt`: HTTP / SOCKS5, хост:порт, авторизация).
struct ProxyConfig: Equatable {
    enum ProxyType: String, CaseIterable {
        case http = "HTTP"
        case socks = "SOCKS"
    }

    var enabled: Bool
    var type: ProxyType
    var url: String
    var username: String
    var password: String

    struct Endpoint: Equatable {
        var host: String
        var port: Int
        var scheme: ProxyType
        var username: String?
        var password: String?
    }

    func parsedEndpoint() -> Endpoint? {
        guard enabled else { return nil }
        let raw = url.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !raw.isEmpty else { return nil }

        let normalized: String
        var inferredType = type
        if raw.contains("://") {
            let lower = raw.lowercased()
            if lower.hasPrefix("socks5://") || lower.hasPrefix("socks://") {
                inferredType = .socks
            } else if lower.hasPrefix("http://") || lower.hasPrefix("https://") {
                inferredType = .http
            }
            normalized = raw
        } else {
            let prefix = type == .socks ? "socks5://" : "http://"
            normalized = prefix + raw
        }

        guard let components = URLComponents(string: normalized),
              let host = components.host, !host.isEmpty else {
            return nil
        }

        let defaultPort = inferredType == .socks ? 1080 : 8080
        let port = components.port ?? defaultPort
        guard (1...65535).contains(port) else { return nil }

        let user = username.trimmingCharacters(in: .whitespacesAndNewlines)
        let pass = password
        let finalUser = user.isEmpty ? components.user : user
        let finalPass = pass.isEmpty ? components.password : pass

        return Endpoint(
            host: host,
            port: port,
            scheme: inferredType,
            username: finalUser?.isEmpty == false ? finalUser : nil,
            password: finalPass?.isEmpty == false ? finalPass : nil
        )
    }

    func connectionProxyDictionary() -> [AnyHashable: Any]? {
        guard let ep = parsedEndpoint() else { return nil }
        var dict: [AnyHashable: Any] = [:]
        switch ep.scheme {
        case .http:
            dict[kCFNetworkProxiesHTTPEnable as String] = 1
            dict[kCFNetworkProxiesHTTPProxy as String] = ep.host
            dict[kCFNetworkProxiesHTTPPort as String] = ep.port
            dict["HTTPSEnable"] = 1
            dict["HTTPSProxy"] = ep.host
            dict["HTTPSPort"] = ep.port
            if let user = ep.username {
                dict["HTTPUser"] = user
                dict["HTTPSUser"] = user
            }
            if let pass = ep.password {
                dict["HTTPPassword"] = pass
                dict["HTTPSPassword"] = pass
            }
        case .socks:
            dict["SOCKSEnable"] = 1
            dict["SOCKSProxy"] = ep.host
            dict["SOCKSPort"] = ep.port
            if let user = ep.username {
                dict["SOCKSUser"] = user
            }
            if let pass = ep.password {
                dict["SOCKSPassword"] = pass
            }
        }
        return dict
    }

    private static let lock = NSLock()
    private static var stored = ProxyConfig(enabled: false, type: .http, url: "", username: "", password: "")
    private(set) static var revision = 0

    static var current: ProxyConfig {
        lock.lock()
        defer { lock.unlock() }
        return stored
    }

    static var currentRevision: Int {
        lock.lock()
        defer { lock.unlock() }
        return revision
    }

    static func load(from settings: TypedStore) {
        let enabled = settings.get(PK.proxyEnabled) ?? false
        let rawType = (settings.get(PK.proxyType) ?? "HTTP").uppercased()
        let type: ProxyType = rawType.contains("SOCKS") ? .socks : .http
        let url = settings.get(PK.proxyUrl) ?? ""
        let username = settings.get(PK.proxyUsername) ?? ""
        let password = settings.get(PK.proxyPassword) ?? ""
        update(ProxyConfig(enabled: enabled, type: type, url: url, username: username, password: password))
    }

    static func update(_ config: ProxyConfig) {
        lock.lock()
        let changed = config != stored
        stored = config
        if changed { revision += 1 }
        lock.unlock()
    }

    static func apply(to configuration: URLSessionConfiguration) {
        configuration.connectionProxyDictionary = current.connectionProxyDictionary()
    }
}
