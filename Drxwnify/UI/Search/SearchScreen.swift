import SwiftUI
import GRDB

/// Поиск по каталогу Spotify (UI этапа 5): строка поиска, история, фильтры-чипы, результаты по разделам.
struct SearchScreen: View {
    enum Filter: String, CaseIterable {
        case all, songs, videos, artists, albums, playlists, podcasts

        var title: String {
            switch self {
            case .all: return L("filter_all")
            case .songs: return L("songs")
            case .videos: return L("filter_videos")
            case .artists: return L("artists")
            case .albums: return L("albums")
            case .playlists: return L("playlists")
            case .podcasts: return L("filter_podcasts")
            }
        }
    }

    @EnvironmentObject private var env: AppEnvironment
    @StateObject private var model = SearchModel()
    @State private var filter = Filter.all
    @State private var confirmClear = false
    /// Жанр, открытый с плитки. Один скрытый переход на весь список: `NavigationLink` в каждой плитке
    /// на iOS 26 рисует шеврон «›» справа от каждой плитки.
    @State private var openGenre: String?
    @State private var openBrowse: (id: String, title: String)?

    var body: some View {
        VStack(spacing: 0) {
            if model.query.trimmingCharacters(in: .whitespaces).isEmpty {
                history
            } else {
                if model.source == .sources, let artist = model.selectedArtist {
                    Button(action: { model.closeArtist() }) {
                        HStack {
                            Image(systemName: "chevron.left")
                            Text(artist).font(.headline).lineLimit(1)
                            Spacer()
                        }
                        .padding(.horizontal, 16).padding(.vertical, 8)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(PlainButtonStyle())
                } else {
                    chips
                }
                results
            }
        }
        .rootTitle(L("search")) {
            HStack(spacing: 0) {
                sourceMenu
                if env.prefs.settings.get(PK.showRecognizeButton) ?? true {
                    NavigationLink(destination: RecognitionScreen()) {
                        Image(systemName: "mic.fill")
                            .font(.system(size: 16, weight: .semibold))
                            .foregroundColor(.accentColor)
                            .frame(width: 36, height: 36)
                    }
                }
                TopBarIcons()
            }
        }
        .searchable(text: $model.query, placement: .navigationBarDrawer(displayMode: .always),
                    prompt: model.source == .sources ? L("search_sources_hint") : L("ios_search_hint"))
        .autocapitalization(.none)
        .disableAutocorrection(true)
        .onSubmit(of: .search) { model.submit() }
        .modifier(SearchHistorySuggestions(history: model.history))
        .onAppear {
            model.attach(env)
            if !visibleFilters.contains(filter) { filter = model.source == .sources ? .songs : .all }
            model.youtubeFilter = filter
        }
        .onChange(of: model.source) { source in
            if !visibleFilters.contains(filter) { filter = source == .sources ? .songs : .all }
            model.youtubeFilter = filter
        }
        .onChange(of: model.onlySource) { _ in
            if model.source == .sources && !visibleFilters.contains(filter) { filter = .songs }
        }
        .onReceive(env.$debugSearch.compactMap { $0 }) { q in
            model.attach(env)
            model.query = q
            model.submit()
            env.debugSearch = nil
        }
    }

    /// «Где искать» (Android `SearchSourceButton`): библиотека, каталоги и прямой поиск по источникам.
    private var sourceMenu: some View {
        Menu {
            Picker(L("search_source_picker"), selection: $model.source) {
                ForEach(model.available(env).filter { $0 != .sources }, id: \.self) { s in
                    Label(s.title, systemImage: s.symbol).tag(s)
                }
            }
            if model.available(env).contains(.sources) {
                Menu {
                    Button(action: { selectSources(nil) }) {
                        sourceSelectionLabel(L("search_all_sources"), selected: model.source == .sources && model.onlySource == nil)
                    }
                    ForEach(SourceSearch.providers, id: \.self) { provider in
                        Button(action: { selectSources(provider) }) {
                            sourceSelectionLabel(provider.displayName, selected: model.source == .sources && model.onlySource == provider)
                        }
                    }
                } label: {
                    Label(L("search_sources_title"), systemImage: "antenna.radiowaves.left.and.right")
                }
            }
        } label: {
            Image(systemName: model.source.symbol)
                .font(.system(size: 17, weight: .semibold))
                .foregroundColor(model.source.tint)
                .frame(width: 36, height: 36)
                .contentShape(Rectangle())
        }
        .accessibilityLabel(L("search_source_picker"))
    }

    private func sourceSelectionLabel(_ title: String, selected: Bool) -> some View {
        HStack {
            Text(title)
            if selected { Image(systemName: "checkmark") }
        }
    }

    private func selectSources(_ provider: AudioProviderId?) {
        env.prefs.settings.set(PK.experimentalSearchAcknowledged, true)
        model.source = .sources
        model.onlySource = provider
    }

    private var visibleFilters: [Filter] {
        guard model.source == .sources else {
            return Filter.allCases.filter { ($0 != .videos && $0 != .podcasts) || model.source == .youtube }
        }
        var filters: [Filter] = [.songs, .artists]
        if model.onlySource == .VK || (model.onlySource == nil && env.audio.provider(.VK)?.isReady() == true) { filters.append(.albums) }
        return filters
    }

    private var chips: some View {
        // UIKit-кнопки: SwiftUI-кнопки в горизонтальной прокрутке на iOS 16 срабатывали через раз (журнал 0.12.8).
        ChipBar(items: visibleFilters.map { ChipBar.Item(id: $0.rawValue, title: $0.title) }, selected: filter.rawValue) { id in
            guard let f = Filter(rawValue: id) else { return }
            // Клавиатура закрывает результаты — убрать её, раз человек выбирает раздел.
            UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
            if f != filter {
                filter = f
                model.youtubeFilter = f
                if model.source == .youtube { model.search(force: true) }
            }
        }
        .frame(height: 34)
        .padding(.bottom, 6)
    }

    /// Без запроса — как на Android: история (⏱ запрос ✕ ↖), под ней жанры плитками.
    private var history: some View {
        List {
            if !model.history.isEmpty {
                HStack {
                    Text(L("search_history")).font(AppTheme.current.heading(L("search_history"), size: 20, relativeTo: .headline))
                    Spacer()
                    Button(action: { confirmClear = true }) { Image(systemName: "trash").foregroundColor(.secondary) }
                        .buttonStyle(BorderlessButtonStyle())
                }
                .listRowBackground(Color.clear)
                ForEach(model.history.prefix(12), id: \.self) { q in
                    HStack(spacing: 14) {
                        Image(systemName: "clock.arrow.circlepath").foregroundColor(.secondary)
                        Text(q).foregroundColor(.primary).lineLimit(1)
                        Spacer()
                        Button(action: { model.removeHistory(q) }) {
                            Image(systemName: "xmark").font(.system(size: 14, weight: .semibold)).foregroundColor(.secondary).frame(width: 30, height: 30)
                        }
                        .buttonStyle(BorderlessButtonStyle())
                        Button(action: { model.query = q }) {
                            Image(systemName: "arrow.up.left").font(.system(size: 14, weight: .semibold)).foregroundColor(.secondary).frame(width: 30, height: 30)
                        }
                        .buttonStyle(BorderlessButtonStyle())
                    }
                    .contentShape(Rectangle())
                    .onTapGesture { model.query = q; model.submit() }
                    .themedRow()
                }
            }
            HStack(spacing: 10) {
                Button(action: { openBrowse = ("FEmusic_explore", L("ios_explore")) }) {
                    Label(L("ios_explore"), systemImage: "safari")
                        .font(.subheadline.weight(.semibold))
                        .foregroundColor(.primary)
                        .lineLimit(2)
                        .multilineTextAlignment(.center)
                        .frame(maxWidth: .infinity, minHeight: 50, maxHeight: 50)
                        .padding(.horizontal, 8)
                        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Color.secondary.opacity(0.14)))
                }
                .buttonStyle(PlainButtonStyle())
                Button(action: { openBrowse = ("FEmusic_moods_and_genres", L("mood_and_genres")) }) {
                    Label(L("mood_and_genres"), systemImage: "sparkles")
                        .font(.subheadline.weight(.semibold))
                        .foregroundColor(.primary)
                        .lineLimit(2)
                        .multilineTextAlignment(.center)
                        .frame(maxWidth: .infinity, minHeight: 50, maxHeight: 50)
                        .padding(.horizontal, 8)
                        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Color.secondary.opacity(0.14)))
                }
                .buttonStyle(PlainButtonStyle())
            }
            .listRowBackground(Color.clear)
            .listRowSeparatorHiddenCompat()
            Text(L("ios_search_genres")).font(AppTheme.current.heading(L("ios_search_genres"), size: 20, relativeTo: .headline)).padding(.top, 10).listRowBackground(Color.clear)
            LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)], spacing: 10) {
                ForEach(Self.genres, id: \.0) { g, color in
                    Button(action: { openGenre = g }) {
                        Text(g).font(.headline).foregroundColor(.white)
                            .frame(maxWidth: .infinity, minHeight: 64, alignment: .bottomLeading)
                            .padding(12)
                            .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(color))
                    }
                    .buttonStyle(BorderlessButtonStyle())
                }
            }
            .listRowBackground(Color.clear)
            Color.clear.frame(height: 1).listRowBackground(Color.clear).miniPlayerInset()
        }
        .listStyle(PlainListStyle())
        .transparentThemeList()
        .background(NavigationLink(destination: GenreScreen(genre: openGenre ?? ""),
                                   isActive: Binding(get: { openGenre != nil }, set: { if !$0 { openGenre = nil } })) { EmptyView() }
                        .opacity(0))
        .background(NavigationLink(destination: YtmBrowseScreen(browseId: openBrowse?.id ?? "FEmusic_explore", title: openBrowse?.title ?? L("ios_explore")),
                                   isActive: Binding(get: { openBrowse != nil }, set: { if !$0 { openBrowse = nil } })) { EmptyView() }
                        .opacity(0))
        .confirmationDialog(L("clear_search_history"), isPresented: $confirmClear, titleVisibility: .visible) {
            Button(L("clear_search_history"), role: .destructive) { model.clearHistory() }
            Button(L("cancel"), role: .cancel) {}
        } message: {
            Text(L("clear_search_history_confirm"))
        }
    }

    private static let genres: [(String, Color)] = [
        ("Rock", Color(red: 0.75, green: 0.22, blue: 0.2)), ("Metal", Color(red: 0.3, green: 0.3, blue: 0.34)),
        ("Hip-Hop", Color(red: 0.85, green: 0.5, blue: 0.1)), ("Electronic", Color(red: 0.2, green: 0.45, blue: 0.85)),
        ("Post-Punk", Color(red: 0.45, green: 0.25, blue: 0.6)), ("Indie", Color(red: 0.15, green: 0.6, blue: 0.45)),
        ("Shoegaze", Color(red: 0.8, green: 0.4, blue: 0.55)), ("Metalcore", Color(red: 0.55, green: 0.15, blue: 0.15)),
        ("Pop", Color(red: 0.9, green: 0.35, blue: 0.6)), ("Ambient", Color(red: 0.25, green: 0.55, blue: 0.65)),
        ("Jazz", Color(red: 0.6, green: 0.45, blue: 0.2)), ("Breakcore", Color(red: 0.5, green: 0.2, blue: 0.75)),
    ]

    private func sectionTitle(_ text: String) -> some View {
        Text(text).font(.title3.weight(.bold)).foregroundColor(.accentColor).padding(.top, 10)
            .listRowBackground(Color.clear)
            .listRowSeparatorHiddenCompat()
    }

    private var results: some View {
        List {
            if model.source == .sources {
                sourceResults
            } else if model.source == .library, let l = model.local {
                if l.isEmpty {
                    Text(L("no_results_found")).foregroundColor(.secondary).listRowBackground(Color.clear)
                }
                if (filter == .all || filter == .songs) && !l.tracks.isEmpty {
                    sectionTitle(L("songs"))
                    let list = filter == .all ? Array(l.tracks.prefix(8)) : l.tracks
                    ForEach(Array(list.enumerated()), id: \.offset) { i, t in
                        TrackRow(track: t, context: list, index: i, queueTitle: model.submitted)
                    }
                }
                if (filter == .all || filter == .artists) && !l.artists.isEmpty {
                    sectionTitle(L("artists"))
                    ForEach(l.artists) { a in
                        NavigationLink(destination: LocalArtistScreen(artist: a)) {
                            entry(a.thumbnailUrl, a.name, LPlural("n_song", a.songCount), circle: true)
                        }
                        .themedRow()
                    }
                }
                if (filter == .all || filter == .playlists) && !l.playlists.isEmpty {
                    sectionTitle(L("playlists"))
                    ForEach(l.playlists) { p in
                        NavigationLink(destination: LocalPlaylistScreen(playlist: p)) {
                            entry(p.thumbnailUrl ?? p.thumbnails.first, p.name, LPlural("n_song", p.songCount))
                        }
                        .themedRow()
                    }
                }
            } else if let r = model.result {
                if r.isEmpty {
                    Text(L("no_results_found")).foregroundColor(.secondary).listRowBackground(Color.clear)
                }
                let short = filter == .all
                // «Лучший результат» — первый исполнитель, если его имя совпадает с запросом, иначе первый трек.
                if short, let top = topArtist(r) {
                    sectionTitle(L("ios_top_result"))
                    NavigationLink(destination: SpotifyArtistScreen(artistId: top.id, name: top.name)) {
                        HStack(spacing: 14) {
                            ArtworkView(url: top.images.best(minWidth: 300), size: 72, circle: true, placeholderSymbol: "person.fill")
                            VStack(alignment: .leading, spacing: 3) {
                                Text(top.name).font(.title3.weight(.bold)).lineLimit(1)
                                Text(L("ios_artist")).font(.subheadline).foregroundColor(.secondary)
                            }
                        }
                        .padding(.vertical, 4)
                    }
                    .themedRow()
                }
                if (filter == .all || filter == .songs || filter == .videos) && !r.tracks.isEmpty {
                    sectionTitle(filter == .videos ? L("filter_videos") : L("songs"))
                    let list = short ? Array(r.tracks.prefix(5)) : r.tracks
                    ForEach(Array(list.enumerated()), id: \.offset) { i, t in
                        SpotifyTrackRow(track: t, context: list, index: i, queueTitle: model.submitted)
                    }
                }
                if (filter == .all || filter == .artists) && !r.artists.isEmpty {
                    sectionTitle(L("artists"))
                    if short {
                        SpotifyShelf(items: Array(r.artists.prefix(12)), imageUrl: { $0.images.best(minWidth: 250) },
                                     title: { $0.name }, subtitle: { _ in nil }, circle: true) { SpotifyArtistScreen(artistId: $0.id, name: $0.name) }
                    } else {
                        ForEach(r.artists) { a in
                            NavigationLink(destination: SpotifyArtistScreen(artistId: a.id, name: a.name)) {
                                entry(a.images.best(minWidth: 150), a.name, L("ios_artist"), circle: true)
                            }
                            .themedRow()
                        }
                    }
                }
                if (filter == .all || filter == .albums) && !r.albums.isEmpty {
                    sectionTitle(L("albums"))
                    if short {
                        SpotifyShelf(items: Array(r.albums.prefix(12)), imageUrl: { $0.images.best(minWidth: 250) },
                                     title: { $0.name }, subtitle: { $0.artistNames }) { SpotifyAlbumScreen(albumId: $0.id, name: $0.name) }
                    } else {
                        ForEach(r.albums) { a in
                            NavigationLink(destination: SpotifyAlbumScreen(albumId: a.id, name: a.name)) {
                                entry(a.images.best(minWidth: 150), a.name,
                                      [a.artistNames, a.year].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · "))
                            }
                            .themedRow()
                        }
                    }
                }
                if (filter == .all || filter == .playlists) && !r.playlists.isEmpty {
                    sectionTitle(L("playlists"))
                    ForEach(short ? Array(r.playlists.prefix(4)) : r.playlists) { p in
                        NavigationLink(destination: SpotifyPlaylistScreen(playlistId: p.id, name: p.name,
                                                                          imageUrl: p.images.best(minWidth: 300))) {
                            entry(p.images.best(minWidth: 150), p.name, p.owner?.displayName ?? L("ios_playlist"))
                        }
                        .themedRow()
                    }
                }
                if (filter == .all || filter == .podcasts) && !r.podcasts.isEmpty {
                    sectionTitle(L("filter_podcasts"))
                    ForEach(short ? Array(r.podcasts.prefix(4)) : r.podcasts) { podcast in
                        NavigationLink(destination: OnlinePodcastScreen(podcastId: podcast.id)) {
                            entry(podcast.thumbnail, podcast.title, podcast.author ?? L("filter_podcasts"))
                        }
                        .themedRow()
                    }
                }
            }
            LoadStatusRow(isLoading: model.isLoading || model.artistLoading || (model.source == .sources && filter == .albums && model.vkPlaylistsLoading),
                          error: model.error, retry: { model.search(force: true) })
            Color.clear.frame(height: 1).listRowBackground(Color.clear).miniPlayerInset()
        }
        .listStyle(PlainListStyle())
        .transparentThemeList()
    }

    @ViewBuilder private var sourceResults: some View {
        Text(model.onlySource.map { L("search_in_source", $0.displayName) } ?? L("search_in_sources_line"))
            .font(.caption).foregroundColor(.secondary)
            .frame(maxWidth: .infinity, alignment: .center)
            .listRowBackground(Color.clear)
        if model.selectedArtist != nil {
            sourceTrackRows(model.artistTracks)
        } else if filter == .artists {
            ForEach(model.sourceArtists) { artist in
                Button(action: { model.openArtist(artist.name) }) {
                    entry(artist.thumbnailUrl, artist.name, LPlural("n_song", artist.trackCount), circle: true)
                        .contentShape(Rectangle())
                }
                .buttonStyle(PlainButtonStyle())
                .themedRow()
            }
            if model.sourceArtists.isEmpty && !model.isLoading {
                Text(L("search_sources_empty")).foregroundColor(.secondary).listRowBackground(Color.clear)
            }
        } else if filter == .albums {
            if let vk = env.audio.provider(.VK) as? VkProvider {
                ForEach(model.vkPlaylists) { playlist in
                    NavigationLink(destination: VkPlaylistScreen(vk: vk, playlist: playlist)) {
                        entry(playlist.thumb, playlist.title, LPlural("n_song", playlist.count))
                    }
                    .themedRow()
                }
            }
            if model.vkPlaylists.isEmpty && !model.vkPlaylistsLoading && !model.isLoading {
                Text(model.vkPlaylists.isEmpty && model.onlySource != nil ? sourceEmptyMessage : L("vk_albums_empty"))
                    .foregroundColor(.secondary).listRowBackground(Color.clear)
            }
        } else {
            sourceTrackRows(model.sourceMatches)
        }
    }

    @ViewBuilder private func sourceTrackRows(_ matches: [ProviderMatch]) -> some View {
        let loading = model.selectedArtist != nil ? model.artistLoading : model.isLoading
        ForEach(Array(matches.enumerated()), id: \.offset) { index, match in
            SourceTrackRow(matches: matches, index: index, queueTitle: model.selectedArtist ?? model.submitted)
        }
        if matches.isEmpty && !loading {
            Text(sourceEmptyMessage).foregroundColor(.secondary).listRowBackground(Color.clear)
        }
    }

    private var sourceEmptyMessage: String {
        guard let provider = model.onlySource else { return L("search_sources_empty") }
        switch SourceSearch.status(of: provider, engine: env.audio) {
        case .ready:
            return L("search_sources_empty")
        case .disabled:
            return L("search_source_disabled", provider.displayName)
        case .needsAccount:
            return L("search_source_needs_account", provider.displayName)
        case .needsSetup:
            return L("search_source_needs_setup", provider.displayName)
        }
    }

    private func topArtist(_ r: SpotifySearchResult) -> SpotifyArtist? {
        guard let a = r.artists.first else { return nil }
        let q = model.submitted.lowercased().trimmingCharacters(in: .whitespaces)
        let n = a.name.lowercased()
        return (n == q || q.hasPrefix(n) || n.hasPrefix(q)) ? a : nil
    }

    private func entry(_ image: String?, _ title: String, _ subtitle: String, circle: Bool = false) -> some View {
        HStack(spacing: 12) {
            ArtworkView(url: image, size: 50, cornerRadius: 6, circle: circle, placeholderSymbol: circle ? "person.fill" : "music.note.list")
            VStack(alignment: .leading, spacing: 2) {
                Text(title).lineLimit(1)
                Text(subtitle).font(.caption).foregroundColor(.secondary).lineLimit(1)
            }
        }
    }
}

