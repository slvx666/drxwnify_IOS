import SwiftUI

/// Главная (HOME-001…010, как `ui/screens/HomeScreen.kt`): «Для тебя» сеткой с кубиком, новинки подписок,
/// «Альбомы, до которых не дошли руки», «Похожее в жанре», что слушают друзья, «Твои жанры», забытые лайки,
/// свои миксы Spotify, остальная лента Spotify, «Глубже в каталог», «Похоже на …» в самом конце.
/// Новичку — стартовые подборки с сайта обзоров.
struct HomeScreen: View {
    private var env: AppEnvironment { AppEnvironment.shared }

    var body: some View {
        let _ = RenderCount.hit("homeScreen")
        HomeContent(settings: env.prefs.settings, feed: HomeFeed.shared)
            .rootTitle(L("home")) { TopBarIcons(followsTogether: true) }
    }
}

/// Подписана только на свои данные (настройки, ленту, модель): не на `env`, плеер и друзей — их изменения
/// перерисовывали всю главную (0,2–0,5 с на iPhone 8, при подключении к релеям — сотню раз подряд).
private struct HomeContent: View {
    private var env: AppEnvironment { AppEnvironment.shared }
    private var player: PlayerController { env.player }
    @ObservedObject var settings: TypedStore
    @ObservedObject var feed: HomeFeed
    @StateObject private var model = HomeModel()
    @State private var openFriend: String?

    @EnvironmentObject private var downloads: DownloadManager
    private var data: HomeFeedData? { feed.feed }

