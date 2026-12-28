import SwiftUI

/// Вкладка «Библиотека»: медиатека аккаунта Spotify (LIB-010, LIB-011).
struct LibraryScreen: View {
    @ObservedObject private var account = MainAccount.shared
    @EnvironmentObject private var env: AppEnvironment

    var body: some View {
        SpotifyLibraryContent(settings: env.prefs.settings, session: env.spotifyTokens.state, library: env.library)
            .rootTitle(L(account.main == nil ? "ios_local_library" : "filter_library")) { TopBarIcons() }
    }
}

private struct SpotifyLibraryContent: View {
    @EnvironmentObject private var env: AppEnvironment
    @ObservedObject var settings: TypedStore
    @ObservedObject var session: SpotifyTokenManager.State

    private enum Filter: String, CaseIterable, Identifiable {
        case all, playlists, albums, artists, local, podcasts, reviews, vk, concerts, spotifyTab, yandexTab
        var id: String { rawValue }

        var title: String {
            switch self {
            case .all: return L("filter_all")
            case .playlists: return L("filter_playlists")
            case .albums: return L("filter_albums")
            case .artists: return L("filter_artists")
            case .local: return L("filter_local")
            case .podcasts: return L("filter_podcasts")
            case .reviews: return "drxwnslvt's"
            case .vk: return "VK"
            case .concerts: return L("concerts_chip")
            case .spotifyTab: return "Spotify"
            case .yandexTab: return L("yandex_tab_short")
            }
        }
    }

    @StateObject private var loader = Loader<[SpotifyLibraryEntry]>()
    @State private var filter = Filter.all
    @State private var loadedFor = ""
    @ObservedObject var library: LibraryStore
    @EnvironmentObject private var downloads: DownloadManager
    @State private var localPlaylists: [LocalPlaylist] = []
    @State private var localArtists: [LocalArtist] = []
    @State private var localAlbums: [LocalAlbum] = []
    @State private var summary = LibraryStore.Summary()
    @State private var creating = false
    @State private var searching = false
    @State private var importing = false
    @State private var query = ""
    @State private var newName = ""
    /// Сетка 3 в ряд или список (LIB-002), как `spotify_library_grid` на Android.
    @AppStorage("spotify_library_grid") private var grid = false
    /// Порядок: недавние (как в аккаунте), дата добавления, по алфавиту, автор.
    @AppStorage("library_sort") private var sortRaw = "RECENTS"
    @AppStorage("library_sort_reversed") private var reversed = false
    @ObservedObject private var pins = LibraryPins.shared

    /// Год выпуска (только на «Альбомах», Android 2.3.0): заголовки годов и фильтр по году.
    @State private var yearFilter: Int?
    @State private var fetchedYears: [String: Int] = AlbumYears.load()
    private var yearSort: Bool { sort == .year && filter == .albums }

    private enum Sort: String, CaseIterable {
        case recents = "RECENTS", dateAdded = "DATE_ADDED", name = "NAME", creator = "CREATOR", year = "YEAR"
        var title: String {
            switch self {
            case .year: return L("lib_sort_year")
            case .recents: return L("lib_sort_recents")
            case .dateAdded: return L("lib_sort_recently_added")
            case .name: return L("lib_sort_alphabetical")
            case .creator: return L("lib_sort_creator")
            }
        }
    }

    private var sort: Sort { Sort(rawValue: sortRaw) ?? .recents }

    /// Чья медиатека на экране: аккаунт Spotify или Яндекса (основной источник, как `Catalog.source`).
    private var userId: String {
        if env.spotify.vkIsSource { return "vk:" + (settings.get(PK.vkUserId) ?? "linked") }
        if env.spotify.yandexIsSource { return "ym:" + (settings.get(PK.yandexUid) ?? "linked") }
        return settings.get(PK.spotifySpDc).map { _ in settings.get(PK.spotifyUserId) ?? "linked" } ?? ""
    }
    private var isLinked: Bool { MainAccount.shared.main != nil }

