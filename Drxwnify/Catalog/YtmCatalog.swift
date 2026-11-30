import Foundation

final class YtmCatalog {
    enum SearchFilter {
        case songs, videos, albums, artists, playlists, podcasts

        var params: String? {
            switch self {
            case .songs: return "EgWKAQIIAWoKEAkQBRAKEAMQBA%3D%3D"
            case .videos: return "EgWKAQIQAWoKEAkQChAFEAMQBA%3D%3D"
            case .albums: return "EgWKAQIYAWoKEAkQChAFEAMQBA%3D%3D"
            case .artists: return "EgWKAQIgAWoKEAkQChAFEAMQBA%3D%3D"
            case .playlists: return nil
            case .podcasts: return "EgWKAQJQAWoKEAkQChAFEAMQBA%3D%3D"
            }
        }
    }

    struct ArtistPage {
        var artist: SpotifyArtist
        var topTracks: [SpotifyTrack]
        var discography: SpotifyArtistDiscography
        var related: [SpotifyArtist]
    }

    struct PlaylistPage {
        var playlist: SpotifyPlaylist
        var tracks: [SpotifyTrack]
    }

    struct BrowseItem: Identifiable {
        enum Kind {
            case track(SpotifyTrack)
            case album(SpotifyAlbum)
            case artist(SpotifyArtist)
            case playlist(SpotifyPlaylist)
            case podcast(YtmPodcast)
        }

        let kind: Kind
        var id: String {
            switch kind {
            case .track(let value): return value.id
            case .album(let value): return value.id
            case .artist(let value): return value.id
            case .playlist(let value): return value.id
            case .podcast(let value): return value.id
            }
        }
    }

    struct BrowseSection: Identifiable {
        var title: String
        var items: [BrowseItem]
        var browseId: String?
        var params: String?
        var id: String { "\(title)|\(browseId ?? "")|\(params ?? "")" }
    }

    enum Entity {
        case song(YouTubeProvider.Song)
        case album(SpotifyAlbum)
        case artist(SpotifyArtist)
        case playlist(SpotifyPlaylist)
        case podcast(YtmPodcast)
    }

    private static let remixVersion = "1.20260213.01.00"
    private static let webUA = "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/140.0.0.0 Safari/537.36"
    private let cacheLock = NSLock()
    private var artistPages: [String: (at: Date, page: ArtistPage)] = [:]
    private var playlistPages: [String: (at: Date, page: PlaylistPage)] = [:]
    private var libraryCache: (at: Date, entries: [SpotifyLibraryEntry])?
    static let prefix = YouTubeProvider.catalogPrefix
    static let likedSongsId = "ytm_liked"

    static func isYtm(_ id: String) -> Bool { id.hasPrefix(prefix) }
    static func isVideoId(_ id: String) -> Bool {
        id.count == 11 && id.allSatisfy { $0.isLetter || $0.isNumber || $0 == "_" || $0 == "-" }
    }
    static func rawTrackId(_ id: String) -> String { isYtm(id) ? raw(id) : id }
    static func raw(_ id: String) -> String { String(id.dropFirst(prefix.count)) }
    static func entity(_ raw: String) -> String { prefix + (raw.hasPrefix("VL") ? String(raw.dropFirst(2)) : raw) }

    func search(_ text: String, filter: SearchFilter? = nil) async throws -> SpotifySearchResult {
        if filter == .playlists {
            async let featured = search(text, params: "EgeKAQQoADgBagwQDhAKEAMQBRAJEAQ%3D", filter: .playlists)
            async let community = search(text, params: "EgeKAQQoAEABagoQAxAEEAoQCRAF", filter: .playlists)
            var result = try await featured
            let other = try await community
            var seen = Set(result.playlists.map { $0.id })
            result.playlists.append(contentsOf: other.playlists.filter { seen.insert($0.id).inserted })
            return result
        }
        return try await search(text, params: filter?.params, filter: filter)
    }

    private func search(_ text: String, params: String?, filter: SearchFilter?) async throws -> SpotifySearchResult {
        var body: JSONObject = [
            "context": ["client": ["clientName": "WEB_REMIX", "clientVersion": Self.remixVersion, "hl": "en", "gl": "US"]],
            "query": text,
        ]
        if let params { body["params"] = params.removingPercentEncoding ?? params }
        let root = try await post("search", body: body)
        return Self.parseSearch(root, filter: filter)
    }

