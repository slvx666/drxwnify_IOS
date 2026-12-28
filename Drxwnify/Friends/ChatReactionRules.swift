import Foundation

/// Keys, limits and ordering shared by the composer, message chips and the chat protocol.
enum ChatReactionRules {
    static let defaults = ["❤️", "👍", "🔥", "😂", "😭", "😍", "🤯"].map { "e:" + $0 }
    static let limit = 3

    static func canonical(_ raw: String) -> String? {
        guard !raw.contains("\n"), !raw.contains("\r") else { return nil }
        if raw.hasPrefix("s:") || raw.hasPrefix("e:") {
            guard (3...48).contains(raw.utf16.count) else { return nil }
            return raw
        }
        // Older iOS releases stored and sent a single unprefixed emoji.
        guard raw.count == 1, raw.utf16.count <= 46, raw.unicodeScalars.contains(where: {
            $0.properties.isEmojiPresentation || ($0.value > 127 && $0.properties.isEmoji)
        }) else { return nil }
        return "e:" + raw
    }

    static func normalize(_ keys: [String]) -> [String] {
        var unique: [String] = []
        for raw in keys {
            if let key = canonical(raw), !unique.contains(key) { unique.append(key) }
            if unique.count == limit { break }
        }
        return unique
    }

    static func toggle(_ current: [String], _ key: String) -> [String] {
        let keys = normalize(current)
        guard let value = canonical(key) else { return keys }
        return keys.contains(value) ? keys.filter { $0 != value } : Array((keys + [value]).suffix(limit))
    }

    static func counts(_ string: String?) -> [String: Int] {
        guard let string, let object = try? JSONSerialization.jsonObject(with: Data(string.utf8)) as? [String: Any] else { return [:] }
        var result: [String: Int] = [:]
        for (raw, count) in object {
            if let key = canonical(raw), let value = count as? Int, value > 0 { result[key] = min(value, Int(Int32.max)) }
        }
        return result
    }

    static func top(quick: String?, use: String?, known: (String) -> Bool) -> [String] {
        let frequency = counts(use)
        let byCount = frequency.keys.filter(known).sorted { a, b in
            if frequency[a] != frequency[b] { return (frequency[a] ?? 0) > (frequency[b] ?? 0) }
            let ai = defaults.firstIndex(of: a) ?? Int.max, bi = defaults.firstIndex(of: b) ?? Int.max
            return ai == bi ? a < b : ai < bi
        }
        var seen = Set<String>()
        let first = quick.flatMap(canonical).flatMap { known($0) ? $0 : nil } ?? defaults[0]
        return Array(([first] + byCount + defaults).filter { seen.insert($0).inserted }.prefix(7))
    }

    static func timestamp(_ proposed: Int64?, created: Int64) -> Int64 {
        let bounded = max(0, min((Int64.max - 60_000) / 1000, created)) * 1000
        guard let proposed, proposed > 0 else { return bounded }
        return min(proposed, bounded + 60_000)
    }
}

/// Extract one full video URL, retaining the rest of the text and all other links.
struct ChatVideoLink: Equatable {
    let id: String
    let caption: String

    private static let pattern = try? NSRegularExpression(
        pattern: #"(?i)\bhttps?://(?:(?:www|m|music)\.)?(?:youtu\.be/|youtube\.com/(?:watch\?(?:[^\s#]*&)?v=|shorts/|embed/|live/))([a-z0-9_-]{11})(?![a-z0-9_-])(?:[?&#][^\s<>\x{E000}]*[a-z0-9_=-])?"#
    )

    init?(_ text: String) {
        guard let found = Self.pattern?.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)),
              let idRange = Range(found.range(at: 1), in: text), let link = Range(found.range, in: text) else { return nil }
        id = String(text[idRange])
        caption = text.replacingCharacters(in: link, with: "").trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
