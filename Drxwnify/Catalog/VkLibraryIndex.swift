import Foundation

/// Shared with Android and Mini. Only the owner and audio id are stable across access-key renewals.
struct VkLibraryIndex: Equatable {
    static let legacyOwner = "__vk_default_owner"
    let scope: String
    private(set) var entries: [String: String] = [:]
    private(set) var aliases: [String: String] = [:]

    static func scope(user: String?, linked: Bool) -> String {
        guard linked else { return "" }
        let uid = Int64(user?.trimmingCharacters(in: .whitespacesAndNewlines) ?? "") ?? 0
        return uid > 0 ? "v1:\(uid):" : "v1:local:"
    }

    var user: String? {
        guard scope.hasPrefix("v1:"), scope.hasSuffix(":"),
              let id = Int64(scope.dropFirst(3).dropLast()), id > 0, scope == "v1:\(id):" else { return nil }
        return String(id)
    }

    static func base(raw: String) -> String? {
        let parts = raw.split(separator: "_", maxSplits: 2, omittingEmptySubsequences: false)
        guard parts.count >= 2, let owner = Int64(parts[0]), owner != 0,
              let audio = Int64(parts[1]), audio > 0 else { return nil }
        return "\(owner)_\(audio)"
    }

    static func base(id: String) -> String? {
        let id = id.hasPrefix("mfb:") ? id.dropFirst(4) : id[...]
        guard id.hasPrefix("src:VK:") else { return nil }
        return base(raw: String(id.dropFirst(7)))
    }

    init(scope: String, values: [String: PrefValue]) {
        self.scope = scope
        guard !scope.isEmpty else { return }
        for (key, value) in values {
            guard case .string(let label) = value else { continue }
            let alias = key.hasPrefix("alias:")
            let scoped = alias ? String(key.dropFirst(6)) : key
            guard scoped.hasPrefix(scope) else { continue }
            let raw = String(scoped.dropFirst(scope.count))
            guard Self.base(raw: raw) == raw else { continue }
            if alias { aliases[scoped] = label } else { entries[scoped] = label }
        }
        let labels = entries
        aliases = aliases.filter { labels[$0.key] == nil && labels[$0.value] != nil }
    }

    func contains(_ id: String) -> Bool {
        guard !entries.isEmpty, let base = Self.base(id: id) else { return false }
        let key = scope + base
        return entries[key] != nil || aliases[key] != nil
    }

    func ownedCopy(_ raw: String, in saved: [String: PrefValue]) -> String? {
        guard let user, let original = Self.base(raw: raw) else { return nil }
        func owned(_ candidate: PrefValue?) -> String? {
            guard case .string(let copy) = candidate, let base = Self.base(raw: copy),
                  base.hasPrefix(user + "_") else { return nil }
            return base
        }
        if let result = owned(saved[raw]) ?? owned(saved[original]) { return result }
        for (key, value) in saved where Self.base(raw: key) == original {
            if let result = owned(value) { return result }
        }
        return nil
    }

    /// Walk both saved copies and existing aliases. A delayed save can join two older exclusions.
    private func group(_ start: String, saved: [String: PrefValue]) -> Set<String> {
        var links: [String: Set<String>] = [:]
        func link(_ a: String, _ b: String) {
            links[a, default: []].insert(b)
            links[b, default: []].insert(a)
        }
        if let user {
            for (key, value) in saved {
                guard case .string(let copy) = value, let original = Self.base(raw: key),
                      let peer = Self.base(raw: copy), peer.hasPrefix(user + "_"), original != peer else { continue }
                link(scope + original, scope + peer)
            }
        }
        for (alias, target) in aliases { link(alias, target) }
        var seen = Set([start])
        var pending = [start]
        while let key = pending.popLast() {
            for next in links[key] ?? [] where seen.insert(next).inserted { pending.append(next) }
        }
        return seen
    }

    mutating func exclude(_ id: String, title: String, saved: [String: PrefValue]) {
        guard !scope.isEmpty, let base = Self.base(id: id) else { return }
        let own = scope + base
        let keys = group(own, saved: saved)
        let primary = aliases[own] ?? (entries[own] != nil ? own : keys.filter { entries[$0] != nil }.min() ?? own)
        if entries[primary] == nil {
            let scalars = title.trimmingCharacters(in: .whitespacesAndNewlines).unicodeScalars.lazy.filter {
                $0.value >= 32 && $0.value != 0xFFFE && $0.value != 0xFFFF
            }.prefix(240)
            let label = String(String.UnicodeScalarView(scalars))
            entries[primary] = label.isEmpty ? "VK · " + String(base.split(separator: "_")[1]) : label
        }
        for key in keys where key != primary {
            entries.removeValue(forKey: key)
            aliases[key] = primary
        }
    }

    mutating func restore(_ key: String, saved: [String: PrefValue]) {
        guard !scope.isEmpty, key.hasPrefix(scope) else { return }
        let raw = String(key.dropFirst(scope.count))
        guard Self.base(raw: raw) == raw else { return }
        for peer in group(key, saved: saved) {
            entries.removeValue(forKey: peer)
            aliases.removeValue(forKey: peer)
        }
    }

    func writing(to all: [String: PrefValue]) -> [String: PrefValue] {
        guard !scope.isEmpty else { return all }
        var result = all.filter { key, value in
            guard case .string = value else { return true }
            return !key.hasPrefix(scope) && !key.hasPrefix("alias:" + scope)
        }
        result["version"] = .int(1)
        for (key, title) in entries { result[key] = .string(title) }
        for (alias, target) in aliases { result["alias:" + alias] = .string(target) }
        return result
    }
}
