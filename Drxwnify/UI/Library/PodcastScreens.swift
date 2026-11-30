import SwiftUI

struct OnlinePodcastScreen: View {
    let podcastId: String
    @EnvironmentObject private var env: AppEnvironment
    @ObservedObject private var store = YtmPodcastStore.shared
    @State private var page: YtmPodcastPage?
    @State private var loading = true
    @State private var error: String?
    @State private var query = ""
    @State private var saving = false

    private var episodes: [SpotifyTrack] {
        guard let page else { return [] }
        let needle = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !needle.isEmpty else { return page.episodes }
        return page.episodes.filter {
            $0.name.lowercased().contains(needle) || $0.artistNames.lowercased().contains(needle)
        }
    }

    var body: some View {
        List {
            if let page {
                Section {
                    VStack(spacing: 12) {
                        ArtworkView(url: page.podcast.thumbnail, size: 200, cornerRadius: 8, placeholderSymbol: "mic.fill")
                        Text(page.podcast.title).font(.title2.weight(.bold)).multilineTextAlignment(.center)
                        if let author = page.podcast.author {
                            Text(author).foregroundColor(.secondary)
                        }
                        Text(page.podcast.episodeCountText ?? LPlural("n_episode", page.episodes.count))
                            .font(.subheadline).foregroundColor(.secondary)
                        VStack(spacing: 10) {
                            Button(action: toggleSaved) {
                                Label(store.isSaved(page.podcast.id) ? L("remove_from_library") : L("add_to_library"),
                                      systemImage: store.isSaved(page.podcast.id) ? "checkmark" : "plus")
                            }
                            .disabled(saving)
                            if let channel = page.podcast.channelId {
                                NavigationLink(destination: SpotifyArtistScreen(artistId: YtmCatalog.entity(channel), name: page.podcast.author ?? "")) {
                                    Label(L("view_channel"), systemImage: "person")
                                }
                            }
                        }
                        .buttonStyle(.bordered)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 8)
                    .listRowBackground(Color.clear)
                }
                Section {
                    ForEach(Array(episodes.enumerated()), id: \.offset) { index, track in
                        SpotifyTrackRow(track: track, context: episodes, index: index, queueTitle: page.podcast.title)
                    }
                }
            } else if loading {
                ProgressView().frame(maxWidth: .infinity).padding(32).listRowBackground(Color.clear)
            }
            if let error {
                VStack(spacing: 12) {
                    Text(error).multilineTextAlignment(.center)
                    Button(L("retry"), action: load)
                }
                .frame(maxWidth: .infinity).padding(24).listRowBackground(Color.clear)
            }
        }
        .themedList()
        .listMiniPlayerSpace()
        .navigationTitle(page?.podcast.title ?? L("filter_podcasts"))
        .navigationBarTitleDisplayMode(.inline)
        .searchable(text: $query, prompt: L("search"))
        .refreshable { await fetch() }
        .task { await fetch() }
    }

    private func load() { Task { await fetch() } }

    private func fetch() async {
        loading = true
        error = nil
        do {
            let value = try await env.spotify.ytmCatalog.podcast(podcastId)
            if YouTubeAuth.isLoggedIn, !YtmPodcastStore.shared.isSaved(value.podcast.id) {
                let remote = (try? await env.spotify.ytmCatalog.savedPodcasts().contains { $0.id == value.podcast.id }) ?? false
                if remote { YtmPodcastStore.shared.setSaved(value.podcast, true) }
            }
            page = value
        } catch {
            self.error = error.localizedDescription
        }
        loading = false
    }

    private func toggleSaved() {
        guard let podcast = page?.podcast else { return }
        let saved = !store.isSaved(podcast.id)
        saving = true
        Task {
            do { try await env.spotify.ytmCatalog.setPodcastSaved(podcast, saved: saved) }
            catch { self.error = error.localizedDescription }
            saving = false
        }
    }
}

struct LibraryPodcastsScreen: View {
    private enum Tab: String, CaseIterable {
        case episodes, channels, downloaded
        var title: String {
            switch self {
            case .episodes: return L("filter_episodes")
            case .channels: return L("filter_channels")
            case .downloaded: return L("filter_downloaded")
            }
        }
    }

    @EnvironmentObject private var env: AppEnvironment
    @EnvironmentObject private var downloads: DownloadManager
    @State private var tab = Tab.episodes
    @State private var shows: [YtmPodcast] = []
    @State private var channels: [SpotifyArtist] = []
    @State private var loading = false
    @State private var error: String?

    private var downloadedEpisodes: [Track] {
        downloads.downloadedTracks().filter { $0.albumId?.contains("MPSP") == true }
    }

    var body: some View {
        Group {
            Picker(L("filter_podcasts"), selection: $tab) {
                ForEach(Tab.allCases, id: \.self) { Text($0.title).tag($0) }
            }
            .pickerStyle(.segmented)
            .listRowBackground(Color.clear)
            switch tab {
            case .episodes:
                playlistRow(L("new_episodes"), id: "RDPN", symbol: "sparkles")
                playlistRow(L("episodes_for_later"), id: "SE", symbol: "bookmark.fill")
                ForEach(shows) { podcast in
                    NavigationLink(destination: OnlinePodcastScreen(podcastId: podcast.id)) {
                        Label {
                            VStack(alignment: .leading) {
                                Text(podcast.title)
                                if let author = podcast.author { Text(author).font(.caption).foregroundColor(.secondary) }
                            }
                        } icon: {
                            ArtworkView(url: podcast.thumbnail, size: 52, cornerRadius: 6, placeholderSymbol: "mic.fill")
                        }
                    }
                }
            case .channels:
                ForEach(channels) { channel in
                    NavigationLink(destination: SpotifyArtistScreen(artistId: channel.id, name: channel.name)) {
                        HStack {
                            ArtworkView(url: channel.images.best(minWidth: 120), size: 52, circle: true, placeholderSymbol: "person.fill")
                            Text(channel.name)
                        }
                    }
                }
                if channels.isEmpty && !loading {
                    Text(L("no_subscribed_channels")).foregroundColor(.secondary)
                }
            case .downloaded:
                let episodes = downloadedEpisodes
                ForEach(Array(episodes.enumerated()), id: \.offset) { index, track in
                    TrackRow(track: track, context: episodes, index: index, queueTitle: L("downloaded_episodes"))
                }
                if episodes.isEmpty {
                    Text(L("no_downloaded_episodes")).foregroundColor(.secondary)
                }
            }
            if loading { ProgressView().frame(maxWidth: .infinity).listRowBackground(Color.clear) }
            if let error { Text(error).foregroundColor(.secondary).listRowBackground(Color.clear) }
        }
        .navigationTitle(L("filter_podcasts"))
        .task { await load() }
    }

    private func playlistRow(_ title: String, id: String, symbol: String) -> some View {
        NavigationLink(destination: SpotifyPlaylistScreen(playlistId: YtmCatalog.entity(id), name: title)) {
            Label(title, systemImage: symbol)
        }
    }

    private func load() async {
        loading = true
        error = nil
        async let showsRequest = env.spotify.ytmCatalog.savedPodcasts()
        async let channelsRequest = env.spotify.ytmCatalog.podcastChannels()
        do { shows = try await showsRequest } catch { self.error = error.localizedDescription }
        channels = (try? await channelsRequest) ?? []
        loading = false
    }
}