private struct SourceTrackRow: View {
    let matches: [ProviderMatch]
    let index: Int
    let queueTitle: String
    @EnvironmentObject private var player: PlayerController

    private var match: ProviderMatch { matches[index] }
    private var track: Track { SourceSearch.track(of: match) }
    private var subtitle: String {
        var parts = [match.artist]
        if let duration = match.durationMs, duration > 0 { parts.append(formatDuration(ms: duration)) }
        parts.append(match.provider.displayName)
        return parts.filter { !$0.isEmpty }.joined(separator: " • ")
    }

    var body: some View {
        Button(action: {
            player.play(matches.map { SourceSearch.track(of: $0) }, startIndex: index, title: queueTitle, origin: .list)
        }) {
            HStack(spacing: 12) {
                ArtworkView(url: match.thumbnailUrl, size: 46)
                VStack(alignment: .leading, spacing: 2) {
                    Text(match.title).font(.body).lineLimit(1)
                    HStack(spacing: 4) {
                        DownloadBadge(trackId: track.id)
                        Text(subtitle)
                            .font(.caption).foregroundColor(.secondary).lineLimit(1)
                    }
                }
                Spacer(minLength: 4)
                TrackMoreButton(track: track)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(PlainButtonStyle())
        .modifier(TrackSwipeActions(track: track))
        .trackContextMenu(track)
        .tag(track.id)
        .themedRow()
    }
}

private struct SearchHistorySuggestions: ViewModifier {
    let history: [String]

    @ViewBuilder func body(content: Content) -> some View {
        if #available(iOS 16.0, *) {
            content.searchSuggestions {
                ForEach(history.prefix(8), id: \.self) { query in
                    Label(query, systemImage: "clock.arrow.circlepath").searchCompletion(query)
                }
            }
        } else {
            content
        }
    }
}

final class SearchModel: ObservableObject {
    /// Где искать (Android `SearchSource`), включая эксперимент по источникам.
    enum Source: String, CaseIterable {
        case library, spotify, yandex, vk, youtube, sources