    var body: some View {
        let _ = RenderCount.hit("home")
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 20) {
                sections
                if isEmpty { emptyState }
            }
            .padding(.vertical, 12)
            .miniPlayerInset()
        }
        .modifier(HomeRefresh { model.load(env, force: true) })
        .background(
            NavigationLink(destination: FriendScreen(pubkey: openFriend ?? ""),
                           isActive: Binding(get: { openFriend != nil }, set: { if !$0 { openFriend = nil } })) { EmptyView() }
        )
        .onAppear { model.load(env) }
        // Сменили основной аккаунт — главная собирается заново (Android 2.3.0 `HomeFeed.markStale`).
        .onReceive(MainAccount.shared.$revision.dropFirst()) { _ in model.load(env, force: true) }
        .onChange(of: settings.get(PK.spotifySpDc) ?? "") { _ in model.load(env, force: true) }
        // Восстановили копию (база заменена) — главная собирается заново, а не через 15 минут.
        .onReceive(env.database.$generation.dropFirst()) { _ in model.load(env, force: true) }
    }

    private var isEmpty: Bool {
        if model.newcomer { return model.starter?.isEmpty ?? true }
        return (model.forYou ?? []).isEmpty && model.spotifySections.isEmpty && model.newReleases.isEmpty &&
            (data?.similar ?? []).isEmpty && (data?.genreRows ?? []).isEmpty && (data?.unheardAlbums ?? []).isEmpty
    }

    @ViewBuilder private var emptyState: some View {
        let saved = downloads.downloadedTracks()
        if !saved.isEmpty {
            section(L("offline"), link: AnyView(LocalTrackListScreen(kind: .downloaded))) {
                ForEach(0..<min(saved.count, 5), id: \.self) { index in
                    TrackRow(track: saved[index], context: saved, index: index, queueTitle: L("offline"))
                        .padding(.horizontal, 16)
                }
            }
        }
        if model.loading {
            if saved.isEmpty {
                section(L("for_you")) {
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 3), spacing: 8) {
                        ForEach(0..<6, id: \.self) { _ in
                            RoundedRectangle(cornerRadius: 12).fill(Color.primary.opacity(0.09)).aspectRatio(1, contentMode: .fit)
                        }
                    }.padding(.horizontal, 16).accessibilityHidden(true)
                }
            }
            ProgressView(L("home_empty_loading")).frame(maxWidth: .infinity)
        } else {
            VStack(spacing: 10) {
                Text(L(saved.isEmpty ? "home_empty_title" : "ios_no_recommendations")).foregroundColor(.secondary)
                Button(L("retry")) { model.load(env, force: true) }.buttonStyle(.bordered)
            }.frame(maxWidth: .infinity).padding()
        }
    }

    @ViewBuilder private var sections: some View {
        if model.newcomer {
            if model.starter != nil, let grid = model.forYou, !grid.isEmpty {
                Text(L("starter_picks_note")).font(.caption).foregroundColor(.secondary).padding(.horizontal, 16)
                forYouSection(grid)
            }
            if let s = model.starter { starterSections(s) }
            FriendsListeningSection(friends: env.friends) { friendsSection($0) }
        } else {
            if MainAccount.shared.main == .YOUTUBE {
                section("YouTube Music", link: AnyView(YtmBrowseScreen(browseId: "FEmusic_explore"))) { EmptyView() }
            }
            if let grid = model.forYou, !grid.isEmpty { forYouSection(grid) }
            if !model.newReleases.isEmpty {
                section(L("home_new_releases"), link: AnyView(NewReleasesScreen())) { AlbumCardsRow(albums: model.newReleases, showAge: true) }
            }
            if let albums = data?.unheardAlbums, !albums.isEmpty {
                section(L("home_unheard_albums"), label: L("home_unheard_albums_label")) { AlbumCardsRow(albums: albums, showAge: false) }
            }
            ForEach(Array((data?.genreRows ?? []).enumerated()), id: \.offset) { _, row in
                section(L("home_more_in_genre", row.genre ?? ""), label: row.artist.isEmpty ? nil : L("home_more_in_genre_label", row.artist)) {
                    TrackCardsRow(tracks: row.tracks, title: row.genre ?? "")
                }
            }
            FriendsListeningSection(friends: env.friends) { friendsSection($0) }
            if let genres = data?.genres, !genres.isEmpty {
                section(L("home_your_genres"), label: L("home_your_genres_label")) { GenreTilesRow(genres: genres) }
            }
            if let tracks = data?.forgotten, !tracks.isEmpty {
                section(L("home_forgotten"), label: L("home_forgotten_label")) { TrackCardsRow(tracks: tracks, title: L("home_forgotten")) }
            }
            if !model.mixes.isEmpty {
                section(L("home_mixes")) { SpotifyItemsRow(items: model.mixes) }
            }
            ForEach(model.spotifySections) { s in
                section(s.title ?? "") { SpotifyItemsRow(items: s.items) }
            }
            if let tracks = data?.deepCuts, !tracks.isEmpty {
                section(L("home_deep_cuts"), label: L("home_deep_cuts_label")) { TrackCardsRow(tracks: tracks, title: L("home_deep_cuts")) }
            }
            ForEach(Array((data?.similar ?? []).enumerated()), id: \.offset) { _, row in
                section(L("home_more_like", row.artist), image: row.image, artistId: row.artistId) {
                    TrackCardsRow(tracks: row.tracks, title: L("home_more_like", row.artist))
                }
            }
            if Concerts.isEnabled {
                section(L("concerts_title"), label: L("concerts_label"), link: AnyView(ConcertsScreen())) {
                    ConcertsHomeBlock()
                }
            }
        }
    }

    // MARK: - Разделы

    private func forYouSection(_ grid: [SpotifyTrack]) -> some View {
        section(L("for_you")) {
            ForYouGrid(tracks: grid, starting: model.starting, play: { model.playFrom($0, env: env) }, dice: { model.dice(env) })
        }
    }

    @ViewBuilder private func starterSections(_ s: StarterPicks.Shown) -> some View {
        if !s.today.isEmpty {
            section(L("starter_today")) { AlbumCardsRow(albums: s.today, showAge: false) }
        }
        ForEach(Array(s.genreRows.enumerated()), id: \.offset) { _, row in
            section(L("home_more_in_genre", row.title)) { TrackCardsRow(tracks: row.tracks, title: row.title) }
        }
        ForEach(Array(s.artistRows.enumerated()), id: \.offset) { _, row in
            section(L("home_more_like", row.title)) { TrackCardsRow(tracks: row.tracks, title: row.title) }
        }
        if !s.artists.isEmpty {
            section(L("starter_artists")) { ArtistCirclesRow(artists: s.artists) }
        }
    }

    private func friendsSection(_ list: [FriendListening]) -> some View {
        section(L("home_friends_listening")) {
            FriendsListeningRow(entries: list, play: { e in player.play([e.track.track], title: e.name) }, open: { openFriend = $0.pubkey })
        }
    }

    /// Заголовок ряда как на Android: мелкая подпись сверху, крупный заголовок цветом акцента.
    /// `link` — полноэкранный экран за неброским шевроном «›» у заголовка (новинки на Android: `new_release`).
    private func section<Content: View>(_ title: String, label: String? = nil, image: String? = nil, artistId: String? = nil,
                                        link: AnyView? = nil,
                                        @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 10) {
                if AppTheme.current == .satanic { SatanicOrnament("header_decoration").frame(width: 22, height: 28) }
                if let artistId = artistId {
                    NavigationLink(destination: SpotifyArtistScreen(artistId: artistId, name: "")) {
                        ArtworkView(url: image, size: 36, circle: true, placeholderSymbol: "person.fill")
                    }
                }
                VStack(alignment: .leading, spacing: 2) {
                    if let label = label {
                        Text(label).font(.caption).foregroundColor(.secondary).lineLimit(2)
                    }
                    if let link = link {
                        NavigationLink(destination: link) {
                            HStack(spacing: 5) {
                                ThemeHeading(title: title)
                                Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundColor(.secondary)
                            }
                        }
                        .buttonStyle(PlainButtonStyle())
                    } else {
                        ThemeHeading(title: title)
                    }
                }
            }
            .padding(.horizontal, 16)
            content()
        }
    }
}