    func album(_ id: String) async throws -> SpotifyAlbum {
        let browseId = Self.raw(id)
        let root = try await browse(browseId)
        let contents = root.obj("contents")
        if let two = contents?.obj("twoColumnBrowseResultsRenderer") {
            let sections = two.objects("tabs").first?.obj("tabRenderer")?.obj("content")?.obj("sectionListRenderer")?.objects("contents") ?? []
            guard let header = sections.first?.obj("musicResponsiveHeaderRenderer"),
                  let playlistId = root.obj("microformat")?.obj("microformatDataRenderer")?.str("urlCanonical")?.substringAfterLast("=") else {
                throw SpotifyError(statusCode: 500, message: "Invalid YouTube album response")
            }
            let page = try await playlistPage(playlistId)
            var album = SpotifyAlbum()
            album.id = id
            album.name = Self.text(header.obj("title")) ?? page.playlist.name
            album.albumType = page.tracks.count <= 3 ? "single" : (page.tracks.count <= 6 ? "ep" : "album")
            album.artists = Self.artists(header.obj("straplineTextOne"))
            album.releaseDate = Self.runs(header.obj("subtitle")).compactMap { Int($0) }.last.map(String.init)
            album.images = Self.images(header.obj("thumbnail")?.obj("musicThumbnailRenderer"))
            album.uri = "ytm:album:\(browseId)"
            let simple = SpotifySimpleAlbum(id: id, name: album.name, images: album.images, releaseDate: album.releaseDate,
                                            albumType: album.albumType, artists: album.artists, uri: album.uri)
            album.totalTracks = page.tracks.count
            album.tracks = page.tracks.enumerated().map { index, track in
                var copy = track
                copy.album = simple
                copy.trackNumber = index + 1
                return copy
            }
            return album
        }

        guard let header = root.obj("header")?.obj("musicDetailHeaderRenderer") else {
            throw SpotifyError(statusCode: 500, message: "Invalid YouTube album response")
        }
        let sections = Self.singleColumnSections(root)
        let songs = sections.flatMap { $0.obj("musicShelfRenderer")?.objects("contents") ?? [] }.compactMap(YouTubeProvider.parseSong)
        var album = SpotifyAlbum()
        album.id = id
        album.name = Self.text(header.obj("title")) ?? ""
        album.artists = Self.artists(header.obj("subtitle"))
        album.releaseDate = Self.runs(header.obj("subtitle")).compactMap { Int($0) }.last.map(String.init)
        album.images = Self.images(header.obj("thumbnail")?.obj("croppedSquareThumbnailRenderer"))
        album.albumType = songs.count <= 3 ? "single" : (songs.count <= 6 ? "ep" : "album")
        album.totalTracks = songs.count
        album.uri = "ytm:album:\(browseId)"
        let simple = SpotifySimpleAlbum(id: id, name: album.name, images: album.images, releaseDate: album.releaseDate,
                                        albumType: album.albumType, artists: album.artists, uri: album.uri)
        album.tracks = songs.enumerated().map { index, song in
            var track = Self.track(song)
            track.album = simple
            track.trackNumber = index + 1
            return track
        }
        return album
    }

    func artist(_ id: String) async throws -> ArtistPage {
        let cached = cacheLock.withLockedValue { artistPages[id] }
        if let cached, Date().timeIntervalSince(cached.at) < 300 { return cached.page }
        let root = try await browse(Self.raw(id))
        let page = try Self.parseArtist(root, id: id)
        cacheLock.withLockedValue { artistPages[id] = (Date(), page) }
        return page
    }

    func browsePage(_ id: String, params: String? = nil) async throws -> [BrowseSection] {
        var body: JSONObject = [
            "context": ["client": ["clientName": "WEB_REMIX", "clientVersion": Self.remixVersion, "hl": "en", "gl": "US"]],
            "browseId": id,
        ]
        if let params, !params.isEmpty { body["params"] = params.removingPercentEncoding ?? params }
        return Self.parseBrowseSections(try await post("browse", body: body))
    }

    func explore() async throws -> [BrowseSection] {
        try await browsePage("FEmusic_explore")
    }

    func likedSongs(limit: Int, offset: Int) async throws -> SpotifyPaging<SpotifyPlaylistTrack> {
        let page = try await playlistPage("LM")
        let items = page.tracks.dropFirst(offset).prefix(limit).map { SpotifyPlaylistTrack(track: $0) }
        return SpotifyPaging(items: items, total: page.tracks.count, limit: limit, offset: offset)
    }

    func setLiked(_ id: String, liked: Bool) async throws {
        let videoId = Self.rawTrackId(id)
        guard Self.isVideoId(videoId), YouTubeAuth.isLoggedIn else {
            throw SpotifyError(statusCode: 401, message: "YouTube account not linked")
        }
        _ = try await post(liked ? "like/like" : "like/removelike", body: [
            "context": ["client": ["clientName": "WEB_REMIX", "clientVersion": Self.remixVersion, "hl": "en", "gl": "US"]],
            "target": ["videoId": videoId],
        ])
        cacheLock.withLockedValue { playlistPages.removeValue(forKey: Self.entity("LM")) }
        libraryCache = nil
    }

