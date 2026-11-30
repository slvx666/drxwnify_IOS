import Foundation
import Combine

struct YtmPodcast: Codable, Hashable, Identifiable {
    var id: String
    var title: String
    var author: String?
    var channelId: String?
    var thumbnail: String?
    var episodeCountText: String?

    init(id: String, title: String, author: String? = nil, channelId: String? = nil,
         thumbnail: String? = nil, episodeCountText: String? = nil) {
        self.id = id
        self.title = title
        self.author = author
        self.channelId = channelId
        self.thumbnail = thumbnail
        self.episodeCountText = episodeCountText
    }
}

struct YtmPodcastPage {
    var podcast: YtmPodcast
    var episodes: [SpotifyTrack]
}

@MainActor
final class YtmPodcastStore: ObservableObject {
    static let shared = YtmPodcastStore()
    @Published private(set) var localShows: [YtmPodcast]

    private init() {
        let data = UserDefaults.standard.data(forKey: "ytm_saved_podcasts")
        localShows = data.flatMap { try? JSONDecoder().decode([YtmPodcast].self, from: $0) } ?? []
    }

    func isSaved(_ id: String) -> Bool { localShows.contains { $0.id == id } }

    func setSaved(_ podcast: YtmPodcast, _ saved: Bool) {
        localShows.removeAll { $0.id == podcast.id }
        if saved { localShows.insert(podcast, at: 0) }
        UserDefaults.standard.set(try? JSONEncoder().encode(localShows), forKey: "ytm_saved_podcasts")
    }
}

extension YtmCatalog {
    func podcast(_ id: String) async throws -> YtmPodcastPage {
        let root = try await post("browse", body: [
            "context": ["client": ["clientName": "WEB_REMIX", "clientVersion": "1.20260213.01.00", "hl": "en", "gl": "US"]],
            "browseId": id,
        ])
        return try Self.parsePodcast(root, id: id)
    }

    func setPodcastSaved(_ podcast: YtmPodcast, saved: Bool) async throws {
        if YouTubeAuth.isLoggedIn {
            let playlistId = podcast.id.hasPrefix("MPSP") ? String(podcast.id.dropFirst(4)) : podcast.id
            try await setPlaylistSavedRaw(playlistId, saved: saved)
        }
        await MainActor.run { YtmPodcastStore.shared.setSaved(podcast, saved) }
    }

    func savedPodcasts() async throws -> [YtmPodcast] {
        let local = await MainActor.run { YtmPodcastStore.shared.localShows }
        guard YouTubeAuth.isLoggedIn else { return local }
        let root = try await browse("FEmusic_liked_playlists")
        var result = local
        var ids = Set(result.map(\.id))
        for item in Self.libraryItems(root) {
            guard case .podcast(let podcast)? = Self.parseResponsive(item) ?? Self.parseTwoRow(item),
                  ids.insert(podcast.id).inserted else { continue }
            result.append(podcast)
        }
        return result
    }

    func podcastChannels() async throws -> [SpotifyArtist] {
        let root = try await browse("FEmusic_library_non_music_audio_channels_list")
        return Self.libraryItems(root).compactMap(Self.parsePodcastChannel)
    }

