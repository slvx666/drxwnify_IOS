import Foundation

enum SongKey {
    static let lengthSlackSec = 2

    struct Version: Equatable {
        var id: String
        var artists: Set<String>
        var durationSec: Int
    }

    static func title(_ text: String) -> String {
        var value = text.lowercased().folding(options: [.diacriticInsensitive, .widthInsensitive], locale: nil)
        value = value.replacingOccurrences(of: "ё", with: "е")
        value = value.replacingOccurrences(of: #"[(\[].*?(feat|ft\.|with|remaster|version|edit)[^)\]]*[)\]]"#, with: " ", options: .regularExpression)
        value = value.replacingOccurrences(of: #" - .*(remaster|version|edit).*$"#, with: " ", options: .regularExpression)
        return String(value.unicodeScalars.filter { CharacterSet.alphanumerics.contains($0) }.map(Character.init))
    }

    static func artists(_ names: [String]) -> Set<String> {
        Set(names.map(title).filter { !$0.isEmpty })
    }

    static func sameSong(_ artists: Set<String>, _ durationSec: Int, _ other: Version) -> Bool {
        guard !artists.isEmpty, !other.artists.isEmpty, !artists.isDisjoint(with: other.artists) else { return false }
        if durationSec <= 0 || other.durationSec <= 0 { return true }
        return abs(durationSec - other.durationSec) <= lengthSlackSec
    }

    struct Index {
        private var byTitle: [String: [Version]] = [:]
        var isEmpty: Bool { byTitle.isEmpty }

        init(versions: [(String, Version)] = []) {
            for (title, version) in versions where !title.isEmpty {
                byTitle[title, default: []].append(version)
            }
        }

        func versionsOf(title: String, artists: [String], durationSec: Int, exceptId: String? = nil) -> [Version] {
            let key = SongKey.title(title)
            guard !key.isEmpty else { return [] }
            let wanted = SongKey.artists(artists)
            return (byTitle[key] ?? []).filter { $0.id != exceptId && SongKey.sameSong(wanted, durationSec, $0) }
        }
    }
}