        var title: String {
            switch self {
            case .library: return L("search_source_library")
            case .spotify: return L("search_source_spotify")
            case .yandex: return L("search_source_yandex")
            case .vk: return L("vk_music_name")
            case .youtube: return L("search_source_youtube")
            case .sources: return L("search_sources_title")
            }
        }

        var symbol: String {
            switch self {
            case .library: return "music.note.house"
            case .spotify: return "dot.radiowaves.left.and.right"
            case .yandex: return "music.note"
            case .vk: return "person.2.wave.2"
            case .youtube: return "play.rectangle"
            case .sources: return "antenna.radiowaves.left.and.right"
            }
        }

        var tint: Color {
            switch self {
            case .library: return .secondary
            case .spotify: return Color(red: 0.12, green: 0.84, blue: 0.38)
            case .yandex: return Color(red: 1, green: 0.8, blue: 0)
            case .vk: return Color(red: 0.0, green: 0.47, blue: 1)
            case .youtube: return Color(red: 1, green: 0.18, blue: 0.18)
            case .sources: return .orange
            }
        }
    }

    struct LocalResult {
        var tracks: [Track] = []
        var artists: [LocalArtist] = []
        var playlists: [LocalPlaylist] = []
        var isEmpty: Bool { tracks.isEmpty && artists.isEmpty && playlists.isEmpty }
    }