    var body: some View {
        list
        .toolbar {
            ToolbarItem(placement: .navigationBarLeading) {
                Menu {
                    Button {
                        filter = .playlists
                        query = ""
                        creating = true
                    } label: { Label(L("create_playlist"), systemImage: "plus") }
                    Button { importing = true } label: {
                        Label(L("import_playlist"), systemImage: "square.and.arrow.down.on.square")
                    }
                } label: {
                    Image(systemName: "plus").barIcon().accessibilityLabel(L("create_playlist"))
                }
            }
        }
        .onAppear {
            reloadIfNeeded()
            reloadLocal()
        }
        .onChange(of: userId) { _ in reloadIfNeeded() }
        .onChange(of: yearSort) { _ in fillYears() }
        .onChange(of: loader.value?.count ?? 0) { _ in fillYears() }
        .onChange(of: library.revision) { _ in reloadLocal() }
        .onReceive(env.$debugLibraryFilter.compactMap { $0 }) { f in
            if f == "songs" { filter = .local }
            else if let v = Filter(rawValue: f) { filter = v }
            env.debugLibraryFilter = nil
        }
    }

    /// Раздел «Локальные» 1в1 как `LibraryLocalScreen.kt` на Android:
    /// локальные лайки, скачанные, кэшированные, загруженные (+ лайки аккаунта, если подключён).
    @ViewBuilder private var localTabRows: some View {
        if settings.get(PK.showLikedPlaylist) ?? true {
            localNavRow("heart", L("local_liked"), summary.liked > 0 ? summary.liked : nil, LocalTrackListScreen(kind: .liked))
        }
        if settings.get(PK.showDownloadedPlaylist) ?? true {
            localNavRow("arrow.down.circle", L("offline"), downloads.downloadedCount, LocalTrackListScreen(kind: .downloaded))
        }
        if settings.get(PK.showCachedPlaylist) ?? true {
            localNavRow("internaldrive", L("cached_playlist"), nil, CachePlaylistScreen())
        }
        if settings.get(PK.showUploadedPlaylist) ?? true {
            localNavRow("arrow.up.circle", L("uploaded_playlist"), nil, LocalFilesScreen())
        }
        if isLinked {
            localNavRow("heart.fill", L("liked_songs"), nil, SpotifyLikedSongsScreen())
        }
    }