    func playlist(_ id: String) async throws -> SpotifyPlaylist {
        if id == Self.likedSongsId {
            let count = try await playlistPage("LM").tracks.count
            return SpotifyPlaylist(id: id, name: L("liked_songs"), totalTracks: count, uri: "ytm:collection")
        }
        return try await playlistPage(Self.raw(id)).playlist
    }

    func library(likedSongsName: String) async throws -> [SpotifyLibraryEntry] {
        if let cached = libraryCache, Date().timeIntervalSince(cached.at) < 300 { return cached.entries }
        guard YouTubeAuth.isLoggedIn else { throw SpotifyError(statusCode: 401, message: "YouTube account not linked") }
        async let playlistsRoot = browse("FEmusic_liked_playlists")
        async let albumsRoot = browse("FEmusic_liked_albums")
        async let corporateArtists = browse("FEmusic_library_corporate_artists")
        let roots = try await [playlistsRoot, albumsRoot, corporateArtists]
        var entries = [SpotifyLibraryEntry(kind: .likedSongs, id: Self.likedSongsId, uri: "ytm:collection",
                                           name: likedSongsName, pinned: true,
                                           totalCount: (try? await playlistPage("LM").tracks.count) ?? 0)]
        for (index, root) in roots.enumerated() {
            for item in Self.libraryItems(root) {
                guard let entity = Self.parseResponsive(item) ?? Self.parseTwoRow(item) else { continue }
                switch entity {
                case .playlist(let playlist) where index == 0:
                    guard playlist.id != Self.entity("LM"), playlist.id != Self.entity("SE") else { continue }
                    entries.append(SpotifyLibraryEntry(kind: .playlist, id: playlist.id, uri: playlist.uri ?? "", name: playlist.name,
                                                       creator: playlist.owner?.displayName, imageUrl: playlist.images.first?.url,
                                                       totalCount: playlist.totalTracks))
                case .album(let album) where index == 1:
                    entries.append(SpotifyLibraryEntry(kind: .album, id: album.id, uri: album.uri ?? "", name: album.name,
                                                       creator: album.artists.map(\.name).joined(separator: ", "),
                                                       imageUrl: album.images.first?.url, albumType: album.albumType,
                                                       year: album.releaseDate.flatMap { Int($0.prefix(4)) }))
                case .artist(let artist) where index == 2:
                    entries.append(SpotifyLibraryEntry(kind: .artist, id: artist.id, uri: artist.uri ?? "", name: artist.name,
                                                       imageUrl: artist.images.first?.url))
                default: continue
                }
            }
        }
        if entries.filter({ $0.kind == .artist }).isEmpty {
            let root = try await browse("FEmusic_library_corpus_artists")
            for item in Self.libraryItems(root) {
                guard case .artist(let artist)? = Self.parseResponsive(item) ?? Self.parseTwoRow(item) else { continue }
                entries.append(SpotifyLibraryEntry(kind: .artist, id: artist.id, uri: artist.uri ?? "", name: artist.name,
                                                   imageUrl: artist.images.first?.url))
            }
        }
        libraryCache = (Date(), entries)
        return entries
    }

    func isAlbumSaved(_ id: String) async throws -> Bool {
        try await library(likedSongsName: L("liked_songs")).contains { $0.kind == .album && $0.id == id }
    }

    func setAlbumSaved(_ id: String, saved: Bool) async throws {
        let playlistId = try await albumPlaylistId(id)
        try await setPlaylistSavedRaw(playlistId, saved: saved)
    }

    func isPlaylistSaved(_ id: String) async throws -> Bool {
        try await library(likedSongsName: L("liked_songs")).contains { $0.kind == .playlist && $0.id == id }
    }

    func setPlaylistSaved(_ id: String, saved: Bool) async throws {
        try await setPlaylistSavedRaw(Self.raw(id), saved: saved)
    }

    func setPlaylistSavedRaw(_ rawId: String, saved: Bool) async throws {
        guard YouTubeAuth.isLoggedIn else { throw SpotifyError(statusCode: 401, message: "YouTube account not linked") }
        _ = try await post(saved ? "like/like" : "like/removelike", body: [
            "context": ["client": ["clientName": "WEB_REMIX", "clientVersion": Self.remixVersion, "hl": "en", "gl": "US"]],
            "target": ["playlistId": rawId],
        ])
        libraryCache = nil
    }