    struct SourceArtist: Identifiable {
        let name: String
        let trackCount: Int
        let thumbnailUrl: String?
        var id: String { name.lowercased() }
    }

    @Published var source: Source = Source(rawValue: UserDefaults.standard.string(forKey: "searchSource") ?? "") ?? .spotify {
        didSet {
            guard source != oldValue else { return }
            UserDefaults.standard.set(source.rawValue, forKey: "searchSource")
            result = nil
            local = nil
            sourceMatches = []
            vkPlaylists = []
            closeArtist()
            search(force: true)
        }
    }
    @Published var onlySource: AudioProviderId? = AudioProviderId(rawValue: UserDefaults.standard.string(forKey: "experimentalSearchSource") ?? "") {
        didSet {
            guard onlySource != oldValue else { return }
            UserDefaults.standard.set(onlySource?.rawValue ?? "", forKey: "experimentalSearchSource")
            sourceMatches = []
            vkPlaylists = []
            closeArtist()
            if source == .sources { search(force: true) }
        }
    }
    @Published private(set) var local: LocalResult?
    @Published private(set) var sourceMatches: [ProviderMatch] = []
    @Published private(set) var vkPlaylists: [VkProvider.VkPlaylist] = []
    @Published private(set) var vkPlaylistsLoading = false
    @Published private(set) var selectedArtist: String?
    @Published private(set) var artistTracks: [ProviderMatch] = []
    @Published private(set) var artistLoading = false
    var youtubeFilter: SearchScreen.Filter = .all
    private lazy var youtube = YtmCatalog()