    private func localNavRow<D: View>(_ symbol: String, _ title: String, _ count: Int?, _ destination: D) -> some View {
        NavigationLink(destination: destination) {
            HStack(spacing: 16) {
                Image(systemName: symbol)
                    .font(.system(size: 26, weight: .regular))
                    .foregroundColor(.secondary)
                    .frame(width: 56, height: 56)
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(.headline).lineLimit(1)
                    if let count = count {
                        Text(LPlural("n_song", count)).font(.subheadline).foregroundColor(.secondary).lineLimit(1)
                    }
                }
            }
            .padding(.vertical, 4)
        }
        .themedRow()
    }

    private func localPlaylistRow(_ p: LocalPlaylist) -> some View {
        NavigationLink(destination: LocalPlaylistScreen(playlist: p)) {
            HStack(spacing: 12) {
                PlaylistCover(playlist: p, size: 52)
                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 5) {
                        if pins.pinned.contains(LibraryPins.localKey(p.id)) {
                            Image(systemName: "pin.fill").font(.caption2).foregroundColor(LibraryAccent.color())
                        }
                        Text(p.name).lineLimit(1)
                    }
                    Text(L("ios_playlist") + " · " + LPlural("n_song", p.songCount)).font(.caption).foregroundColor(.secondary)
                }
            }
            .padding(.vertical, 2)
        }
        .contextMenu {
            Button(action: { pins.toggle(LibraryPins.localKey(p.id)) }) {
                Label(L(pins.pinned.contains(LibraryPins.localKey(p.id)) ? "library_unpinned" : "library_pinned"), systemImage: "pin")
            }
        }
        .themedRow()
    }

    /// Строка общего списка: запись медиатеки или свой плейлист.
    private enum LibRow: Identifiable {
        case entry(SpotifyLibraryEntry)
        case local(LocalPlaylist)
        var id: String {
            switch self {
            case .entry(let e): return "e:" + e.id
            case .local(let p): return "l:" + p.id
            }
        }
    }

    /// Как на Android: «Любимые треки», затем закреплённое (медиатека и свои плейлисты) в порядке закрепления,
    /// затем свои плейлисты, затем остальная медиатека в выбранном порядке.
    private var rows: [LibRow] {
        var out: [(Int, Int, LibRow)] = []
        for (i, e) in entries.enumerated() {
            let r = e.kind == .likedSongs ? -1 : (pins.index(LibraryPins.key(e)) ?? (e.pinned ? 50_000 : 200_000))
            out.append((r, i, .entry(e)))
        }
        if filter == .all || filter == .playlists {
            let q = query.trimmingCharacters(in: .whitespaces)
            for (i, p) in localPlaylists.enumerated() where q.isEmpty || p.name.localizedCaseInsensitiveContains(q) {
                out.append((pins.index(LibraryPins.localKey(p.id)) ?? 100_000, i, .local(p)))
            }
        }
        return out.sorted { $0.0 != $1.0 ? $0.0 < $1.0 : $0.1 < $1.1 }.map { $0.2 }
    }

    private func autoRow<D: View>(_ title: String, _ symbol: String, _ color: Color, _ detail: String?, _ destination: D) -> some View {
        autoRowLink(title, symbol, color, detail, destination).themedRow()
    }

    private func autoRowLink<D: View>(_ title: String, _ symbol: String, _ color: Color, _ detail: String?, _ destination: D) -> some View {
        NavigationLink(destination: destination) {
            HStack(spacing: 12) {
                Image(systemName: symbol).font(.title3).foregroundColor(.white)
                    .frame(width: 48, height: 48)
                    .background(color.opacity(0.85))
                    .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).lineLimit(1)
                    if let d = detail { Text(d).font(.caption).foregroundColor(.secondary) }
                }
            }
        }
    }

    private func cancelCreate() {
        creating = false
        newName = ""
    }

    private func createPlaylist() {
        let name = newName.trimmingCharacters(in: .whitespaces)
        guard !name.isEmpty else { return }
        library.createPlaylist(name: name)
        cancelCreate()
    }

    private func reloadLocal() {
        let lib = library
        DispatchQueue.global(qos: .userInitiated).async {
            let p = lib.playlists(), s = lib.summary(), a = lib.artists(), albums = lib.albums()
            DispatchQueue.main.async {
                localPlaylists = p
                summary = s
                localArtists = a
                localAlbums = albums
            }
        }
    }

    /// Альбомы с годами, дочитанными позже; без аккаунта — также сохранённые альбомы и артисты приложения.
    private var allEntries: [SpotifyLibraryEntry] {
        let account = (loader.value ?? []).map { e in
            // Как на Android: при Spotify вместо его «Любимых» — все лайки приложения (они включают лайки Spotify).
            // Пока лайков в приложении меньше, чем в Spotify (не импортированы), остаётся список аккаунта.
            if e.kind == .likedSongs, MainAccount.shared.main == .SPOTIFY, summary.liked > 0, summary.liked >= e.totalCount {
                var c = e
                c.totalCount = summary.liked
                c.uri = SpotifyLibraryEntry.appLikedUri
                return c
            }
            guard e.kind == .album, e.year == nil, let y = fetchedYears[e.id] else { return e }
            var c = e
            c.year = y
            return c
        }
        guard !isLinked else { return account }
        let formatter = ISO8601DateFormatter()
        func addedAt(_ timestamp: Int64?) -> String? {
            timestamp.map { formatter.string(from: Date(timeIntervalSince1970: Double($0) / 1000)) }
        }
        let appLikes = SpotifyLibraryEntry(
            kind: .likedSongs,
            id: "app_liked",
            uri: SpotifyLibraryEntry.appLikedUri,
            name: L("liked_songs"),
            pinned: true,
            totalCount: summary.liked
        )
        let albums = localAlbums.map {
            SpotifyLibraryEntry(kind: .album, id: $0.id, uri: SpotifyLibraryEntry.appAlbumPrefix + $0.id,
                                name: $0.title, creator: $0.artistNames.isEmpty ? nil : $0.artistNames,
                                imageUrl: $0.thumbnailUrl, addedAt: addedAt($0.addedAt), year: $0.year)
        }
        let artists = localArtists.map {
            SpotifyLibraryEntry(kind: .artist, id: $0.id, uri: SpotifyLibraryEntry.appArtistPrefix + $0.id,
                                name: $0.name, imageUrl: $0.thumbnailUrl, addedAt: addedAt($0.addedAt))
        }
        return [appLikes] + albums + artists + account
    }

    /// Годы, из которых альбомы медиатеки, новые сверху: варианты фильтра.
    private var availableYears: [Int] {
        guard yearSort else { return [] }
        return Array(Set(allEntries.filter { $0.kind == .album }.compactMap { $0.year })).sorted(by: >)
    }

    private var entries: [SpotifyLibraryEntry] {
        let all = allEntries
        let filtered: [SpotifyLibraryEntry]
        switch filter {
        case .all: filtered = all
        case .local, .podcasts, .reviews, .vk, .concerts, .spotifyTab, .yandexTab: filtered = []
        case .playlists: filtered = all.filter { $0.kind == .playlist || $0.kind == .folder || $0.kind == .likedSongs }
        case .albums: filtered = all.filter { $0.kind == .album }
        case .artists: filtered = all.filter { $0.kind == .artist }
        }
        let q = query.trimmingCharacters(in: .whitespaces)
        let matched = q.isEmpty ? filtered : filtered.filter {
            $0.name.localizedCaseInsensitiveContains(q) || ($0.creator ?? "").localizedCaseInsensitiveContains(q)
        }
        let sorted: [SpotifyLibraryEntry]
        // «Год» относится к альбомам; на других фишках — обычный порядок.
        switch sort == .year && filter != .albums ? Sort.recents : sort {
        case .recents: sorted = matched
        case .year:
            let byYear = yearFilter.map { y in matched.filter { $0.year == y } } ?? matched
            sorted = byYear.enumerated().sorted { a, b in
                let x = a.element.year ?? Int.min, y = b.element.year ?? Int.min
                return x != y ? x > y : a.offset < b.offset
            }.map { $0.element }
        case .dateAdded:
            sorted = matched.enumerated().sorted { a, b in
                let x = a.element.addedAt ?? "", y = b.element.addedAt ?? ""
                return x != y ? x > y : a.offset < b.offset
            }.map { $0.element }
        case .name: sorted = matched.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
        case .creator:
            sorted = matched.sorted { a, b in
                let c = (a.creator ?? a.name).localizedCaseInsensitiveCompare(b.creator ?? b.name)
                return c != .orderedSame ? c == .orderedAscending : a.name.localizedCaseInsensitiveCompare(b.name) == .orderedAscending
            }
        }
        // «Любимые треки» всегда первыми (LIB-011), затем свои закрепления, затем закреплённые в аккаунте.
        func rank(_ e: SpotifyLibraryEntry) -> Int {
            if e.kind == .likedSongs { return -1 }
            if let i = pins.index(LibraryPins.key(e)) { return i }
            return e.pinned ? 50_000 : Int.max
        }
        return (reversed ? sorted.reversed() : sorted).enumerated().sorted { a, b in
            let ra = rank(a.element), rb = rank(b.element)
            return ra != rb ? ra < rb : a.offset < b.offset
        }.map { $0.element }
    }

    private var list: some View {
        SelectableTrackList {
            chips
                .background(NavigationLink(destination: ImportPlaylistScreen(), isActive: $importing) { EmptyView() }.opacity(0))
                .listRowInsets(EdgeInsets(top: 6, leading: 0, bottom: 2, trailing: 0))
                .listRowBackground(Color.clear)
                .listRowSeparatorHiddenCompat()  // разделители — только между альбомами/треками, не у шапки
            if filter != .local && filter != .reviews && filter != .vk && filter != .concerts && filter != .spotifyTab && filter != .yandexTab && filter != .podcasts {
                toolsRow
                    .listRowBackground(Color.clear)
                    .listRowSeparatorHiddenCompat()
                if searching {
                    HStack(spacing: 8) {
                        Image(systemName: "magnifyingglass").foregroundColor(.secondary)
                        TextField(L("search"), text: $query)
                            .autocapitalization(.none)
                            .disableAutocorrection(true)
                        if !query.isEmpty {
                            Button(action: { query = "" }) {
                                Image(systemName: "xmark.circle.fill").foregroundColor(.secondary)
                            }
                            .buttonStyle(BorderlessButtonStyle())
                        }
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
                    .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Color.secondary.opacity(0.16)))
                    .listRowBackground(Color.clear)
                    .listRowSeparatorHiddenCompat()
                }
            }
            if filter == .local {
                localTabRows
            } else if filter == .reviews {
                ReviewsSection()
            } else if filter == .vk {
                VkLibrarySection(vk: env.vk)
            } else if filter == .spotifyTab {
                AccountTabSection(source: .SPOTIFY)
            } else if filter == .yandexTab {
                AccountTabSection(source: .YANDEX)
            } else if filter == .podcasts {
                LibraryPodcastsScreen()
            } else if filter == .concerts {
                ConcertsSection()
            } else {
            if creating {
                HStack {
                    TextField(L("playlist_name"), text: $newName, onCommit: createPlaylist)
                    Button(L("create_playlist"), action: createPlaylist).buttonStyle(BorderlessButtonStyle())
                    Button(action: cancelCreate) { Image(systemName: "xmark") }.buttonStyle(BorderlessButtonStyle())
                }
                .themedRow()
            }
            if grid && (filter == .all || filter == .playlists) {
                ForEach(localPlaylists) { localPlaylistRow($0) }
            }
            if grid {
                let cols = (settings.get(PK.gridItemSize) ?? "BIG") == "BIG" ? 2 : 3
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10), count: cols), spacing: 14) {
                    ForEach(entries) { entry in
                        NavigationLink(destination: SpotifyLibraryEntryDestination(entry: entry)) {
                            SpotifyLibraryEntryCell(entry: entry, pinnedHere: pins.pinned.contains(LibraryPins.key(entry)))
                        }
                        .buttonStyle(PlainButtonStyle())
                        .contextMenu { pinButton(entry) }
                    }
                }
                .listRowBackground(Color.clear)
                .listRowSeparatorHiddenCompat()
            } else if yearSort && yearFilter == nil {
                // Порядок «Год» списком: заголовок там, где начинается год (закреплённые сверху — без повторов).
                ForEach(Array(yearRows.enumerated()), id: \.offset) { _, row in
                    if let y = row.year {
                        Text(String(y)).font(.headline).foregroundColor(LibraryAccent.color())
                            .padding(.top, 8).listRowBackground(Color.clear).listRowSeparatorHiddenCompat()
                    }
                    NavigationLink(destination: SpotifyLibraryEntryDestination(entry: row.entry)) {
                        SpotifyLibraryEntryRow(entry: row.entry, pinnedHere: pins.pinned.contains(LibraryPins.key(row.entry)), showYear: true)
                    }
                    .contextMenu { pinButton(row.entry) }
                    .themedRow()
                }
            } else {
                ForEach(rows) { row in
                    switch row {
                    case .entry(let entry):
                        NavigationLink(destination: SpotifyLibraryEntryDestination(entry: entry)) {
                            SpotifyLibraryEntryRow(entry: entry, pinnedHere: pins.pinned.contains(LibraryPins.key(entry)), showYear: yearSort)
                        }
                        .contextMenu { pinButton(entry) }
                        .themedRow()
                    case .local(let p):
                        localPlaylistRow(p)
                    }
                }
            }

            if case .failed(let message) = loader.state {
                LoadStatusRow(isLoading: false, error: message, retry: { reload(force: true) })
            } else if loader.isLoading {
                LoadStatusRow(isLoading: true, error: nil, retry: {})
            }
            }
            Color.clear.frame(height: 1).listRowBackground(Color.clear).listRowSeparatorHiddenCompat().miniPlayerInset()
        }
        .listStyle(PlainListStyle())
    }

    /// Фишки как на Android (`LibraryChips`): Плейлисты, Альбомы, Исполнители, Локальные, (+ вкладки аккаунтов / drxwnslvt's / Афиша);
    /// с выбором — «✕» и одна выбранная, у «Плейлистов» справа «+» (создать / импортировать).
    private var chipList: [Filter] {
        var list: [Filter] = [.albums, .artists, .local, .playlists]
        if MainAccount.shared.main == .YOUTUBE { list.append(.podcasts) }
        if env.friends.selfVerified { list.append(.reviews) }
        // Другие привязанные аккаунты — вкладками, если включены на странице аккаунта (Android 2.3.0).
        let tabs = MainAccount.shared.tabs
        if tabs.contains(.SPOTIFY) { list.append(.spotifyTab) }
        if tabs.contains(.YANDEX) { list.append(.yandexTab) }
        if tabs.contains(.VK) { list.append(.vk) }
        if Concerts.isEnabled { list.append(.concerts) }
        return list
    }

    private func chipTitle(_ f: Filter) -> String { f.title }

    private func chip(_ f: Filter, selected: Bool) -> some View {
        Button(action: { withAnimation(.easeOut(duration: 0.2)) { filter = selected ? .all : f } }) {
            Text(chipTitle(f))
                .font(.subheadline.weight(.medium))
                .padding(.horizontal, 16).frame(height: 36)
                .foregroundColor(selected ? LibraryAccent.onColor() : .primary)
                .background(Capsule().fill(selected ? LibraryAccent.color() : Color.clear))
                .overlay(Capsule().strokeBorder(Color.secondary.opacity(selected ? 0 : 0.55), lineWidth: 1))
                .contentShape(Capsule())
        }
        .buttonStyle(PlainButtonStyle())
    }

    private var chips: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                if filter == .all {
                    ForEach(chipList) { chip($0, selected: false) }
                } else {
                    Button(action: { withAnimation(.easeOut(duration: 0.2)) { filter = .all } }) {
                        Image(systemName: "xmark").font(.system(size: 14, weight: .semibold))
                            .frame(width: 36, height: 36)
                            .background(Circle().fill(Color.secondary.opacity(0.22)))
                    }
                    .buttonStyle(PlainButtonStyle())
                    chip(filter, selected: true)
                }
            }
            .foregroundColor(.primary)
            .padding(.horizontal, 16)
        }
    }

    @ViewBuilder private func pinButton(_ entry: SpotifyLibraryEntry) -> some View {
        if entry.kind != .likedSongs {
            Button(action: {
                pins.toggle(LibraryPins.key(entry))
                UIImpactFeedbackGenerator(style: .medium).impactOccurred()
            }) {
                if pins.pinned.contains(LibraryPins.key(entry)) {
                    Label(L("library_unpinned"), systemImage: "pin.slash")
                } else {
                    Label(L("library_pinned"), systemImage: "pin")
                }
            }
        }
    }

    /// Строка под фишками: порядок, вид (список/сетка), новый плейлист, обновить.
    private var toolsRow: some View {
        HStack(spacing: 18) {
            Menu {
                ForEach(Sort.allCases.filter { $0 != .year || filter == .albums }, id: \.self) { s in
                    Button(action: { sortRaw = s.rawValue }) {
                        if s == sort { Label(s.title, systemImage: "checkmark") } else { Text(s.title) }
                    }
                }
            } label: {
                Text((sort == .year && filter != .albums ? Sort.recents : sort).title).font(.subheadline.weight(.medium))
            }
            // Фильтр по году — при порядке «Год» на «Альбомах».
            if !availableYears.isEmpty {
                Menu {
                    Button(action: { yearFilter = nil }) {
                        if yearFilter == nil { Label(L("lib_year_all"), systemImage: "checkmark") } else { Text(L("lib_year_all")) }
                    }
                    ForEach(availableYears, id: \.self) { y in
                        Button(action: { yearFilter = y }) {
                            if y == yearFilter { Label(String(y), systemImage: "checkmark") } else { Text(String(y)) }
                        }
                    }
                } label: {
                    Label(yearFilter.map(String.init) ?? L("lib_year_filter"), systemImage: "slider.horizontal.3")
                        .font(.subheadline.weight(.medium))
                        .padding(.horizontal, 10).frame(height: 30)
                        .foregroundColor(yearFilter != nil ? LibraryAccent.onColor() : .primary)
                        .background(Capsule().fill(yearFilter != nil ? LibraryAccent.color() : Color.secondary.opacity(0.22)))
                }
            }
            // Стрелка — обратный порядок, как на Android.
            Button(action: { reversed.toggle() }) {
                Image(systemName: reversed ? "arrow.up" : "arrow.down").font(.caption.weight(.semibold))
            }
            .buttonStyle(BorderlessButtonStyle())
            Spacer()
            Button(action: { withAnimation { searching.toggle(); if !searching { query = "" } } }) { Image(systemName: "magnifyingglass") }
                .buttonStyle(BorderlessButtonStyle())
            Button(action: { grid.toggle() }) { Image(systemName: grid ? "list.bullet" : "square.grid.2x2") }
                .buttonStyle(BorderlessButtonStyle())
        }
        .foregroundColor(.primary)
    }

    private func reloadIfNeeded() {
        guard isLinked else {
            loader.reset()
            loadedFor = ""
            return
        }
        if loadedFor != userId {
            loadedFor = userId
            reload(force: true)
        } else {
            reload(force: false)
        }
    }

    private func reload(force: Bool) {
        let api = env.spotify
        loader.load(force: force) { try await api.myLibraryAll() }
    }

    private struct YearRow {
        var year: Int?
        var entry: SpotifyLibraryEntry
    }

    private var yearRows: [YearRow] {
        var headed = Set<Int>()
        var out: [YearRow] = []
        let list = entries
        for (i, e) in list.enumerated() {
            var heading: Int?
            if let y = e.year, i == 0 || list[i - 1].year != y, headed.insert(y).inserted { heading = y }
            out.append(YearRow(year: heading, entry: e))
        }
        return out
    }

    /// Годы, которых медиатека не дала, дочитываются по альбому, пока включён порядок «Год» (по 4 за раз).
    private func fillYears() {
        guard yearSort else { yearFilter = nil; return }
        let missing = Array(Set(allEntries.filter {
            $0.kind == .album && $0.year == nil && !$0.id.isEmpty && !$0.uri.hasPrefix(SpotifyLibraryEntry.appAlbumPrefix)
        }.map { $0.id }))
        guard !missing.isEmpty else { return }
        let api = env.spotify
        Task {
            var i = 0
            while i < missing.count {
                let chunk = missing[i..<min(i + 4, missing.count)]
                var add: [String: Int] = [:]
                await withTaskGroup(of: (String, Int?).self) { g in
                    for id in chunk {
                        g.addTask { (id, (try? await api.album(id))?.releaseDate.flatMap { Int($0.prefix(4)) }) }
                    }
                    for await (id, y) in g { if let y = y { add[id] = y } }
                }
                i += 4
                if !add.isEmpty {
                    let found = add
                    await MainActor.run {
                        fetchedYears.merge(found) { $1 }
                        AlbumYears.save(fetchedYears)
                    }
                }
            }
        }
    }
}