    private func albumPlaylistId(_ id: String) async throws -> String {
        let root = try await browse(Self.raw(id))
        guard let value = root.obj("microformat")?.obj("microformatDataRenderer")?.str("urlCanonical")?.substringAfterLast("="),
              !value.isEmpty else { throw SpotifyError(statusCode: 404, message: "YouTube album playlist not found") }
        return value
    }

    func isFollowingArtist(_ id: String) async throws -> Bool {
        if try await library(likedSongsName: L("liked_songs")).contains(where: { $0.kind == .artist && $0.id == id }) { return true }
        let root = try await browse(Self.raw(id))
        let header = root.obj("header")
        let immersive = header?.obj("musicImmersiveHeaderRenderer")?.obj("subscriptionButton")?.obj("subscribeButtonRenderer")
        let visual = header?.obj("musicVisualHeaderRenderer")?.obj("subscriptionButton")?.obj("subscribeButtonRenderer")
        return immersive?.bool("subscribed") ?? visual?.bool("subscribed") ?? false
    }

    func setFollowingArtist(_ id: String, follow: Bool) async throws {
        guard YouTubeAuth.isLoggedIn else { throw SpotifyError(statusCode: 401, message: "YouTube account not linked") }
        _ = try await post(follow ? "subscription/subscribe" : "subscription/unsubscribe", body: [
            "context": ["client": ["clientName": "WEB_REMIX", "clientVersion": Self.remixVersion, "hl": "en", "gl": "US"]],
            "channelIds": [Self.raw(id)],
            "params": "EgIIAhgA",
        ])
        libraryCache = nil
        cacheLock.withLockedValue { artistPages.removeValue(forKey: id) }
    }

    func playlistTracks(_ id: String, limit: Int, offset: Int) async throws -> SpotifyPaging<SpotifyPlaylistTrack> {
        let page = try await playlistPage(Self.raw(id))
        let items = page.tracks.dropFirst(offset).prefix(limit).map { SpotifyPlaylistTrack(track: $0) }
        return SpotifyPaging(items: items, total: page.tracks.count, limit: limit, offset: offset)
    }

    private func playlistPage(_ rawId: String) async throws -> PlaylistPage {
        let cacheId = Self.entity(rawId)
        let cached = cacheLock.withLockedValue { playlistPages[cacheId] }
        if let cached, Date().timeIntervalSince(cached.at) < 300 { return cached.page }
        let id = rawId.hasPrefix("VL") ? rawId : "VL" + rawId
        let root = try await browse(id)
        let page = try Self.parsePlaylist(root, id: cacheId)
        cacheLock.withLockedValue { playlistPages[cacheId] = (Date(), page) }
        return page
    }

    func browse(_ id: String) async throws -> JSONObject {
        try await post("browse", body: [
            "context": ["client": ["clientName": "WEB_REMIX", "clientVersion": Self.remixVersion, "hl": "en", "gl": "US"]],
            "browseId": id,
        ])
    }

    func post(_ operation: String, body: JSONObject) async throws -> JSONObject {
        var request = URLRequest(url: URL(string: "https://music.youtube.com/youtubei/v1/\(operation)?prettyPrint=false")!)
        request.httpMethod = "POST"
        request.timeoutInterval = 10
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue(Self.webUA, forHTTPHeaderField: "User-Agent")
        request.setValue("67", forHTTPHeaderField: "X-YouTube-Client-Name")
        request.setValue(Self.remixVersion, forHTTPHeaderField: "X-YouTube-Client-Version")
        request.setValue("https://music.youtube.com", forHTTPHeaderField: "Origin")
        request.setValue("https://music.youtube.com/", forHTTPHeaderField: "Referer")
        if YouTubeAuth.isLoggedIn {
            if let cookies = YouTubeAuth.cookies { request.setValue(cookies, forHTTPHeaderField: "Cookie") }
            if let authorization = YouTubeAuth.authorizationHeader { request.setValue(authorization, forHTTPHeaderField: "Authorization") }
        }
        request.httpBody = JSON.data(body)
        let response = try await HTTP.send(request)
        guard response.isSuccess, let root = JSON.object(response.data) else {
            throw SpotifyError(statusCode: response.status, message: "YouTube HTTP \(response.status)")
        }
        return root
    }