private struct ConcertsHomeBlock: View {
    @State private var concerts: [Concert] = []
    @State private var picks: [Concert] = []
    @State private var maxPrice: Int = Concerts.taste.maxPrice
    @State private var loading = true
    @State private var started = false

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(L("concerts_picks_label", maxPrice))
                .font(.caption).foregroundColor(.secondary).padding(.horizontal, 16)
            if !picks.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    LazyHStack(spacing: 12) {
                        ForEach(picks) { card($0) }
                    }
                    .padding(.horizontal, 16)
                }
            } else if loading {
                ProgressView().frame(maxWidth: .infinity, minHeight: 120)
            } else {
                Text(L(concerts.isEmpty ? "concerts_error" : "concerts_no_picks"))
                    .font(.subheadline).foregroundColor(.secondary).padding(.horizontal, 16)
            }
            NavigationLink(destination: ConcertsScreen()) {
                Label(L("concerts_open"), systemImage: "calendar")
                    .font(.subheadline.weight(.semibold))
                    .frame(maxWidth: .infinity, minHeight: 44)
                    .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Color.accentColor.opacity(0.16)))
            }
            .buttonStyle(PlainButtonStyle())
            .padding(.horizontal, 16)
        }
        .onAppear {
            refreshPicks()
            guard !started else { return }
            started = true
            Task {
                let list = await Concerts.shared.load()
                await MainActor.run {
                    concerts = list
                    loading = false
                    refreshPicks()
                }
            }
        }
    }

    private func refreshPicks() {
        let taste = Concerts.taste
        if maxPrice != taste.maxPrice { maxPrice = taste.maxPrice }
        let next = concerts.isEmpty ? [] : ConcertGenres.recommend(concerts, taste: taste.genres, maxPrice: taste.maxPrice)
        if next != picks { picks = next }
    }

    private func card(_ concert: Concert) -> some View {
        Button(action: { open(concert) }) {
            VStack(alignment: .leading, spacing: 0) {
                ArtworkView(url: concert.imageUrl, size: 220, cornerRadius: 0, placeholderSymbol: "calendar")
                    .frame(width: 220, height: 129)
                    .clipped()
                    .overlay(alignment: .topLeading) { dateBadge(concert.date).padding(8) }
                    .overlay(alignment: .bottomTrailing) {
                        if let price = concert.price {
                            Text(priceText(price))
                                .font(.caption.weight(.semibold)).foregroundColor(.white)
                                .padding(.horizontal, 8).padding(.vertical, 3)
                                .background(RoundedRectangle(cornerRadius: 8).fill(Color.black.opacity(0.65)))
                                .padding(8)
                        }
                    }
                VStack(alignment: .leading, spacing: 4) {
                    Text(concert.title).font(.subheadline.weight(.semibold)).foregroundColor(.primary)
                        .lineLimit(2).frame(minHeight: 40, alignment: .leading)
                    Text("\(time(concert)) · \(concert.venue)")
                        .font(.caption).foregroundColor(.secondary).lineLimit(1)
                    if !concert.families.isEmpty {
                        Text(concert.families.sorted().prefix(2).joined(separator: " · "))
                            .font(.caption2).foregroundColor(.accentColor).lineLimit(1)
                    }
                }
                .padding(12)
            }
            .frame(width: 220, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(Color.secondary.opacity(0.14)))
            .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        }
        .buttonStyle(PlainButtonStyle())
    }

    private func open(_ concert: Concert) {
        guard let url = URL(string: concert.url) else { return }
        UIApplication.shared.open(url)
    }

    private func dateBadge(_ date: Date) -> some View {
        VStack(spacing: 0) {
            Text(Self.dayFormatter.string(from: date)).font(.headline.weight(.bold)).foregroundColor(.white)
            Text(Self.monthFormatter.string(from: date).uppercased().trimmingCharacters(in: CharacterSet(charactersIn: ".")))
                .font(.caption2).foregroundColor(.white.opacity(0.85))
        }
        .padding(.horizontal, 9).padding(.vertical, 4)
        .background(RoundedRectangle(cornerRadius: 10).fill(Color.black.opacity(0.65)))
    }

    private func priceText(_ price: Int) -> String {
        price == 0 ? L("ios_concerts_free") : L("ios_concerts_from") + " \(price) ₽"
    }

    private func time(_ concert: Concert) -> String {
        concert.timeKnown ? Self.timeFormatter.string(from: concert.date) : L("concerts_time_unknown")
    }

    private static let dayFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateFormat = "d"
        formatter.timeZone = TimeZone(identifier: "Europe/Moscow")
        return formatter
    }()

    private static let monthFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: AppLanguage.current)
        formatter.dateFormat = "MMM"
        formatter.timeZone = TimeZone(identifier: "Europe/Moscow")
        return formatter
    }()

    private static let timeFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateFormat = "HH:mm"
        formatter.timeZone = TimeZone(identifier: "Europe/Moscow")
        return formatter
    }()
}

