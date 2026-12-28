import Foundation
import Security

/// Секреты (токены, cookie, приватный ключ друзей) — в Keychain, а не в UserDefaults.
enum Keychain {
    static let service = "com.drxwnify.ios"

    private static func baseQuery(_ account: String) -> [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
        ]
    }

    static func data(_ account: String) -> Data? {
        var query = baseQuery(account)
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        var out: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &out)
        if status == errSecSuccess, let data = out as? Data { return data }
        #if DEBUG && targetEnvironment(simulator)
        if status == errSecMissingEntitlement || status == errSecItemNotFound {
            return UserDefaults(suiteName: "com.drxwnify.ios.simkeychain")?.data(forKey: account)
        }
        #endif
        return nil
    }

    static func string(_ account: String) -> String? {
        guard let d = data(account) else { return nil }
        return String(data: d, encoding: .utf8)
    }

    @discardableResult
    static func set(_ data: Data, for account: String) -> Bool {
        let query = baseQuery(account)
        let attrs: [String: Any] = [
            kSecValueData as String: data,
            // Доступно после первой разблокировки: нужно для фонового воспроизведения.
            kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly,
        ]
        var status = SecItemUpdate(query as CFDictionary, attrs as CFDictionary)
        if status == errSecItemNotFound {
            var add = query
            attrs.forEach { add[$0.key] = $0.value }
            status = SecItemAdd(add as CFDictionary, nil)
        }
        #if DEBUG && targetEnvironment(simulator)
        if status == errSecMissingEntitlement {
            UserDefaults(suiteName: "com.drxwnify.ios.simkeychain")?.set(data, forKey: account)
            return true
        }
        #endif
        return status == errSecSuccess
    }

    @discardableResult
    static func set(_ string: String, for account: String) -> Bool {
        guard let d = string.data(using: .utf8) else { return false }
        return set(d, for: account)
    }

    @discardableResult
    static func remove(_ account: String) -> Bool {
        let status = SecItemDelete(baseQuery(account) as CFDictionary)
        return status == errSecSuccess || status == errSecItemNotFound
    }

    /// Все учётные записи с данным префиксом.
    static func accounts(prefix: String) -> [String] {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecReturnAttributes as String: true,
            kSecMatchLimit as String: kSecMatchLimitAll,
        ]
        var out: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &out) == errSecSuccess,
              let items = out as? [[String: Any]] else { return [] }
        return items.compactMap { $0[kSecAttrAccount as String] as? String }.filter { $0.hasPrefix(prefix) }
    }
}