    static func parseSearch(_ root: JSONObject, filter: SearchFilter?) -> SpotifySearchResult {
        let tabs = root.obj("contents")?.obj("tabbedSearchResultsRenderer")?.objects("tabs") ?? []
        let sections = tabs.first?.obj("tabRenderer")?.obj("content")?.obj("sectionListRenderer")?.objects("contents") ?? []
        var result = SpotifySearchResult()
        var trackIds = Set<String>()
        var albumIds = Set<String>()
        var artistIds = Set<String>()
        var playlistIds = Set<String>()
        var podcastIds = Set<String>()
        for section in sections {
            let items = section.obj("musicShelfRenderer")?.objects("contents")
                ?? section.obj("itemSectionRenderer")?.objects("contents") ?? []
            for item in items {
                guard let entity = parseResponsive(item) else { continue }
                switch entity {
                case .song(let song):
                    guard filter == nil || filter == .songs || filter == .videos else { continue }
                    let track = self.track(song)
                    if trackIds.insert(track.id).inserted { result.tracks.append(track) }
                case .album(let album):
                    guard filter == nil || filter == .albums else { continue }
                    if albumIds.insert(album.id).inserted { result.albums.append(album) }
                case .artist(let artist):
                    guard filter == nil || filter == .artists else { continue }
                    if artistIds.insert(artist.id).inserted { result.artists.append(artist) }
                case .playlist(let playlist):
                    guard filter == nil || filter == .playlists else { continue }
                    if playlistIds.insert(playlist.id).inserted { result.playlists.append(playlist) }
                case .podcast(let podcast):
                    guard filter == nil || filter == .podcasts else { continue }
                    if podcastIds.insert(podcast.id).inserted { result.podcasts.append(podcast) }
                }
            }
        }
        result.tracksTotal = result.tracks.count
        return result
    }

    static func parseResponsive(_ item: JSONObject) -> Entity? {
        guard let renderer = item.obj("musicResponsiveListItemRenderer") else { return nil }
        let columns = renderer.objects("flexColumns").map {
            $0.obj("musicResponsiveListItemFlexColumnRenderer")?.obj("text")?.objects("runs") ?? []
        }
        if columns.count > 1, let song = YouTubeProvider.parseSong(item) {
            let pageType = self.pageType(columns.first?.first)
            if pageType != "MUSIC_PAGE_TYPE_ALBUM" && pageType != "MUSIC_PAGE_TYPE_PLAYLIST" && pageType != "MUSIC_PAGE_TYPE_ARTIST" {
                return .song(song)
            }
        }
        guard let browse = renderer.obj("navigationEndpoint")?.obj("browseEndpoint") ?? columns.first?.first?.obj("navigationEndpoint")?.obj("browseEndpoint"),
              let rawId = browse.str("browseId"), let title = columns.first?.first?.str("text") else { return nil }
        let type = pageTypeFromBrowse(browse) ?? pageType(columns.count > 1 ? columns[1].first : nil)
        let thumbnail = images(renderer.obj("thumbnail")?.obj("musicThumbnailRenderer"))
        switch type {
        case "MUSIC_PAGE_TYPE_ARTIST", "MUSIC_PAGE_TYPE_USER_CHANNEL":
            guard type == "MUSIC_PAGE_TYPE_ARTIST" else { return nil }
            return .artist(SpotifyArtist(id: entity(rawId), name: title, images: thumbnail, uri: "ytm:artist:\(rawId)"))
        case "MUSIC_PAGE_TYPE_ALBUM":
            let metadata = columns.count > 1 ? columns[1] : []
            let artists = metadata.compactMap { run -> SpotifySimpleArtist? in
                guard pageType(run) == "MUSIC_PAGE_TYPE_ARTIST", let name = run.str("text") else { return nil }
                let id = run.obj("navigationEndpoint")?.obj("browseEndpoint")?.str("browseId").map(entity)
                return SpotifySimpleArtist(id: id, name: name)
            }
            let fallback = artists.isEmpty ? metadata.filter { run in
                guard let text = run.str("text") else { return false }
                return text != "•" && Int(text) == nil && !["Album", "Single", "EP", "Compilation"].contains(text)
            }.map { SpotifySimpleArtist(name: $0.str("text") ?? "") } : []
            let year = metadata.compactMap { $0.str("text").flatMap(Int.init) }.last
            let kind = metadata.first?.str("text")?.lowercased()
            let albumType = kind == "single" ? "single" : (kind == "ep" ? "ep" : (kind == "compilation" ? "compilation" : "album"))
            return .album(SpotifyAlbum(id: entity(rawId), name: title, albumType: albumType,
                                       artists: artists.isEmpty ? fallback : artists, images: thumbnail,
                                       releaseDate: year.map(String.init), uri: "ytm:album:\(rawId)"))
        case "MUSIC_PAGE_TYPE_PLAYLIST":
            let metadata = columns.count > 1 ? columns[1] : []
            let ownerRun = metadata.first { pageType($0) == "MUSIC_PAGE_TYPE_USER_CHANNEL" }
                ?? metadata.first { run in
                    guard let text = run.str("text") else { return false }
                    return text != "•" && text != "Playlist" && Int(text.filter { $0.isNumber }) == nil
                }
            let count = metadata.reversed().compactMap { $0.str("text") }.first { !$0.filter { $0.isNumber }.isEmpty }
                .flatMap { Int($0.filter { $0.isNumber }) } ?? 0
            let owner = ownerRun.map { SpotifyPlaylistOwner(id: $0.obj("navigationEndpoint")?.obj("browseEndpoint")?.str("browseId") ?? "", displayName: $0.str("text")) }
            return .playlist(SpotifyPlaylist(id: entity(rawId), name: title, images: thumbnail, owner: owner,
                                             totalTracks: count, uri: "ytm:playlist:\(entity(rawId).dropFirst(prefix.count))"))
        case "MUSIC_PAGE_TYPE_PODCAST_SHOW_DETAIL_PAGE":
            return .podcast(YtmPodcast(id: rawId, title: title,
                                       author: columns.count > 1 ? columns[1].compactMap { $0.str("text") }.first : nil,
                                       thumbnail: thumbnail.last?.url))
        default:
            return nil
        }
    }

