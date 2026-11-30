import Foundation

private func ytRun(_ text: String, pageType: String? = nil, browseId: String? = nil, videoId: String? = nil) -> JSONObject {
    var run: JSONObject = ["text": text]
    var endpoint: JSONObject = [:]
    if let browseId {
        var browse: JSONObject = ["browseId": browseId]
        if let pageType {
            browse["browseEndpointContextSupportedConfigs"] = [
                "browseEndpointContextMusicConfig": ["pageType": pageType],
            ]
        }
        endpoint["browseEndpoint"] = browse
    }
    if let videoId { endpoint["watchEndpoint"] = ["videoId": videoId] }
    if !endpoint.isEmpty { run["navigationEndpoint"] = endpoint }
    return run
}

private func ytItem(title: String, secondary: [JSONObject], browse: JSONObject? = nil, videoId: String? = nil) -> JSONObject {
    var first = ytRun(title, videoId: videoId)
    if let browse { first["navigationEndpoint"] = ["browseEndpoint": browse] }
    var renderer: JSONObject = [
        "flexColumns": [
            ["musicResponsiveListItemFlexColumnRenderer": ["text": ["runs": [first]]]],
            ["musicResponsiveListItemFlexColumnRenderer": ["text": ["runs": secondary]]],
        ],
        "thumbnail": ["musicThumbnailRenderer": ["thumbnail": ["thumbnails": [["url": "https://img.test/cover.jpg", "width": 544, "height": 544]]]]],
    ]
    if let videoId { renderer["playlistItemData"] = ["videoId": videoId] }
    if let browse { renderer["navigationEndpoint"] = ["browseEndpoint": browse] }
    return ["musicResponsiveListItemRenderer": renderer]
}

private func ytBrowse(_ id: String, _ type: String) -> JSONObject {
    [
        "browseId": id,
        "browseEndpointContextSupportedConfigs": [
            "browseEndpointContextMusicConfig": ["pageType": type],
        ],
    ]
}

private func ytSearchRoot(_ items: [JSONObject]) -> JSONObject {
    [
        "contents": [
            "tabbedSearchResultsRenderer": [
                "tabs": [[
                    "tabRenderer": [
                        "content": [
                            "sectionListRenderer": [
                                "contents": [
                                    ["musicShelfRenderer": ["contents": items]],
                                    ["itemSectionRenderer": ["contents": items]],
                                ],
                            ],
                        ],
                    ],
                ]],
            ],
        ],
    ]
}