    var sourceArtists: [SourceArtist] {
        let grouped = Dictionary(grouping: sourceMatches.filter { !$0.artist.trimmingCharacters(in: .whitespaces).isEmpty }) {
            $0.artist.trimmingCharacters(in: .whitespaces).lowercased()
        }
        return grouped.map { _, matches in
            SourceArtist(name: matches[0].artist.trimmingCharacters(in: .whitespaces), trackCount: matches.count,
                         thumbnailUrl: matches.first(where: { $0.thumbnailUrl != nil })?.thumbnailUrl)
        }.sorted { $0.trackCount > $1.trackCount }
    }

    /// Яндекс и ВК — только когда аккаунт подключён (как на Android).
    func available(_ env: AppEnvironment) -> [Source] {
        Source.allCases.filter {
            switch $0 {
            case .yandex: return env.spotify.yandex != nil
            case .vk: return env.spotify.vkCatalog != nil
            case .sources: return env.prefs.settings.get(PK.experimentalSearchEnabled) ?? true
            default: return true
            }
        }
    }

    @Published var query = "" {
        didSet { if query != oldValue { scheduleSearch() } }
    }
    @Published private(set) var result: SpotifySearchResult?
    @Published private(set) var isLoading = false
    @Published private(set) var error: String?
    @Published private(set) var history: [String] = []
    /// Запрос, по которому показаны результаты.
    private(set) var submitted = ""