    static func parseBrowseSections(_ root: JSONObject) -> [BrowseSection] {
        var result: [BrowseSection] = []
        for section in singleColumnSections(root) {
            if let shelf = section.obj("musicShelfRenderer") {
                let items = shelf.objects("contents").compactMap(parseResponsive).compactMap(browseItem)
                let endpoint = shelf.obj("bottomEndpoint")?.obj("browseEndpoint")
                appendSection(title: text(shelf.obj("title")) ?? "", items: items, endpoint: endpoint, to: &result)
            }
            if let carousel = section.obj("musicCarouselShelfRenderer") {
                let header = carousel.obj("header")?.obj("musicCarouselShelfBasicHeaderRenderer")
                let endpoint = header?.obj("moreContentButton")?.obj("buttonRenderer")?.obj("navigationEndpoint")?.obj("browseEndpoint")
                let items = carousel.objects("contents").compactMap { parseResponsive($0) ?? parseTwoRow($0) }.compactMap(browseItem)
                appendSection(title: text(header?.obj("title")) ?? "", items: items, endpoint: endpoint, to: &result)
            }
            if let grid = section.obj("gridRenderer") {
                let items = grid.objects("items").compactMap { parseResponsive($0) ?? parseTwoRow($0) }.compactMap(browseItem)
                appendSection(title: text(grid.obj("header")?.obj("gridHeaderRenderer")?.obj("title")) ?? "", items: items, endpoint: nil, to: &result)
            }
            if let itemSection = section.obj("itemSectionRenderer") {
                let items = itemSection.objects("contents").compactMap { parseResponsive($0) ?? parseTwoRow($0) }.compactMap(browseItem)
                appendSection(title: "", items: items, endpoint: nil, to: &result)
            }
        }
        return result
    }

    private static func appendSection(title: String, items: [BrowseItem], endpoint: JSONObject?, to result: inout [BrowseSection]) {
        guard !items.isEmpty else { return }
        var seen = Set<String>()
        let unique = items.filter { seen.insert($0.id).inserted }
        result.append(BrowseSection(title: title, items: unique,
                                    browseId: endpoint?.str("browseId"),
                                    params: endpoint?.str("params")))
    }

    private static func browseItem(_ entity: Entity) -> BrowseItem? {
        switch entity {
        case .song(let song): return BrowseItem(kind: .track(track(song)))
        case .album(let album): return BrowseItem(kind: .album(album))
        case .artist(let artist): return BrowseItem(kind: .artist(artist))
        case .playlist(let playlist): return BrowseItem(kind: .playlist(playlist))
        case .podcast(let podcast): return BrowseItem(kind: .podcast(podcast))
        }
    }

