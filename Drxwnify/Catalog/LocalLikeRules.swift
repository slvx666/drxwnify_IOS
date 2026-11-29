import Foundation

enum LocalLikeRules {
    struct Query {
        var title: String
        var artists: [String]
        var album: String?
    }

    static func isPlainVideoId(_ id: String) -> Bool {
        id.count == 11 && id.allSatisfy { $0.isLetter || $0.isNumber || $0 == "_" || $0 == "-" }
    }

    static func isCandidate(_ id: String, catalogId: String?, hasCatalogMatch: Bool = false) -> Bool {
        if FallbackIds.catalogId(of: id)?.hasPrefix("src:") == true { return true }
        return isPlainVideoId(id) && catalogId == nil && !hasCatalogMatch
    }

    static func cleaned(title originalTitle: String, artists originalArtists: [String], album originalAlbum: String?, provider: AudioProviderId?) -> [Query] {
        var title = originalTitle
        var artists = originalArtists.filter { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
        var album = originalAlbum?.isEmpty == false ? originalAlbum : nil
        if provider == .SOULSEEK {
            if let folder = artists.first, let separator = folder.range(of: " - ") {
                artists = [String(folder[..<separator.lowerBound]).trimmingCharacters(in: .whitespaces)]
                if album == nil {
                    let value = String(folder[separator.upperBound...]).replacingOccurrences(of: "\\[[^\\]]*]", with: " ", options: .regularExpression)
                    album = value.trimmingCharacters(in: .whitespacesAndNewlines).nilIfEmpty
                }
            }
            if title.range(of: ".*\\.(mp3|flac|m4a|ogg|opus|wav|aac)$", options: [.regularExpression, .caseInsensitive]) != nil {
                title = title.replacingOccurrences(of: "\\.[^.]+$", with: "", options: .regularExpression)
            }
            title = title.replacingOccurrences(of: "^\\s*\\d{1,3}\\s*(?:[-._)]\\s*|\\s+)", with: "", options: .regularExpression)
        }
        let produced = title.replacingOccurrences(of: "[(\\[]\\s*prod\\.?\\s[^)\\]]*[)\\]]", with: " ", options: [.regularExpression, .caseInsensitive])
        title = produced.components(separatedBy: " • ").first?.trimmingCharacters(in: .whitespacesAndNewlines).nilIfEmpty ?? originalTitle
        album = album?.replacingOccurrences(of: "\\[[^\\]]*]|\\((?:\\d{4}|web|flac|mp3|v0|320)[^)]*\\)", with: " ", options: [.regularExpression, .caseInsensitive])
            .trimmingCharacters(in: .whitespacesAndNewlines).nilIfEmpty
        var queries = [Query(title: title, artists: artists, album: album)]
        if let dash = title.range(of: "\\s[-–—]\\s", options: .regularExpression) {
            let left = String(title[..<dash.lowerBound]).trimmingCharacters(in: .whitespaces)
            let right = String(title[dash.upperBound...]).trimmingCharacters(in: .whitespaces)
            if !left.isEmpty && !right.isEmpty {
                let leftKey = normalized(left)
                if artists.contains(where: { normalized($0) == leftKey }) {
                    queries[0].title = right
                } else {
                    queries.append(Query(title: right, artists: [left], album: album))
                }
            }
        }
        return queries
    }

    static func markers(_ text: String) -> Set<String> {
        let value = text.lowercased()
        let patterns = [
            "karaoke": "karaoke|караоке",
            "instrumental": "instrumental|инструментал|минусовка|\\bminus\\b",
            "acapella": "a ?cappella|acapella",
            "cover": "\\bcover\\b|кавер",
            "remix": "remix|\\brmx\\b|ремикс",
            "live": "\\blive\\b|концерт",
            "nightcore": "nightcore",
            "slowed": "slowed|sped ?up|speed ?up|reverb|\\b8d\\b",
        ]
        return Set(patterns.compactMap { key, pattern in
            value.range(of: pattern, options: .regularExpression) == nil ? nil : key
        })
    }

    private static func normalized(_ value: String) -> String {
        String(String.UnicodeScalarView(value.lowercased().unicodeScalars.filter { CharacterSet.alphanumerics.contains($0) }))
    }
}

private extension String {
    var nilIfEmpty: String? { isEmpty ? nil : self }
}