    private weak var env: AppEnvironment?
    private var task: Task<Void, Never>?
    private var artistTask: Task<Void, Never>?

    func attach(_ env: AppEnvironment) {
        if self.env == nil {
            self.env = env
            loadHistory()
        }
        if !available(env).contains(source) { source = .spotify }
    }

    /// Ссылка в строке поиска (Android 2.1.3): Spotify, Яндекс, Drxwnify — открыть экран; YouTube — искать по названию ролика.
    private func handleLink(_ q: String) -> Bool {
        guard q.contains("://") || q.hasPrefix("www.") || q.hasPrefix("youtu"), let url = URL(string: q.hasPrefix("http") || q.contains("://") ? q : "https://" + q) else { return false }
        if let t = AppLinks.parse(url) {
            DispatchQueue.main.async { self.env?.linkTarget = t; self.query = "" }
            return true
        }
        let host = url.host?.lowercased() ?? ""
        guard host.contains("youtube.com") || host.contains("youtu.be") else { return false }
        var c = URLComponents(string: "https://www.youtube.com/oembed")
        c?.queryItems = [URLQueryItem(name: "url", value: url.absoluteString), URLQueryItem(name: "format", value: "json")]
        guard let api = c?.url else { return false }
        isLoading = true
        URLSession.shared.dataTask(with: api) { [weak self] data, _, _ in
            let o = data.flatMap { JSON.object($0) }
            var title = o?.str("title") ?? ""
            let author = (o?.str("author_name") ?? "").replacingOccurrences(of: " - Topic", with: "")
            if !author.isEmpty && !title.lowercased().contains(author.lowercased()) { title = author + " " + title }
            DispatchQueue.main.async {
                guard let self = self else { return }
                self.isLoading = false
                if title.isEmpty { self.error = L("ios_link_not_recognized") } else { self.query = title; self.submit() }
            }
        }.resume()
        return true
    }