/// Годы альбомов, дочитанные по одному: хранятся на телефоне, чтобы не спрашивать снова.
enum AlbumYears {
    private static let key = "library_album_years"
    static func load() -> [String: Int] { UserDefaults.standard.dictionary(forKey: key) as? [String: Int] ?? [:] }
    static func save(_ map: [String: Int]) { UserDefaults.standard.set(map, forKey: key) }
}

struct SpotifyLibraryEntryRow: View {
    let entry: SpotifyLibraryEntry
    /// Закреплено на этом телефоне.
    var pinnedHere = false
    /// Порядок «Год»: год в подписи альбома.
    var showYear = false

    private var subtitle: String {
        switch entry.kind {
        case .likedSongs: return entry.totalCount > 0 ? LPlural("n_song", entry.totalCount) : L("filter_playlists")
        case .playlist: return [L("ios_playlist"), entry.creator].compactMap { $0 }.joined(separator: " · ")
        case .album: return [L("ios_album"), entry.creator, showYear ? entry.year.map(String.init) : nil].compactMap { $0 }.joined(separator: " · ")
        case .artist: return L("ios_artist")
        case .folder: return L("ios_folder")
        }
    }

    var body: some View {
        HStack(spacing: 12) {
            if entry.kind == .likedSongs {
                ZStack {
                    LinearGradient(colors: [.purple, .blue], startPoint: .topLeading, endPoint: .bottomTrailing)
                    Image(systemName: "heart.fill").foregroundColor(.white)
                }
                .frame(width: 52, height: 52)
                .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
            } else {
                ArtworkView(url: entry.imageUrl, size: 52, circle: entry.kind == .artist,
                            placeholderSymbol: entry.kind == .artist ? "person.fill" : (entry.kind == .folder ? "folder.fill" : "music.note.list"))
            }
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 5) {
                    if entry.pinned || pinnedHere {
                        Image(systemName: "pin.fill").font(.caption2).foregroundColor(LibraryAccent.color())
                    }
                    Text(entry.kind == .likedSongs ? L("liked_songs") : entry.name).lineLimit(1)
                    if CrossCatalog.isMissing(entry.id) {
                        Text(L("ios_not_in_account"))
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundColor(.secondary)
                            .padding(.horizontal, 4)
                            .padding(.vertical, 1)
                            .background(Capsule().stroke(Color.secondary.opacity(0.4), lineWidth: 0.75))
                    }
                }
                Text(subtitle).font(.caption).foregroundColor(.secondary).lineLimit(1)
            }
        }
        .padding(.vertical, 2)
    }
}

