import Foundation

// Модели каталога Spotify. Поля и имена — как в android/spotify/.../models/*.kt.

struct SpotifyImage: Codable, Hashable {
    var url: String = ""
    var height: Int?
    var width: Int?
}

struct SpotifySimpleArtist: Codable, Hashable {
    var id: String?
    var name: String = ""
    var uri: String?
}

struct SpotifySimpleAlbum: Codable, Hashable {
    var id: String = ""
    var name: String = ""
    var images: [SpotifyImage] = []
    var releaseDate: String?
    var albumType: String?
    var artists: [SpotifySimpleArtist] = []
    var uri: String?
}

struct SpotifyTrack: Codable, Hashable, Identifiable {
    var id: String = ""
    var name: String = ""
    var artists: [SpotifySimpleArtist] = []
    var album: SpotifySimpleAlbum?
    var durationMs: Int = 0
    var explicit: Bool = false
    var isLocal: Bool = false
    var trackNumber: Int?
    var uri: String?
    var popularity: Int?
    var isrc: String?
    /// Число прослушиваний в Spotify, если ответ его содержал.
    var playCount: Int?

    var artistNames: String { artists.map { $0.name }.joined(separator: ", ") }
}

struct SpotifyAlbum: Codable, Hashable, Identifiable {
    var id: String = ""
    var name: String = ""
    var albumType: String?
    var artists: [SpotifySimpleArtist] = []
    var images: [SpotifyImage] = []
    var releaseDate: String?
    var totalTracks: Int = 0
    var tracks: [SpotifyTrack] = []
    var uri: String?

    var artistNames: String { artists.map { $0.name }.joined(separator: ", ") }
    var year: String? { releaseDate.map { String($0.prefix(4)) } }

    /// «Сингл», «Альбом», «Мини-альбом», «Сборник» (как `lib_type_*` на Android).
    var typeTitle: String? {
        switch albumType {
        case "single": return L("lib_type_single")
        case "ep": return L("lib_type_ep")
        case "compilation": return L("lib_type_compilation")
        case "album": return L("lib_type_album")
        default: return nil
        }
    }

    /// Полная дата релиза «11 нояб. 2026 г.» (LIB-029); если известен только год — год.
    var fullDate: String? {
        guard let raw = releaseDate, raw.count >= 10 else { return year }
        let parser = DateFormatter()
        parser.locale = Locale(identifier: "en_US_POSIX")
        parser.dateFormat = "yyyy-MM-dd"
        guard let date = parser.date(from: String(raw.prefix(10))) else { return year }
        let out = DateFormatter()
        out.dateStyle = .medium
        out.timeStyle = .none
        return out.string(from: date)
    }

    var simple: SpotifySimpleAlbum {
        SpotifySimpleAlbum(id: id, name: name, images: images, releaseDate: releaseDate, albumType: albumType, artists: artists, uri: uri)
    }

    var deduplicated: SpotifyAlbum {
        var result = self
        var seen = Set<String>()
        result.tracks = tracks.filter { seen.insert($0.id).inserted }
        return result
    }
}

struct SpotifyArtist: Codable, Hashable, Identifiable {
    var id: String = ""
    var name: String = ""
    var images: [SpotifyImage] = []
    var uri: String?
    var monthlyListeners: Int?
    var followers: Int?
    var biography: String?
}

struct SpotifyPlaylistOwner: Codable, Hashable {
    var id: String = ""
    var displayName: String?
    var uri: String?
}

struct SpotifyPlaylist: Codable, Hashable, Identifiable {
    var id: String = ""
    var name: String = ""
    var description: String?
    var images: [SpotifyImage] = []
    var owner: SpotifyPlaylistOwner?
    var totalTracks: Int = 0
    var uri: String?
    var collaborative: Bool = false
}

/// Трек плейлиста. `uid` нужен GQL-мутациям (удаление, перестановка).
struct SpotifyPlaylistTrack: Codable, Hashable {
    var addedAt: String?
    var track: SpotifyTrack
    var uid: String?
}

/// Строка «Моей медиатеки» Spotify в порядке самого Spotify (закреплённые, затем недавние).
struct SpotifyLibraryEntry: Codable, Hashable, Identifiable {
    enum Kind: String, Codable { case playlist = "PLAYLIST", album = "ALBUM", artist = "ARTIST", likedSongs = "LIKED_SONGS", folder = "FOLDER" }
    /// «Любимые треки» приложения (все лайки), как `APP_LIKED_URI` на Android.
    static let appLikedUri = "meld:liked"
    static let appAlbumPrefix = "meld:album:"
    static let appArtistPrefix = "meld:artist:"