    private static func parseArtist(_ root: JSONObject, id: String) throws -> ArtistPage {
        let header = root.obj("header")
        let immersive = header?.obj("musicImmersiveHeaderRenderer")
        let visual = header?.obj("musicVisualHeaderRenderer")
        let plain = header?.obj("musicHeaderRenderer")
        guard let title = text(immersive?.obj("title") ?? visual?.obj("title") ?? plain?.obj("title")), !title.isEmpty else {
            throw SpotifyError(statusCode: 500, message: "Invalid YouTube artist response")
        }
        let thumb = immersive?.obj("thumbnail")?.obj("musicThumbnailRenderer")
            ?? visual?.obj("foregroundThumbnail")?.obj("musicThumbnailRenderer")
            ?? header?.obj("musicDetailHeaderRenderer")?.obj("thumbnail")?.obj("musicThumbnailRenderer")
        let artist = SpotifyArtist(id: id, name: title, images: images(thumb), uri: "ytm:artist:\(raw(id))",
                                   biography: text(immersive?.obj("description")))
        var page = ArtistPage(artist: artist, topTracks: [], discography: SpotifyArtistDiscography(), related: [])
        var trackIds = Set<String>()
        var albumIds = Set<String>()
        var artistIds = Set<String>()
        for section in singleColumnSections(root) {
            if let shelf = section.obj("musicShelfRenderer") {
                for item in shelf.objects("contents") {
                    guard case .song(let song)? = parseResponsive(item) else { continue }
                    let track = self.track(song)
                    if trackIds.insert(track.id).inserted { page.topTracks.append(track) }
                }
            }
            let carousel = section.obj("musicCarouselShelfRenderer")
            let sectionTitle = text(carousel?.obj("header")?.obj("musicCarouselShelfBasicHeaderRenderer")?.obj("title"))?.lowercased() ?? ""
            for item in carousel?.objects("contents") ?? [] {
                guard let entity = parseTwoRow(item) else { continue }
                switch entity {
                case .song(let song):
                    let track = self.track(song)
                    if trackIds.insert(track.id).inserted { page.topTracks.append(track) }
                case .album(let album):
                    guard albumIds.insert(album.id).inserted else { continue }
                    if sectionTitle.contains("single") || sectionTitle.contains("сингл") || sectionTitle == "ep" || sectionTitle.contains(" ep") {
                        page.discography.singles.append(album)
                    } else if sectionTitle.contains("compilation") || sectionTitle.contains("сборник") {
                        page.discography.compilations.append(album)
                    } else {
                        page.discography.albums.append(album)
                    }
                case .artist(let related):
                    if related.id != id && artistIds.insert(related.id).inserted { page.related.append(related) }
                case .playlist, .podcast:
                    continue
                }
            }
        }
        page.topTracks = Array(page.topTracks.prefix(30))
        page.discography.latest = (page.discography.albums + page.discography.singles + page.discography.compilations)
            .sorted { ($0.releaseDate ?? "") > ($1.releaseDate ?? "") }.first
        return page
    }

    static func parseTwoRow(_ item: JSONObject) -> Entity? {
        guard let renderer = item.obj("musicTwoRowItemRenderer"),
              let title = text(renderer.obj("title")) else { return nil }
        let browse = renderer.obj("navigationEndpoint")?.obj("browseEndpoint")
        let watch = renderer.obj("navigationEndpoint")?.obj("watchEndpoint")
        let thumb = images(renderer.obj("thumbnailRenderer")?.obj("musicThumbnailRenderer"))
        let subtitle = runs(renderer.obj("subtitle"))
        if let videoId = watch?.str("videoId") {
            let artistNames = subtitle.filter { $0 != "•" && Int($0) == nil && parseDuration($0) == nil }
            return .song(YouTubeProvider.Song(videoId: videoId, title: title, artists: artistNames,
                                              durationSec: subtitle.compactMap(parseDuration).first, thumbnail: thumb.last?.url))
        }
        guard let rawId = browse?.str("browseId") else { return nil }
        switch pageTypeFromBrowse(browse!) {
        case "MUSIC_PAGE_TYPE_ALBUM":
            return .album(SpotifyAlbum(id: entity(rawId), name: title, albumType: "album", images: thumb,
                                       releaseDate: subtitle.compactMap { Int($0) }.last.map(String.init), uri: "ytm:album:\(rawId)"))
        case "MUSIC_PAGE_TYPE_ARTIST":
            return .artist(SpotifyArtist(id: entity(rawId), name: title, images: thumb, uri: "ytm:artist:\(rawId)"))
        case "MUSIC_PAGE_TYPE_PLAYLIST":
            let owner = subtitle.first.map { SpotifyPlaylistOwner(id: "", displayName: $0) }
            return .playlist(SpotifyPlaylist(id: entity(rawId), name: title, images: thumb, owner: owner, uri: "ytm:playlist:\(rawId)"))
        case "MUSIC_PAGE_TYPE_PODCAST_SHOW_DETAIL_PAGE":
            return .podcast(YtmPodcast(id: rawId, title: title, author: subtitle.first, thumbnail: thumb.last?.url))
        default:
            return nil
        }
    }