/// Ячейка сетки библиотеки: обложка и название.
struct SpotifyLibraryEntryCell: View {
    let entry: SpotifyLibraryEntry
    var pinnedHere = false

    private var side: CGFloat { ((UIMetrics.width - 32 - 20) / 3).rounded(.down) }

    var body: some View {
        VStack(alignment: entry.kind == .artist ? .center : .leading, spacing: 4) {
            cover
                .overlay(pin, alignment: .topTrailing)
            Text(entry.kind == .likedSongs ? L("liked_songs") : entry.name).font(.caption.weight(.semibold)).lineLimit(1)
        }
        .frame(width: side)
    }

    @ViewBuilder private var cover: some View {
        if entry.kind == .likedSongs {
            ZStack {
                LinearGradient(colors: [.purple, .blue], startPoint: .topLeading, endPoint: .bottomTrailing)
                Image(systemName: "heart.fill").font(.title).foregroundColor(.white)
            }
            .frame(width: side, height: side)
            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
        } else {
            ArtworkView(url: entry.imageUrl, size: side, cornerRadius: 8, circle: entry.kind == .artist,
                        placeholderSymbol: entry.kind == .artist ? "person.fill" : (entry.kind == .folder ? "folder.fill" : "music.note.list"))
        }
    }

    @ViewBuilder private var pin: some View {
        if entry.pinned || pinnedHere {
            Image(systemName: "pin.fill").font(.caption2).foregroundColor(LibraryAccent.color())
                .padding(5).background(Circle().fill(Color.black.opacity(0.55))).padding(4)
        }
    }
}