private struct HomeRefresh: ViewModifier {
    let action: () -> Void
    func body(content: Content) -> some View {
        content.refreshable { action() }
    }
}

/// Ширина карточки ряда (136 pt на Android, меньше на узком экране).
private var cardWidth: CGFloat { UIMetrics.scaled(136) }

private func cover(_ t: SpotifyTrack) -> String? { t.album?.images.best(minWidth: 300) }

/// «Для тебя»: страницы 3×3, на первой девятая клетка — кубик (свежее радио). Тап по обложке — радио с неё.
struct ForYouGrid: View {
    let tracks: [SpotifyTrack]
    let starting: Bool
    let play: (SpotifyTrack) -> Void
    let dice: () -> Void
    @State private var page = 0

    private enum Cell: Hashable { case track(SpotifyTrack), dice }

    private static let spacing: CGFloat = 8

    private func makePages() -> [[Cell]] {
        var cells: [Cell] = tracks.prefix(ForYouRecommender.target).map { .track($0) }
        if AppEnvironment.shared.prefs.settings.get(PK.showPlayRandomButton) ?? true {
            cells.insert(.dice, at: min(8, cells.count))
        }
        return stride(from: 0, to: cells.count, by: 9).map { Array(cells[$0..<min(cells.count, $0 + 9)]) }
    }

    var body: some View {
        let pages = makePages()
        let side = UIMetrics.width - 32
        let cell = ((side - Self.spacing * 2) / 3).rounded(.down)
        let rows = pages.first.map { ($0.count + 2) / 3 } ?? 1
        let height = cell * CGFloat(rows) + Self.spacing * CGFloat(rows - 1)
        return VStack(spacing: 6) {
            TabView(selection: $page) {
                ForEach(Array(pages.enumerated()), id: \.offset) { i, cells in
                    grid(cells, cell: cell)
                        .frame(width: side, height: height, alignment: .topLeading)
                        .tag(i)
                }
            }
            .tabViewStyle(PageTabViewStyle(indexDisplayMode: .never))
            .frame(height: height)
            if pages.count > 1 {
                HStack(spacing: 6) {
                    ForEach(0..<pages.count, id: \.self) { i in
                        Circle().fill(i == page ? Color.accentColor : Color.secondary.opacity(0.4)).frame(width: 6, height: 6)
                    }
                }
                .frame(maxWidth: .infinity)
            }
        }
        .padding(.horizontal, 16)
    }