    private func scheduleSearch() {
        task?.cancel()
        let q = query.trimmingCharacters(in: .whitespaces)
        if handleLink(q) { return }
        if q.isEmpty {
            result = nil
            local = nil
            error = nil
            isLoading = false
            return
        }
        task = Task { [weak self] in
            // Ждём паузу в наборе.
            try? await Task.sleep(nanoseconds: 450_000_000)
            if Task.isCancelled { return }
            await self?.run(q)
        }
    }

    /// Ввод завершён: искать сразу и запомнить запрос.
    func submit() {
        let q = query.trimmingCharacters(in: .whitespaces)
        guard !q.isEmpty else { return }
        saveHistory(q)
        search(force: true)
    }

    func search(force: Bool) {
        task?.cancel()
        let q = query.trimmingCharacters(in: .whitespaces)
        guard !q.isEmpty else { return }
        task = Task { [weak self] in await self?.run(q) }
    }

    private func run(_ q: String) async {
        guard let env = env else { return }
        await MainActor.run {
            self.isLoading = true
            self.error = nil
        }
        do {
            let picked = await MainActor.run { (self.source, self.onlySource, self.youtubeFilter) }
            let src = picked.0
            if src == .sources {
                let vk: VkProvider? = (picked.1 == nil || picked.1 == .VK) ? env.audio.provider(.VK) as? VkProvider : nil
                if let vk, vk.isReady() {
                    await MainActor.run { self.vkPlaylistsLoading = true }
                }
                async let playlists = searchVkPlaylists(vk, query: q)
                let found = await SourceSearch.search(q, only: picked.1, engine: env.audio)
                if Task.isCancelled { return }
                let albums = await playlists
                await MainActor.run {
                    self.sourceMatches = found
                    self.vkPlaylists = albums
                    self.vkPlaylistsLoading = false
                    self.result = nil
                    self.local = nil
                    self.submitted = q
                    self.isLoading = false
                }
                await SourceSearch.remember(found, engine: env.audio)
                return
            }
            if src == .library {
                let lib = env.library
                let n = q.lowercased()
                var l = LocalResult()
                l.tracks = lib.songs(sort: .playTime, descending: true)
                    .filter { $0.title.lowercased().contains(n) || $0.artistNames.lowercased().contains(n) || ($0.albumName ?? "").lowercased().contains(n) }
                l.artists = lib.artists().filter { $0.name.lowercased().contains(n) }
                l.playlists = lib.playlists().filter { $0.name.lowercased().contains(n) }
                if Task.isCancelled { return }
                let local = l
                await MainActor.run {
                    self.local = local
                    self.submitted = q
                    self.isLoading = false
                }
                return
            }
            let r: SpotifySearchResult
            switch src {
            case .library, .spotify, .sources: r = try await env.spotify.searchIn(.SPOTIFY, q, limit: 20)
            case .yandex: r = try await env.spotify.searchIn(.YANDEX, q, limit: 20)
            case .vk: r = try await env.spotify.searchIn(.VK, q, limit: 20)
            case .youtube: r = try await youtubeSearch(q, filter: picked.2)
            }
            if Task.isCancelled { return }
            await MainActor.run {
                self.result = r
                self.submitted = q
                self.isLoading = false
                if let engine = self.env?.audio {
                    SearchPrefetch.shared.start(tracks: r.tracks, engine: engine)
                }
            }
        } catch {
            if Task.isCancelled || error is CancellationError { return }
            let message = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
            await MainActor.run {
                self.error = message
                self.isLoading = false
            }
        }
    }

