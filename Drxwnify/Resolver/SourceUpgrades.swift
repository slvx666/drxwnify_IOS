import Foundation

/// Версии с лучшим качеством звука, найденные во время воспроизведения (Android SourceUpgrades.kt).
/// Показывает зелёную стрелку ↑ в строках треков и в плеере.
enum SourceUpgrades {
    struct Upgrade: Equatable {
        let match: ProviderMatch
        let kbps: Int
    }

    private static var available: [String: Upgrade] = [:]
    private static let maxKept = 200
    private static let lock = NSLock()

    static func offer(catalogId: String, match: ProviderMatch, kbps: Int) {
        lock.lock()
        defer { lock.unlock() }
        available[catalogId] = Upgrade(match: match, kbps: kbps)
        if available.count > maxKept {
            let dropCount = available.count - maxKept
            for k in Array(available.keys.prefix(dropCount)) {
                available.removeValue(forKey: k)
            }
        }
        DispatchQueue.main.async {
            NotificationCenter.default.post(name: .sourceUpgradesChanged, object: nil)
        }
    }

    static func upgrade(for catalogId: String) -> Upgrade? {
        lock.lock()
        defer { lock.unlock() }
        return available[catalogId]
    }

    static func hasUpgrade(for catalogId: String) -> Bool {
        upgrade(for: catalogId) != nil
    }

    static func clear(catalogId: String) {
        lock.lock()
        defer { lock.unlock() }
        available.removeValue(forKey: catalogId)
        DispatchQueue.main.async {
            NotificationCenter.default.post(name: .sourceUpgradesChanged, object: nil)
        }
    }
}

extension Notification.Name {
    static let sourceUpgradesChanged = Notification.Name("drx.sourceUpgradesChanged")
    static let crossCatalogMissingChanged = Notification.Name("drx.crossCatalogMissingChanged")
}