func testYouTubeCatalog() {
    section("Каталог поиска YouTube Music")

    let song = ytItem(title: "Get Lucky", secondary: [ytRun("Daft Punk", pageType: "MUSIC_PAGE_TYPE_ARTIST", browseId: "UC123"), ytRun("•"), ytRun("6:09")], videoId: "abcdefgh123")
    let album = ytItem(title: "Random Access Memories", secondary: [ytRun("Album"), ytRun("•"), ytRun("Daft Punk", pageType: "MUSIC_PAGE_TYPE_ARTIST", browseId: "UC123"), ytRun("•"), ytRun("2013")], browse: ytBrowse("MPREb_test", "MUSIC_PAGE_TYPE_ALBUM"))
    let artist = ytItem(title: "Daft Punk", secondary: [ytRun("Artist")], browse: ytBrowse("UC123", "MUSIC_PAGE_TYPE_ARTIST"))
    let playlist = ytItem(title: "Discovery", secondary: [ytRun("Playlist"), ytRun("•"), ytRun("Drxwnify", pageType: "MUSIC_PAGE_TYPE_USER_CHANNEL", browseId: "UCowner"), ytRun("•"), ytRun("42 songs")], browse: ytBrowse("VLPL123", "MUSIC_PAGE_TYPE_PLAYLIST"))

    let all = YtmCatalog.parseSearch(ytSearchRoot([song, album, artist, playlist]), filter: nil)
    expect(all.tracks.count == 1 && all.tracks[0].id == "abcdefgh123", "песня сохраняет прямой videoId")
    expect(all.tracks[0].durationMs == 369_000, "длительность песни разбирается")
    expect(all.albums.count == 1 && all.albums[0].releaseDate == "2013", "альбом сохраняет год")
    expect(all.albums[0].artists.first?.id == "ytm_UC123", "альбом сохраняет ссылку на исполнителя")
    expect(all.artists.map { $0.id } == ["ytm_UC123"], "исполнитель получает Android-id")
    expect(all.playlists.count == 1 && all.playlists[0].id == "ytm_PL123", "у плейлиста удаляется префикс VL")
    expect(all.playlists[0].totalTracks == 42 && all.playlists[0].owner?.displayName == "Drxwnify", "плейлист сохраняет автора и число треков")

    let albumsOnly = YtmCatalog.parseSearch(ytSearchRoot([song, album, artist, playlist]), filter: .albums)
    expect(albumsOnly.tracks.isEmpty && albumsOnly.artists.isEmpty && albumsOnly.playlists.isEmpty && albumsOnly.albums.count == 1,
           "фильтр альбомов не смешивает типы результатов")
    let videosOnly = YtmCatalog.parseSearch(ytSearchRoot([song, album]), filter: .videos)
    expect(videosOnly.tracks.count == 1 && videosOnly.albums.isEmpty, "видео используют тот же прямой источник воспроизведения")
    let playlistsOnly = YtmCatalog.parseSearch(ytSearchRoot([song, album, artist, playlist]), filter: .playlists)
    expect(playlistsOnly.playlists.count == 1 && playlistsOnly.tracks.isEmpty, "фильтр плейлистов оставляет только плейлисты")

    expect(YouTubeProvider.directVideoId("ytm_abcdefgh123") == "abcdefgh123" &&
           YouTubeProvider.directVideoId("abcdefgh123") == "abcdefgh123" &&
           YouTubeProvider.directVideoId("spotify:abcdefgh123") == nil,
           "resolver принимает прямой videoId каталога с префиксом и без")

    let podcast = ytItem(title: "Test Show", secondary: [ytRun("Podcast"), ytRun("•"), ytRun("Host")],
                         browse: ytBrowse("MPSPPL123", "MUSIC_PAGE_TYPE_PODCAST_SHOW_DETAIL_PAGE"))
    let podcastsOnly = YtmCatalog.parseSearch(ytSearchRoot([song, podcast]), filter: .podcasts)
    expect(podcastsOnly.podcasts.count == 1 && podcastsOnly.podcasts[0].id == "MPSPPL123" && podcastsOnly.tracks.isEmpty,
           "поиск подкастов сохраняет Android-id и не смешивает типы")

    let podcastHeader: JSONObject = [
        "title": ["runs": [["text": "Test Show"]]],
        "straplineTextOne": ["runs": [["text": "Host", "navigationEndpoint": ["browseEndpoint": ["browseId": "UChost"]]]]],
        "secondSubtitle": ["runs": [["text": "1 episode"]]],
        "thumbnail": ["musicThumbnailRenderer": ["thumbnail": ["thumbnails": [["url": "https://img/show"]]]]],
    ]
    let podcastEpisode: JSONObject = [
        "title": ["runs": [["text": "Episode 1"]]],
        "subtitle": ["runs": [["text": "30 Nov 2026"], ["text": " • "], ["text": "42:15"]]],
        "onTap": ["watchEndpoint": ["videoId": "episode1234"]],
        "thumbnail": ["musicThumbnailRenderer": ["thumbnail": ["thumbnails": [["url": "https://img/episode"]]]]],
    ]
    let podcastRoot: JSONObject = ["contents": ["twoColumnBrowseResultsRenderer": [
        "tabs": [["tabRenderer": ["content": ["sectionListRenderer": ["contents": [
            ["musicResponsiveHeaderRenderer": podcastHeader],
        ]]]]]],
        "secondaryContents": ["sectionListRenderer": ["contents": [
            ["musicShelfRenderer": ["contents": [["musicMultiRowListItemRenderer": podcastEpisode]]]],
        ]]],
    ]]]
    let podcastPage = try! YtmCatalog.parsePodcast(podcastRoot, id: "MPSPPL123")
    expect(podcastPage.podcast.channelId == "UChost" && podcastPage.episodes.count == 1,
           "страница подкаста читает канал и выпуски")
    expect(podcastPage.episodes[0].durationMs == 2_535_000 && podcastPage.episodes[0].album?.id == "MPSPPL123",
           "выпуск сохраняет длительность и подкаст для скачанных")
    expect(YouTubeProvider.prefersProgressiveMP4(mimeType: "video/mp4; codecs=\"avc1.42001E, mp4a.40.2\"", durationMs: 2_486_439),
           "длинный выпуск использует прогрессивный MP4 вместо зависающего DASH")
    expect(!YouTubeProvider.prefersProgressiveMP4(mimeType: "video/mp4; codecs=\"avc1.42001E, mp4a.40.2\"", durationMs: 369_000) &&
           !YouTubeProvider.prefersProgressiveMP4(mimeType: "audio/mp4; codecs=\"mp4a.40.2\"", durationMs: 2_486_439) &&
           !YouTubeProvider.prefersProgressiveMP4(mimeType: "video/webm; codecs=\"vp9, opus\"", durationMs: 2_486_439),
           "прогрессивный MP4 не меняет обычную музыку и несовместимые форматы")

    let libraryRoot: JSONObject = ["contents": ["singleColumnBrowseResultsRenderer": ["tabs": [[
        "tabRenderer": ["content": ["sectionListRenderer": ["contents": [
            ["musicShelfRenderer": ["contents": [album, artist]]],
            ["gridRenderer": ["items": [playlist]]],
        ]]]],
    ]]]]]
    let libraryItems = YtmCatalog.libraryItems(libraryRoot)
    expect(libraryItems.count == 3, "медиатека читает shelf и grid без потери сущностей")

    let browseRoot: JSONObject = ["contents": ["singleColumnBrowseResultsRenderer": ["tabs": [[
        "tabRenderer": ["content": ["sectionListRenderer": ["contents": [
            ["musicShelfRenderer": [
                "title": ["runs": [["text": "Trending"]]],
                "contents": [song, song],
                "bottomEndpoint": ["browseEndpoint": ["browseId": "FEmusic_charts", "params": "charts-params"]],
            ]],
            ["gridRenderer": ["items": [album, artist, playlist]]],
        ]]]],
    ]]]]]
    let browse = YtmCatalog.parseBrowseSections(browseRoot)
    expect(browse.count == 2 && browse[0].items.count == 1, "browse объединяет повторные треки и не теряет grid")
    expect(browse[0].title == "Trending" && browse[0].browseId == "FEmusic_charts" && browse[0].params == "charts-params",
           "browse сохраняет заголовок и переход к полному разделу")
    expect(browse[1].items.count == 3, "browse сохраняет альбомы, исполнителей и плейлисты")
}