    private func searchVkPlaylists(_ vk: VkProvider?, query: String) async -> [VkProvider.VkPlaylist] {
        guard let vk, vk.isReady() else { return [] }
        return (try? await vk.searchPlaylists(query)) ?? []
    }

    func openArtist(_ name: String) {
        artistTask?.cancel()
        selectedArtist = name
        artistLoading = true
        artistTracks = sourceMatches.filter { $0.artist.caseInsensitiveCompare(name) == .orderedSame }
        guard let env else {
            artistLoading = false
            return
        }
        let only = onlySource
        artistTask = Task { [weak self] in
            let found = await SourceSearch.search(name, only: only, engine: env.audio).filter {
                $0.artist.caseInsensitiveCompare(name) == .orderedSame || $0.artist.range(of: name, options: .caseInsensitive) != nil
            }
            guard !Task.isCancelled else { return }
            await MainActor.run {
                guard let self, self.selectedArtist == name else { return }
                var seen = Set(self.artistTracks.map { SourceSearch.catalogId(of: $0) })
                self.artistTracks.append(contentsOf: found.filter { seen.insert(SourceSearch.catalogId(of: $0)).inserted })
                self.artistLoading = false
            }
            await SourceSearch.remember(found, engine: env.audio)
        }
    }

    func closeArtist() {
        artistTask?.cancel()
        artistLoading = false
        selectedArtist = nil
        artistTracks = []
    }

    private func youtubeSearch(_ q: String, filter: SearchScreen.Filter) async throws -> SpotifySearchResult {
        let catalogFilter: YtmCatalog.SearchFilter?
        switch filter {
        case .all: catalogFilter = nil
        case .songs: catalogFilter = .songs
        case .videos: catalogFilter = .videos
        case .artists: catalogFilter = .artists
        case .albums: catalogFilter = .albums
        case .playlists: catalogFilter = .playlists
        case .podcasts: catalogFilter = .podcasts
        }
        return try await youtube.search(q, filter: catalogFilter)
    }

    // MARK: - История (таблица `search_history`)

    private func loadHistory() {
        guard let db = env?.database else { return }
        history = (try? db.pool.read { try String.fetchAll($0, sql: "SELECT query FROM search_history ORDER BY id DESC LIMIT 30") }) ?? []
    }

    private func saveHistory(_ q: String) {
        guard let db = env?.database, !(env?.prefs.settings.get(PK.pauseSearchHistory) ?? false) else { return }
        try? db.pool.write {
            try $0.execute(sql: "DELETE FROM search_history WHERE query = ?", arguments: [q])
            try $0.execute(sql: "INSERT INTO search_history (query) VALUES (?)", arguments: [q])
        }
        loadHistory()
    }

    func removeHistory(_ q: String) {
        guard let db = env?.database else { return }
        try? db.pool.write { try $0.execute(sql: "DELETE FROM search_history WHERE query = ?", arguments: [q]) }
        loadHistory()
    }

    func clearHistory() {
        guard let db = env?.database else { return }
        try? db.pool.write { try $0.execute(sql: "DELETE FROM search_history") }
        loadHistory()
    }
}
