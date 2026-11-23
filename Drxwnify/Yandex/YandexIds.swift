import Foundation

/// Id сущностей Яндекс Музыки внутри приложения: `ym_`-префикс, как `YandexIds` на Android
/// (id Spotify — 22 знака base62 без `_`, поэтому префикс однозначен).
enum YandexIds {
    static let prefix = "ym_"
    static let likedSongsId = "ym_liked"

    static func isYandex(_ id: String?) -> Bool { id?.hasPrefix(prefix) ?? false }
    static func raw(_ id: String) -> String { id.hasPrefix(prefix) ? String(id.dropFirst(prefix.count)) : id }
    static func make(_ raw: String) -> String { prefix + raw }
    static func playlist(owner: String, kind: String) -> String { "\(prefix)\(owner)_\(kind)" }

    /// `ym_<uid>_<kind>` → (uid, kind).
    static func parsePlaylist(_ id: String) -> (String, String)? {
        guard isYandex(id) else { return nil }
        let r = raw(id)
        guard let sep = r.lastIndex(of: "_"), sep != r.startIndex, r.index(after: sep) != r.endIndex else { return nil }
        return (String(r[..<sep]), String(r[r.index(after: sep)...]))
    }

    /// На что указывает ссылка music.yandex.* (Android 2.3.0 `YandexIds.Link`).
    enum Link: Equatable {
        case album(String)
        /// `/users/<логин или uid>/playlists/<kind>`.
        case playlist(owner: String, kind: String)
        /// Новая ссылка «Поделиться» `/playlists/<uuid>` (например `lk.1a2b…`).
        case playlistUuid(String)
    }

    private static let host = try! NSRegularExpression(pattern: #"https?://(?:www\.)?music\.yandex\.(?:ru|com|by|kz|uz)/"#, options: .caseInsensitive)

    static func isLink(_ url: String) -> Bool {
        host.firstMatch(in: url, range: NSRange(url.startIndex..., in: url)) != nil
    }

    /// Ссылка на альбом или плейлист; nil для трека, артиста и чужих сайтов.
    static func parseLink(_ url: String) -> Link? {
        guard let m = host.firstMatch(in: url, range: NSRange(url.startIndex..., in: url)), let r = Range(m.range, in: url) else { return nil }
        let path = String(url[r.upperBound...])
        func groups(_ pattern: String) -> [String]? {
            guard let re = try? NSRegularExpression(pattern: pattern),
                  let g = re.firstMatch(in: path, range: NSRange(path.startIndex..., in: path)) else { return nil }
            return (1..<g.numberOfRanges).compactMap { Range(g.range(at: $0), in: path).map { String(path[$0]) } }
        }
        if let g = groups(#"^album/(\d+)"#), let id = g.first { return .album(id) }
        if let g = groups(#"^users/([^/?#]+)/playlists/(\d+)"#), g.count == 2 {
            return .playlist(owner: g[0].removingPercentEncoding ?? g[0], kind: g[1])
        }
        if let g = groups(#"^playlists/([A-Za-z0-9.\-]+)"#), let id = g.first { return .playlistUuid(id) }
        return nil
    }
}