struct SpotifyLibraryEntryDestination: View {
    let entry: SpotifyLibraryEntry
    /// Чья медиатека: у вкладки другого аккаунта «Любимые» открываются его плейлистом (`ym_liked`, `vk_liked`).
    var source: CatalogSource? = nil

    var body: some View {
        switch entry.kind {
        case .likedSongs where source != nil && source != MainAccount.shared.main:
            SpotifyPlaylistScreen(playlistId: entry.id, name: entry.name, imageUrl: entry.imageUrl)
        case .likedSongs where entry.uri == SpotifyLibraryEntry.appLikedUri: LocalTrackListScreen(kind: .liked)
        case .likedSongs: SpotifyLikedSongsScreen()
        case .playlist: SpotifyPlaylistScreen(playlistId: entry.id, name: entry.name, imageUrl: entry.imageUrl)
        case .album where entry.uri.hasPrefix(SpotifyLibraryEntry.appAlbumPrefix):
            LocalAlbumScreen(album: LocalAlbum(id: entry.id, title: entry.name, thumbnailUrl: entry.imageUrl, year: entry.year, songCount: entry.totalCount, artistNames: entry.creator ?? ""))
        case .album: SpotifyAlbumScreen(albumId: entry.id, name: entry.name)
        case .artist where entry.uri.hasPrefix(SpotifyLibraryEntry.appArtistPrefix):
            LocalArtistScreen(artist: LocalArtist(id: entry.id, name: entry.name, thumbnailUrl: entry.imageUrl, spotifyId: nil, songCount: 0))
        case .artist: SpotifyArtistScreen(artistId: entry.id, name: entry.name)
        case .folder: SpotifyFolderScreen(folderUri: entry.uri, name: entry.name)
        }
    }
}