    private func grid(_ cells: [Cell], cell: CGFloat) -> some View {
        VStack(alignment: .leading, spacing: Self.spacing) {
            ForEach(0..<((cells.count + 2) / 3), id: \.self) { r in
                HStack(spacing: Self.spacing) {
                    ForEach(Array(cells[(r * 3)..<min(cells.count, r * 3 + 3)].enumerated()), id: \.offset) { _, c in
                        view(c, cell: cell)
                    }
                }
            }
        }
    }

    @ViewBuilder private func view(_ c: Cell, cell: CGFloat) -> some View {
        switch c {
        case .track(let t):
            ArtworkView(url: cover(t), size: cell, cornerRadius: 6)
                .overlay(NowPlayingBorder(trackId: t.id, cornerRadius: 6))
                .contentShape(Rectangle())
                .onTapGesture { play(t) }
                .trackContextMenu(Track(t))
        case .dice:
            Button(action: dice) {
                ZStack {
                    RoundedRectangle(cornerRadius: 6).fill(Color.accentColor.opacity(0.3))
                    if starting {
                        ProgressView()
                    } else {
                        Image(systemName: "die.face.5.fill").font(.system(size: cell * 0.42)).foregroundColor(.accentColor)
                    }
                }
                .frame(width: cell, height: cell)
            }
            .buttonStyle(PlainButtonStyle())
        }
    }
}

/// Подписка только на `NowPlayingID` у рамки одной ячейки, чтобы смена трека не перестраивала всю сетку/ряды.
private struct NowPlayingBorder: View {
    let trackId: String
    var cornerRadius: CGFloat = 6
    @ObservedObject private var playing = NowPlayingID.shared

    var body: some View {
        if playing.catalogId == trackId {
            RoundedRectangle(cornerRadius: cornerRadius).stroke(Color.accentColor, lineWidth: 3)
        } else {
            EmptyView()
        }
    }
}

private struct TrackCardTitle: View {
    let trackId: String
    let name: String
    @ObservedObject private var playing = NowPlayingID.shared

    var body: some View {
        Text(name).font(.footnote.weight(.semibold)).lineLimit(1)
            .foregroundColor(playing.catalogId == trackId ? .accentColor : .primary)
    }
}

/// Ряд обложек треков: тап играет ряд с этого трека, долгое нажатие — меню трека.
struct TrackCardsRow: View {
    let tracks: [SpotifyTrack]
    var title: String?
    private var env: AppEnvironment { AppEnvironment.shared }
    private var player: PlayerController { env.player }

    private var shown: [(offset: Int, element: SpotifyTrack)] {
        var seen = Set<String>()
        return tracks.enumerated().filter { seen.insert($0.element.id).inserted }
    }

    var body: some View {
        let width = cardWidth
        ScrollView(.horizontal, showsIndicators: false) {
            LazyHStack(alignment: .top, spacing: 12) {
                ForEach(shown, id: \.element.id) { item in
                    card(item.element, index: item.offset, width: width)
                }
            }
            .padding(.horizontal, 16)
        }
    }

    private func card(_ t: SpotifyTrack, index: Int, width: CGFloat) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            ArtworkView(url: cover(t), size: width, cornerRadius: 8)
            TrackCardTitle(trackId: t.id, name: t.name)
            Text(t.artistNames).font(.caption2).foregroundColor(.secondary).lineLimit(1)
        }
        .frame(width: width, alignment: .leading)
        .contentShape(Rectangle())
        .onTapGesture { player.play(tracks.map { Track($0) }, startIndex: index, title: title, origin: .list) }
        .trackContextMenu(Track(t))
    }
}

/// Ряд альбомов: обложка, название, тип и артист; у новинок — плашка «сегодня / вчера / N дн. назад».
struct AlbumCardsRow: View {
    @Namespace private var zoomNamespace
    let albums: [SpotifyAlbum]
    var showAge = true