    var kind: Kind
    var id: String
    var uri: String
    var name: String
    /// Владелец плейлиста или исполнители альбома.
    var creator: String?
    var imageUrl: String?
    var albumType: String?
    var pinned: Bool = false
    var addedAt: String?
    var totalCount: Int = 0
    /// Год выпуска альбома (сортировка и фильтр по году, Android 2.3.0); nil — неизвестен, дочитывается по альбому.
    var year: Int? = nil

    static func folder(typeName: String, uri: String, wrapper: JSONObject, pinned: Bool, addedAt: String?) -> SpotifyLibraryEntry? {
        guard typeName.range(of: "Folder", options: .caseInsensitive) != nil else { return nil }
        let data = wrapper.obj("data")
        guard let name = data?.str("name") ?? wrapper.str("name") else { return nil }
        let total = data?.int("playlistCount") ?? data?.int("totalLength") ?? data?.int("numberOfItems")
            ?? wrapper.int("totalLength") ?? wrapper.int("numberOfItems") ?? 0
        return SpotifyLibraryEntry(kind: .folder, id: uri.substringAfterLast(":"), uri: uri, name: name,
                                   pinned: pinned, addedAt: addedAt, totalCount: total)
    }
}

struct SpotifyUser: Codable, Hashable {
    var id: String
    var displayName: String?
    var images: [SpotifyImage] = []
}

struct SpotifyPaging<T> {
    var items: [T] = []
    var total: Int = 0
    var limit: Int = 20
    var offset: Int = 0
}

struct SpotifyHomeItem: Hashable, Identifiable {
    enum Kind { case playlist, album, artist }

    var kind: Kind
    var id: String
    var uri: String
    var name: String
    var subtitle: String?
    var imageUrl: String?
    /// Плейлист: владелец («Spotify» у миксов и редакторских) и «для кого» у личных миксов.
    var owner: String?
    var madeFor: String?
}

struct SpotifyHomeSection: Identifiable {
    var uri: String
    var title: String?
    var typename: String
    var items: [SpotifyHomeItem]

    var id: String { uri + (title ?? "") }
}

struct SpotifyHomeFeed {
    var greeting: String?
    var sections: [SpotifyHomeSection]
}

struct SpotifySearchResult {
    var tracks: [SpotifyTrack] = []
    var tracksTotal = 0
    var albums: [SpotifyAlbum] = []
    var artists: [SpotifyArtist] = []
    var playlists: [SpotifyPlaylist] = []
    var podcasts: [YtmPodcast] = []

    var isEmpty: Bool { tracks.isEmpty && albums.isEmpty && artists.isEmpty && playlists.isEmpty && podcasts.isEmpty }
}

struct SpotifyArtistDiscography {
    var albums: [SpotifyAlbum] = []
    var singles: [SpotifyAlbum] = []
    var compilations: [SpotifyAlbum] = []
    var latest: SpotifyAlbum?

    var allReleases: [SpotifyAlbum] { albums + singles + compilations }

    static func mergeReleases(_ overview: [SpotifyAlbum], _ rest: [SpotifyAlbum]) -> [SpotifyAlbum] {
        var byId: [String: SpotifyAlbum] = [:]
        for album in overview + rest where !album.id.isEmpty {
            let score = (album.releaseDate == nil ? 0 : 2) + (album.images.isEmpty ? 0 : 1)
            guard let current = byId[album.id] else {
                byId[album.id] = album
                continue
            }
            let currentScore = (current.releaseDate == nil ? 0 : 2) + (current.images.isEmpty ? 0 : 1)
            if score > currentScore { byId[album.id] = album }
        }
        return byId.values.sorted { $0.releaseDate ?? "" > $1.releaseDate ?? "" }
    }
}

struct SpotifyInternalToken {
    let accessToken: String
    let accessTokenExpirationTimestampMs: Int64
    let isAnonymous: Bool
}

struct SpotifyError: Error, LocalizedError {
    let statusCode: Int
    let message: String
    var retryAfterSec: Int = 0

    var errorDescription: String? { message }
}

extension Array where Element == SpotifyImage {
    /// Самая маленькая картинка не уже `minWidth` (для списков), иначе самая большая.
    func best(minWidth: Int) -> String? {
        let known = filter { $0.width != nil }.sorted { ($0.width ?? 0) < ($1.width ?? 0) }
        if let fit = known.first(where: { ($0.width ?? 0) >= minWidth }) { return fit.url }
        return known.last?.url ?? first?.url
    }
}