    static func parsePodcast(_ root: JSONObject, id: String) throws -> YtmPodcastPage {
        let two = root.obj("contents")?.obj("twoColumnBrowseResultsRenderer")
        let primary = two?.objects("tabs").first?.obj("tabRenderer")?.obj("content")?.obj("sectionListRenderer")?.objects("contents")
            ?? singleColumnSections(root)
        guard let header = primary.first?.obj("musicResponsiveHeaderRenderer"),
              let title = podcastText(header.obj("title")) else {
            throw SpotifyError(statusCode: 500, message: "Invalid YouTube podcast response")
        }
        let authorRuns = header.obj("straplineTextOne")?.objects("runs") ?? []
        let channelId = authorRuns.first?.obj("navigationEndpoint")?.obj("browseEndpoint")?.str("browseId")
        let podcast = YtmPodcast(id: id, title: title,
                                 author: authorRuns.first?.str("text"), channelId: channelId,
                                 thumbnail: podcastImages(header.obj("thumbnail")?.obj("musicThumbnailRenderer")).last?.url,
                                 episodeCountText: podcastText(header.obj("secondSubtitle")))
        let secondary = two?.obj("secondaryContents")?.obj("sectionListRenderer")?.objects("contents") ?? primary
        let items = secondary.flatMap { section -> [JSONObject] in
            (section.obj("musicShelfRenderer") ?? section.obj("musicPlaylistShelfRenderer"))?.objects("contents") ?? []
        }
        let simpleAlbum = SpotifySimpleAlbum(id: id, name: title,
                                             images: podcastImages(header.obj("thumbnail")?.obj("musicThumbnailRenderer")))
        let episodes = items.compactMap { item -> SpotifyTrack? in
            if let renderer = item.obj("musicMultiRowListItemRenderer") {
                guard let videoId = renderer.obj("onTap")?.obj("watchEndpoint")?.str("videoId"),
                      let episodeTitle = podcastText(renderer.obj("title")) else { return nil }
                let metadata = renderer.obj("subtitle")?.objects("runs").compactMap { $0.str("text") } ?? []
                let duration = metadata.compactMap(podcastDuration).first
                let artwork = podcastImages(renderer.obj("thumbnail")?.obj("musicThumbnailRenderer")).last?.url
                return SpotifyTrack(id: videoId, name: episodeTitle,
                                    artists: podcast.author.map { [SpotifySimpleArtist(id: podcast.channelId, name: $0)] } ?? [],
                                    album: SpotifySimpleAlbum(id: id, name: title,
                                                              images: artwork.map { [SpotifyImage(url: $0)] } ?? simpleAlbum.images,
                                                              releaseDate: metadata.first),
                                    durationMs: (duration ?? 0) * 1000, uri: "ytm:track:\(videoId)")
            }
            guard let song = YouTubeProvider.parseSong(item) else { return nil }
            var track = self.track(song)
            track.album = simpleAlbum
            if track.artists.isEmpty, let author = podcast.author {
                track.artists = [SpotifySimpleArtist(id: channelId, name: author)]
            }
            return track
        }
        return YtmPodcastPage(podcast: podcast, episodes: episodes)
    }

    private static func parsePodcastChannel(_ item: JSONObject) -> SpotifyArtist? {
        if let renderer = item.obj("musicResponsiveListItemRenderer") {
            let columns = renderer.objects("flexColumns").map {
                $0.obj("musicResponsiveListItemFlexColumnRenderer")?.obj("text")?.objects("runs") ?? []
            }
            guard let run = columns.first?.first, let title = run.str("text"),
                  let id = run.obj("navigationEndpoint")?.obj("browseEndpoint")?.str("browseId")
                    ?? renderer.obj("navigationEndpoint")?.obj("browseEndpoint")?.str("browseId") else { return nil }
            return SpotifyArtist(id: entity(id), name: title,
                                 images: podcastImages(renderer.obj("thumbnail")?.obj("musicThumbnailRenderer")),
                                 uri: "ytm:artist:\(id)")
        }
        guard let renderer = item.obj("musicTwoRowItemRenderer"), let title = podcastText(renderer.obj("title")),
              let id = renderer.obj("navigationEndpoint")?.obj("browseEndpoint")?.str("browseId") else { return nil }
        return SpotifyArtist(id: entity(id), name: title,
                             images: podcastImages(renderer.obj("thumbnailRenderer")?.obj("musicThumbnailRenderer")),
                             uri: "ytm:artist:\(id)")
    }

    private static func podcastText(_ object: JSONObject?) -> String? {
        let value = object?.objects("runs").compactMap { $0.str("text") }.joined() ?? ""
        return value.isEmpty ? nil : value
    }

    private static func podcastImages(_ renderer: JSONObject?) -> [SpotifyImage] {
        (renderer?.obj("thumbnail")?.objects("thumbnails") ?? []).compactMap {
            guard let url = $0.str("url") else { return nil }
            return SpotifyImage(url: url, height: $0.int("height"), width: $0.int("width"))
        }
    }

    private static func podcastDuration(_ text: String) -> Int? {
        let parts = text.split(separator: ":").map { Int($0) }
        guard (2...3).contains(parts.count), !parts.contains(nil) else { return nil }
        return parts.reversed().enumerated().reduce(0) { $0 + ($1.element ?? 0) * Int(pow(60, Double($1.offset))) }
    }
}