    private var shown: [SpotifyAlbum] {
        var seen = Set<String>()
        return albums.filter { seen.insert($0.id).inserted }
    }

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            LazyHStack(alignment: .top, spacing: 12) {
                ForEach(shown) { album in
                    NavigationLink {
                        SpotifyAlbumScreen(albumId: album.id, name: album.name)
                            .adaptiveZoomDestination(sourceID: album.id, in: zoomNamespace)
                    } label: {
                        VStack(alignment: .leading, spacing: 3) {
                            ArtworkView(url: album.images.best(minWidth: 300), size: cardWidth, cornerRadius: 8)
                                .overlay(ageBadge(album), alignment: .topLeading)
                            Text(album.name).font(.footnote.weight(.semibold)).lineLimit(1)
                            Text(subtitle(album)).font(.caption2).foregroundColor(.secondary).lineLimit(1)
                        }
                        .frame(width: cardWidth, alignment: .leading)
                        .adaptiveZoomSource(album.id, in: zoomNamespace)
                    }
                    .buttonStyle(PlainButtonStyle())
                }
            }
            .padding(.horizontal, 16)
        }
    }

    @ViewBuilder private func ageBadge(_ album: SpotifyAlbum) -> some View {
        if showAge, let ago = Self.releasedAgo(album.releaseDate) {
            Text(ago).font(.caption2.weight(.semibold)).foregroundColor(Color(.systemBackground))
                .padding(.horizontal, 7).padding(.vertical, 2)
                .background(Capsule().fill(Color.accentColor))
                .padding(6)
        }
    }

    private func subtitle(_ a: SpotifyAlbum) -> String {
        var parts = [Self.releaseType(a)]
        if !showAge, let y = a.year, y.count == 4 { parts.append(y) }
        if !a.artistNames.isEmpty { parts.append(a.artistNames) }
        return parts.joined(separator: " · ")
    }

    static func releaseType(_ a: SpotifyAlbum) -> String {
        let type = (a.albumType ?? "").lowercased()
        if type == "single" { return L((4...7).contains(a.totalTracks) ? "home_type_ep" : "home_type_single") }
        if type == "ep" { return L("home_type_ep") }
        return L("home_type_album")
    }

    private static let releaseDateFormatter: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd"
        f.locale = Locale(identifier: "en_US_POSIX")
        return f
    }()

    static func releasedAgo(_ date: String?) -> String? {
        guard let raw = date, raw.count >= 10 else { return nil }
        guard let day = releaseDateFormatter.date(from: String(raw.prefix(10))) else { return nil }
        let cal = Calendar.current
        let days = max(0, cal.dateComponents([.day], from: cal.startOfDay(for: day), to: cal.startOfDay(for: Date())).day ?? 0)
        if days == 0 { return L("home_today") }
        if days == 1 { return L("home_yesterday") }
        if days < 14 { return L("home_days_ago", days) }
        if days < 60 { return L("home_weeks_ago", days / 7) }
        return L("home_months_ago", days / 30)
    }
}

/// Плитки жанров; каждая открывает жанровый плейлист (HOME-010).
struct GenreTilesRow: View {
    let genres: [String]

    private var shown: [String] {
        var seen = Set<String>()
        return genres.filter { seen.insert($0).inserted }
    }

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            LazyHStack(spacing: 10) {
                ForEach(shown, id: \.self) { g in
                    NavigationLink(destination: GenreScreen(genre: g)) { tile(g) }
                        .buttonStyle(PlainButtonStyle())
                }
            }
            .padding(.horizontal, 16)
        }
    }

    private func tile(_ g: String) -> some View {
        let color = Self.color(g)
        return ZStack(alignment: .bottomLeading) {
            LinearGradient(gradient: Gradient(colors: [color, color.opacity(0.45)]), startPoint: .topLeading, endPoint: .bottomTrailing)
            Text(g).font(.headline).foregroundColor(.white).lineLimit(2).padding(12)
        }
        .frame(width: UIMetrics.scaled(150), height: UIMetrics.scaled(88))
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
    }

    /// Цвет жанра: оттенок из имени семьи жанра.
    static func color(_ genre: String) -> Color {
        var h: UInt64 = 5381
        for b in Genres.family(genre).lowercased().utf8 { h = (h &* 33) &+ UInt64(b) }
        let hue: Double = Double(h % 360) / 360
        return Color(hue: hue, saturation: 0.55, brightness: 0.62)
    }
}