    private static func parsePlaylist(_ root: JSONObject, id: String) throws -> PlaylistPage {
        guard let two = root.obj("contents")?.obj("twoColumnBrowseResultsRenderer") else {
            throw SpotifyError(statusCode: 500, message: "Invalid YouTube playlist response")
        }
        let primary = two.objects("tabs").first?.obj("tabRenderer")?.obj("content")?.obj("sectionListRenderer")?.objects("contents") ?? []
        let header = primary.first?.obj("musicResponsiveHeaderRenderer") ?? primary.first?.obj("musicDetailHeaderRenderer")
        guard let header, let title = text(header.obj("title")) else {
            throw SpotifyError(statusCode: 500, message: "Invalid YouTube playlist response")
        }
        let secondary = two.obj("secondaryContents")?.obj("sectionListRenderer")?.objects("contents") ?? []
        let items = secondary.flatMap { section -> [JSONObject] in
            (section.obj("musicPlaylistShelfRenderer") ?? section.obj("musicShelfRenderer"))?.objects("contents") ?? []
        }
        let tracks = items.compactMap(YouTubeProvider.parseSong).map(track)
        let ownerRuns = runs(header.obj("straplineTextOne"))
        let owner = ownerRuns.first.map { SpotifyPlaylistOwner(id: "", displayName: $0) }
        let playlist = SpotifyPlaylist(id: id, name: title, description: text(header.obj("description")),
                                       images: images(header.obj("thumbnail")?.obj("musicThumbnailRenderer")), owner: owner,
                                       totalTracks: tracks.count, uri: "ytm:playlist:\(raw(id))")
        return PlaylistPage(playlist: playlist, tracks: tracks)
    }

    static func track(_ song: YouTubeProvider.Song) -> SpotifyTrack {
        SpotifyTrack(id: song.videoId, name: song.title,
                     artists: song.artists.map { SpotifySimpleArtist(name: $0) },
                     album: song.thumbnail.map { SpotifySimpleAlbum(images: [SpotifyImage(url: $0)]) },
                     durationMs: (song.durationSec ?? 0) * 1000, uri: "ytm:track:\(song.videoId)")
    }

    static func libraryItems(_ root: JSONObject) -> [JSONObject] {
        let single = singleColumnSections(root)
        if !single.isEmpty {
            return single.flatMap { section in
                section.obj("musicShelfRenderer")?.objects("contents")
                    ?? section.obj("gridRenderer")?.objects("items")
                    ?? section.obj("itemSectionRenderer")?.objects("contents") ?? []
            }
        }
        let two = root.obj("contents")?.obj("twoColumnBrowseResultsRenderer")?.objects("tabs").first?
            .obj("tabRenderer")?.obj("content")?.obj("sectionListRenderer")?.objects("contents") ?? []
        return two.flatMap { section in
            section.obj("musicShelfRenderer")?.objects("contents")
                ?? section.obj("gridRenderer")?.objects("items")
                ?? section.obj("itemSectionRenderer")?.objects("contents") ?? []
        }
    }

    static func singleColumnSections(_ root: JSONObject) -> [JSONObject] {
        root.obj("contents")?.obj("singleColumnBrowseResultsRenderer")?.objects("tabs").first?
            .obj("tabRenderer")?.obj("content")?.obj("sectionListRenderer")?.objects("contents") ?? []
    }

    private static func runs(_ object: JSONObject?) -> [String] {
        object?.objects("runs").compactMap { $0.str("text") } ?? []
    }

    private static func text(_ object: JSONObject?) -> String? {
        let value = runs(object).joined()
        return value.isEmpty ? nil : value
    }

    private static func artists(_ object: JSONObject?) -> [SpotifySimpleArtist] {
        (object?.objects("runs") ?? []).compactMap { run in
            guard let name = run.str("text"), name != "•" else { return nil }
            let id = run.obj("navigationEndpoint")?.obj("browseEndpoint")?.str("browseId").map(entity)
            return SpotifySimpleArtist(id: id, name: name)
        }
    }

    private static func images(_ renderer: JSONObject?) -> [SpotifyImage] {
        (renderer?.obj("thumbnail")?.objects("thumbnails") ?? []).compactMap { item in
            guard let url = item.str("url") else { return nil }
            return SpotifyImage(url: url, height: item.int("height"), width: item.int("width"))
        }
    }

    private static func pageType(_ run: JSONObject?) -> String? {
        guard let browse = run?.obj("navigationEndpoint")?.obj("browseEndpoint") else { return nil }
        return pageTypeFromBrowse(browse)
    }

    private static func pageTypeFromBrowse(_ browse: JSONObject) -> String? {
        browse.obj("browseEndpointContextSupportedConfigs")?.obj("browseEndpointContextMusicConfig")?.str("pageType")
    }

    private static func parseDuration(_ text: String) -> Int? {
        let parts = text.split(separator: ":").map { Int($0) }
        guard parts.count >= 2, parts.count <= 3, !parts.contains(nil) else { return nil }
        return parts.reversed().enumerated().reduce(0) { result, pair in
            result + (pair.element ?? 0) * Int(pow(60, Double(pair.offset)))
        }
    }
}