/// Папка плейлистов Spotify (UI-043).
struct SpotifyFolderScreen: View {
    let folderUri: String
    let name: String

    @EnvironmentObject private var env: AppEnvironment
    @StateObject private var loader = Loader<[SpotifyLibraryEntry]>()

    var body: some View {
        List {
            ForEach(loader.value ?? []) { entry in
                NavigationLink(destination: SpotifyLibraryEntryDestination(entry: entry)) {
                    SpotifyLibraryEntryRow(entry: entry)
                }
            }
            if loader.value?.isEmpty == true && !loader.isLoading {
                Text(L("spotify_folder_empty"))
                    .foregroundColor(.secondary)
                    .frame(maxWidth: .infinity, alignment: .center)
                    .padding(24)
                    .listRowSeparatorHiddenCompat()
            }
            if case .failed(let message) = loader.state {
                LoadStatusRow(isLoading: false, error: message, retry: { load(force: true) })
            } else if loader.isLoading {
                LoadStatusRow(isLoading: true, error: nil, retry: {})
            }
            Color.clear.frame(height: 1).listRowBackground(Color.clear).miniPlayerInset()
        }
        .listStyle(PlainListStyle())
        .navigationTitle(name)
        .navigationBarTitleDisplayMode(.inline)
        .onAppear { load(force: false) }
    }

    private func load(force: Bool) {
        let api = env.spotify
        let uri = folderUri
        loader.load(force: force) { try await api.myLibraryAll(filter: "Playlists", folderUri: uri) }
    }
}