/// Ряд миксов и разделов ленты Spotify.
struct SpotifyItemsRow: View {
    let items: [SpotifyHomeItem]

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            LazyHStack(alignment: .top, spacing: 12) {
                ForEach(items) { item in
                    NavigationLink(destination: destination(item)) { card(item) }
                        .buttonStyle(PlainButtonStyle())
                }
            }
            .padding(.horizontal, 16)
        }
    }

    private func card(_ item: SpotifyHomeItem) -> some View {
        let artist = item.kind == .artist
        return VStack(alignment: artist ? .center : .leading, spacing: 3) {
            ArtworkView(url: item.imageUrl, size: cardWidth, cornerRadius: 8, circle: artist,
                        placeholderSymbol: artist ? "person.fill" : "music.note.list")
            Text(item.name).font(.footnote.weight(.semibold)).lineLimit(1)
            if let sub = item.subtitle, !sub.isEmpty, !artist {
                Text(sub).font(.caption2).foregroundColor(.secondary).lineLimit(2)
            }
        }
        .frame(width: cardWidth, alignment: artist ? .center : .leading)
    }

    @ViewBuilder private func destination(_ item: SpotifyHomeItem) -> some View {
        switch item.kind {
        case .playlist: SpotifyPlaylistScreen(playlistId: item.id, name: item.name, imageUrl: item.imageUrl)
        case .album: SpotifyAlbumScreen(albumId: item.id, name: item.name)
        case .artist: SpotifyArtistScreen(artistId: item.id, name: item.name)
        }
    }
}

/// Круглые фото артистов (главная новичка).
struct ArtistCirclesRow: View {
    let artists: [SpotifyArtist]

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            LazyHStack(alignment: .top, spacing: 12) {
                ForEach(artists) { a in
                    NavigationLink(destination: SpotifyArtistScreen(artistId: a.id, name: a.name)) {
                        VStack(spacing: 4) {
                            ArtworkView(url: a.images.best(minWidth: 300), size: UIMetrics.scaled(110), circle: true, placeholderSymbol: "person.fill")
                            Text(a.name).font(.footnote.weight(.semibold)).lineLimit(1)
                        }
                        .frame(width: UIMetrics.scaled(110))
                    }
                    .buttonStyle(PlainButtonStyle())
                }
            }
            .padding(.horizontal, 16)
        }
    }
}

/// Треки друзей: тап играет трек, долгое нажатие открывает друга.
struct FriendsListeningRow: View {
    let entries: [FriendListening]
    let play: (FriendListening) -> Void
    let open: (FriendListening) -> Void

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            LazyHStack(alignment: .top, spacing: 12) {
                ForEach(entries) { e in card(e) }
            }
            .padding(.horizontal, 16)
        }
    }

    private func card(_ e: FriendListening) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            ArtworkView(url: e.track.cover, size: cardWidth, cornerRadius: 8)
                .overlay(FriendAvatar(name: e.name, avatar: e.avatar, size: 30)
                            .padding(2).background(Circle().fill(Color(.systemBackground))).padding(6), alignment: .bottomLeading)
                .overlay(e.now ? Circle().fill(Color.green).frame(width: 10, height: 10).padding(8) : nil, alignment: .topTrailing)
            Text(e.track.title).font(.footnote.weight(.semibold)).lineLimit(1)
            Text(e.name + " · " + when(e)).font(.caption2).foregroundColor(.secondary).lineLimit(1)
        }
        .frame(width: cardWidth, alignment: .leading)
        .contentShape(Rectangle())
        .onTapGesture { play(e) }
        .onLongPressGesture { open(e) }
    }

    private func when(_ e: FriendListening) -> String {
        if e.now { return L("home_friend_now") }
        let minutes = max(1, Int((FriendsHub.nowMs() - e.at) / 60_000))
        if minutes < 60 { return L("home_minutes_ago", minutes) }
        if minutes < 48 * 60 { return L("home_hours_ago", minutes / 60) }
        return L("home_days_ago", minutes / (24 * 60))
    }
}

/// «Друзья слушают»: подписан на друзей сам, чтобы их события не перерисовывали всю главную.
private struct FriendsListeningSection<Content: View>: View {
    @ObservedObject var friends: FriendsHub
    let content: ([FriendListening]) -> Content

    var body: some View {
        let list = FriendListening.list(friends)
        if !list.isEmpty { content(list) }
    }
}
