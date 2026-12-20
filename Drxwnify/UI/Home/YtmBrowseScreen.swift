import SwiftUI

struct YtmBrowseScreen: View {
    let browseId: String
    var params: String?
    var title: String = "YouTube Music"

    @StateObject private var loader = Loader<[YtmCatalog.BrowseSection]>()

    var body: some View {
        List {
            if let sections = loader.value {
                ForEach(sections) { section in
                    Section {
                        let context = sectionTrackContext(section.items)
                        ForEach(section.items) { item in
                            row(item, tracks: context.tracks, firstIndexById: context.firstIndexById, section: section)
                        }
                    } header: {
                        if let browseId = section.browseId {
                            NavigationLink(destination: YtmBrowseScreen(browseId: browseId, params: section.params, title: section.title)) {
                                HStack {
                                    Text(section.title)
                                    Image(systemName: "chevron.right")
                                }
                            }
                        } else if !section.title.isEmpty {
                            Text(section.title)
                        }
                    }
                }
            } else if case .failed = loader.state {
                LoadStatusRow(isLoading: false, error: L("ios_newreleases_error"), retry: { load(force: true) })
            } else {
                LoadStatusRow(isLoading: true, error: nil, retry: {})
            }
            Color.clear.frame(height: 1).listRowBackground(Color.clear).miniPlayerInset()
        }
        .listStyle(PlainListStyle())
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.inline)
        .refreshable { load(force: true) }
        .onAppear { load(force: false) }
    }

    private func sectionTrackContext(_ items: [YtmCatalog.BrowseItem]) -> (tracks: [SpotifyTrack], firstIndexById: [String: Int]) {
        var tracks: [SpotifyTrack] = []
        var firstIndexById: [String: Int] = [:]
        for item in items {
            if case .track(let track) = item.kind {
                if firstIndexById[track.id] == nil { firstIndexById[track.id] = tracks.count }
                tracks.append(track)
            }
        }
        return (tracks, firstIndexById)
    }

    @ViewBuilder private func row(_ item: YtmCatalog.BrowseItem, tracks: [SpotifyTrack], firstIndexById: [String: Int], section: YtmCatalog.BrowseSection) -> some View {
        switch item.kind {
        case .track(let track):
            SpotifyTrackRow(track: track, context: tracks, index: firstIndexById[track.id] ?? 0,
                            queueTitle: section.title.isEmpty ? title : section.title, origin: .list)
        case .album(let album):
            NavigationLink(destination: SpotifyAlbumScreen(albumId: album.id, name: album.name)) {
                entityRow(title: album.name, subtitle: album.artistNames, image: album.images.best(minWidth: 120), symbol: "opticaldisc")
            }
        case .artist(let artist):
            NavigationLink(destination: SpotifyArtistScreen(artistId: artist.id, name: artist.name)) {
                entityRow(title: artist.name, subtitle: nil, image: artist.images.best(minWidth: 120), symbol: "person.fill")
            }
        case .playlist(let playlist):
            NavigationLink(destination: SpotifyPlaylistScreen(playlistId: playlist.id, name: playlist.name, imageUrl: playlist.images.first?.url)) {
                entityRow(title: playlist.name, subtitle: playlist.owner?.displayName, image: playlist.images.best(minWidth: 120), symbol: "music.note.list")
            }
        case .podcast(let podcast):
            NavigationLink(destination: OnlinePodcastScreen(podcastId: podcast.id)) {
                entityRow(title: podcast.title, subtitle: podcast.author, image: podcast.thumbnail, symbol: "mic.fill")
            }
        }
    }

    private func entityRow(title: String, subtitle: String?, image: String?, symbol: String) -> some View {
        HStack(spacing: 12) {
            ArtworkView(url: image, size: 52, circle: symbol == "person.fill", placeholderSymbol: symbol)
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(.body).lineLimit(2)
                if let subtitle, !subtitle.isEmpty {
                    Text(subtitle).font(.caption).foregroundColor(.secondary).lineLimit(1)
                }
            }
        }
    }

    private func load(force: Bool) {
        let id = browseId
        let params = self.params
        loader.load(force: force) {
            try await YtmCatalog().browsePage(id, params: params)
        }
    }
}
