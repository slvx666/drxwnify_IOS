import SwiftUI

enum AppTab: Hashable {
    case home, search, library
}

/// Корень: 3 вкладки, как на Android (UI-001): Главная, Поиск, Библиотека; «Вместе» — значок в шапке.
/// Мини-плеер над навигацией (UI-051).
struct RootView: View {
    /// Вкладка при запуске (`defaultOpenTab`, SET-029).
    @State private var tab: AppTab = {
        switch UserDefaults(suiteName: "ds.settings")?.string(forKey: "defaultOpenTab") {
        case "EXPLORE", "SEARCH": return .search
        case "LIBRARY": return .library
        default: return .home
        }
    }()
    @State private var showPlayer = false
    @EnvironmentObject private var env: AppEnvironment
    /// Плеер без подписки: корень не должен перерисовываться (а с ним всё приложение) на каждое изменение плеера.
    private var player: PlayerController { env.player }
    @ObservedObject private var suggestions = Suggestions.shared
    @State private var monthStory: Story?
    @State private var accountSetup: CatalogSource?

    /// Итоги прошлого месяца — один раз, при первом открытии в новом месяце (через 4 с), если в нём были прослушивания.
    private func offerMonthReview() {
        let cal = Calendar.current
        let c = cal.dateComponents([.year, .month], from: Date())
        let key = "month_review_offered_\(c.year ?? 0)_\(c.month ?? 0)"
        guard !UserDefaults.standard.bool(forKey: key), let last = cal.date(byAdding: .month, value: -1, to: Date()) else { return }
        UserDefaults.standard.set(true, forKey: key)
        let lib = env.library
        DispatchQueue.main.asyncAfter(deadline: .now() + 4) {
            Task {
                let s = await StoryBuilder.month(last, library: lib)
                await MainActor.run { monthStory = s }
            }
        }
    }

    var body: some View {
        let _ = RenderCount.hit("root")
        content
            .onAppear {
                runDebugScreen()
                offerMonthReview()
            }
            .storyCover($monthStory)
            .background(EmptyView().sheet(isPresented: Binding(get: { env.debugSheet != nil }, set: { if !$0 { env.debugSheet = nil } })) {
                AdaptiveNavigation { debugSheetContent }
                    .environmentObject(env).environmentObject(player).environmentObject(env.likes)
                    .environmentObject(env.downloads).environmentObject(env.friends).environmentObject(env.chats)
                    .modifier(GlobalSheets(level: 1))
                    .modifier(ThemedRoot())
            })
            .onReceive(env.homeRequest) { _ in
                showPlayer = false
                tab = .home
            }
            .onOpenURL { url in
                if env.friends.openInvite(url) { tab = .home; env.showTogether = true; return }
                if let t = AppLinks.parse(url) { env.linkTarget = t }
            }
            .alert(isPresented: Binding(get: { env.friends.invite != nil }, set: { if !$0 { env.friends.invite = nil } })) {
                let name = env.friends.invite?.name ?? ""
                return Alert(title: Text(L("ios_invite_title")),
                             message: Text(L("ios_invite_message", name.isEmpty ? String((env.friends.invite?.pubkey ?? "").prefix(8)) : name)),
                             primaryButton: .default(Text(L("ios_friends_add"))) { env.friends.answerInvite(accept: true) },
                             secondaryButton: .cancel(Text(L("cancel"))) { env.friends.answerInvite(accept: false) })
            }
            .background(EmptyView().sheet(item: $env.linkTarget) { target in
                AdaptiveNavigation {
                    if target.kind == .artist {
                        LinkTargetScreen(target: target, onClose: { env.linkTarget = nil })
                    } else {
                        LinkTargetScreen(target: target, onClose: { env.linkTarget = nil })
                            .navigationBarItems(leading: Button(L("close")) { env.linkTarget = nil })
                    }
                }
                .environmentObject(env)
                .environmentObject(player)
                .environmentObject(env.likes)
                .environmentObject(env.downloads)
                .environmentObject(env.friends)
                .environmentObject(env.chats)
                .modifier(GlobalSheets(level: 1))
                    .modifier(ThemedRoot())
            })
            // Отладочное меню трека и «в плейлист» — с корня, пока поверх не открыт другой лист.
            .modifier(GlobalSheets(level: 0))
            .background(EmptyView().sheet(item: Binding(get: { suggestions.replies.first }, set: { _ in })) { reply in
                SuggestionReplySheet(reply: reply)
                    .modifier(ThemedRoot())
            })
            .onReceive(NotificationCenter.default.publisher(for: .accountLinked)) { notification in
                guard let source = notification.object as? CatalogSource else { return }
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) { accountSetup = source }
            }
            .background(EmptyView().sheet(item: $accountSetup) { source in
                AdaptiveNavigation { AccountSetupScreen(source: source) }
                    .environmentObject(env).environmentObject(player).environmentObject(env.likes)
                    .environmentObject(env.downloads).environmentObject(env.friends).environmentObject(env.chats)
                    .modifier(GlobalSheets(level: 1))
                    .modifier(ThemedRoot())
            })
            .fullScreenCover(isPresented: $showPlayer) {
                PlayerScreen()
                    .environmentObject(env)
                    .environmentObject(player)
                    .environmentObject(env.likes)
                    .environmentObject(env.downloads)
                    .environmentObject(env.friends)
                    .environmentObject(env.chats)
                    .modifier(ThemedRoot())
            }
    }

    @ViewBuilder private var content: some View {
        #if compiler(>=6.2)
        if #available(iOS 26.0, *) {
            tabs
                .adaptiveTabBarMinimize()
                .tabViewBottomAccessory {
                    AccessoryMiniPlayer(showPlayer: $showPlayer)
                }
        } else {
            classicContent
        }
        #else
        classicContent
        #endif
    }

    private var classicContent: some View { tabs }

    /// `DRX_SCREEN`: `home|search|library`, `search:<запрос>`, `library:<фильтр>`, `player`, `queue`,
    /// `track:<id>`, `album:<id>`, `localalbum:<id|first>`, `artist:<id>`, `discography:<id>`, `playlist:<id>`, `settings`, `integrations`, `together`, `stats`, `history`,
    /// `recognition`, `recognitionhistory`, `cache`, `localfiles`, `import`, `soundcloudimport`, `alarm`, `youtube`, `sponsorblock`, `sources`, `spectrum`,
    /// `friendlikes:<pubkey>`, `podcasts`, `podcast:<id>`.
    private func runDebugScreen() {
        #if DEBUG
        DebugSnapshot.startIfRequested()
        #endif
        guard let full = ProcessInfo.processInfo.environment["DRX_SCREEN"], !full.isEmpty else { return }
        // Шаги через «+», каждый следующий через 3 с: `album:<id>+menu` — открыть альбом, потом меню трека (как «⋮»).
        // `player+resume+pause+sources` запускает текущий трек и открывает журнал его воспроизведения без нажатий.
        let steps = full.split(separator: "+").map(String.init)
        for (i, step) in steps.enumerated() {
            DispatchQueue.main.asyncAfter(deadline: .now() + 3 + 3 * Double(i)) { runDebugStep(step) }
        }
    }

    private func runDebugStep(_ raw: String) {
        let parts = raw.split(separator: ":", maxSplits: 1).map(String.init)
        guard let key = parts.first else { return }
        let arg = parts.count > 1 ? parts[1] : ""
        do {
            switch key {
            case "home": tab = .home
            case "search":
                tab = .search
                if !arg.isEmpty { env.debugSearch = arg }
            case "library":
                tab = .library
                if !arg.isEmpty { env.debugLibraryFilter = arg }
            case "player": showPlayer = true
            case "resume": player.resume()
            case "pause": player.pause()
            case "next": player.skipNext()
            case "prev": player.skipPrevious()
            case "like":
                if let current = player.current { env.likes.toggle(current) }
            case "theme":
                let tparts = arg.split(separator: ":").map(String.init)
                if let preset = tparts.first, let theme = AppTheme(rawValue: preset) {
                    env.setTheme(theme)
                }
                if tparts.count > 1 {
                    env.setThemeMode(tparts[1])
                }
            case "slider":
                env.prefs.settings.set(PK.sliderStyle, arg.isEmpty ? "DEFAULT" : arg)
            case "lyricsanim":
                env.prefs.settings.set(PK.lyricsAnimationStyle, arg.isEmpty ? "FADE" : arg)
            case "crossfade":
                let on = arg != "0" && arg != "off"
                env.prefs.settings.set(PK.crossfadeEnabled, on)
                if let secs = Float(arg), secs >= 1 { env.prefs.settings.set(PK.crossfadeDurationFloat, secs) }
            case "devchat":
                if env.friends.profile == nil {
                    env.friends.createProfile(name: "iOS QA Test")
                }
                env.debugSheet = "devchat"
            case "senddev":
                if env.friends.profile == nil {
                    env.friends.createProfile(name: "iOS QA Test")
                }
                let text = arg.isEmpty ? "[QA TEST iOS 26.5] Проверка чата, доставки и темы Satanic." : arg
                env.debugSheet = "devchat"
                DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) {
                    env.chats.send(FriendsHub.developerPubkey, text: text)
                }
            case "track": env.linkTarget = AppLinks.Target(kind: .track, id: arg, title: nil, by: nil)
            case "album": env.linkTarget = AppLinks.Target(kind: .album, id: arg, title: nil, by: nil)
            case "artist": env.linkTarget = AppLinks.Target(kind: .artist, id: arg, title: nil, by: nil)
            case "playlist": env.linkTarget = AppLinks.Target(kind: .playlist, id: arg, title: nil, by: nil)
            case "localalbum": env.debugSheet = raw
            #if DEBUG
            case "menu":
                env.trackMenu = TrackMenuRequest(track: player.current ?? Track(
                    id: "mfb:debug", catalogId: nil, title: "Debug track", artists: [Track.Artist(id: nil, name: "Debug")],
                    albumId: nil, albumName: nil, durationMs: 180_000, artworkUrl: nil))
            #endif
            case "friendlikes", "podcast": env.debugSheet = raw
            case "discography": env.debugSheet = raw
            case "collab": env.debugSheet = raw
            case "close": env.linkTarget = nil; env.debugSheet = nil; showPlayer = false
            default: env.debugSheet = key
            }
        }
    }

    @ViewBuilder private var debugSheetContent: some View {
        switch env.debugSheet ?? "" {
        case "settings": SettingsScreen()
        case "appearance": AppearanceSettingsScreen(settings: env.prefs.settings)
        case "donate": DonateScreen()
        case "integrations": IntegrationsScreen(settings: env.prefs.settings)
        case "together": TogetherScreen()
        case "queue": QueueScreen()
        case "stats": StatsScreen()
        case "newreleases": NewReleasesScreen()
        case "explore": YtmBrowseScreen(browseId: "FEmusic_explore")
        case "moods": YtmBrowseScreen(browseId: "FEmusic_moods_and_genres", title: L("mood_and_genres"))
        case "history": HistoryScreen()
        case "concerts": ConcertsScreen()
        case "recognition": RecognitionScreen()
        case "recognitionhistory": RecognitionHistorySheet()
        case "cache": CachePlaylistScreen()
        case "localfiles": LocalFilesScreen()
        case "import": ImportPlaylistScreen()
        case "soundcloudimport": SoundCloudImportScreen()
        case "alarm": AlarmSettingsScreen()
        case "youtube": YouTubeLoginScreen()
        case "spotifypreload": SpotifyPreloadScreen()
        case "podcasts": List { LibraryPodcastsScreen() }.listStyle(PlainListStyle())
        case "accountsetup": AccountSetupScreen(source: .SPOTIFY)
        case "pushlocal": PushLocalPlaylistsScreen()
        case "listentogethersettings": ListenTogetherSettingsScreen(settings: env.prefs.settings)
        case "sponsorblock": SponsorBlockSettingsScreen(settings: env.prefs.settings)
        case "sources": MusicSourcesScreen()
        case "backup": BackupScreen()
        case "equalizer": EqualizerSheet().environmentObject(player)
        case "playersettings": PlayerSettingsScreen(settings: env.prefs.settings)
        case "contentsettings": ContentSettingsScreen(settings: env.prefs.settings)
        case "storage": StorageSettingsScreen()
        case "about": AboutScreen()
        case "changelog": ChangelogScreen()
        case "ai": AiSettingsScreen(settings: env.prefs.settings)
        case "proxy": ProxySettingsScreen(settings: env.prefs.settings)
        case "devchat": ChatScreen(peer: FriendsHub.developerPubkey)
        case "vkexclusions":
            if let choices = env.spotify.vkCatalog?.choices {
                VkExclusionsScreen(choices: choices)
            } else {
                Text(L("vk_exclusions_empty"))
            }
        case "spectrum": SpectrumSheet(track: player.current ?? Track(
            id: "mfb:debug", catalogId: nil, title: "Debug track", artists: [Track.Artist(id: nil, name: "Debug")],
            albumId: nil, albumName: nil, durationMs: 180_000, artworkUrl: nil))
        case let route where route.hasPrefix("podcast:"):
            OnlinePodcastScreen(podcastId: String(route.dropFirst("podcast:".count)))
        case let route where route.hasPrefix("discography:"):
            let id = String(route.dropFirst("discography:".count))
            ArtistDiscographyScreen(artistId: id, name: "")
        case let route where route.hasPrefix("collab:"):
            let parts = route.dropFirst("collab:".count).split(separator: ":", maxSplits: 1).map(String.init)
            if parts.count == 2 { CollabPlaylistScreen(owner: parts[0], playlistId: parts[1]) }
        case let route where route.hasPrefix("localalbum:"):
            let id = String(route.dropFirst("localalbum:".count))
            let albums = env.library.albums()
            if let album = id == "first" ? albums.first : albums.first(where: { $0.id == id }) {
                LocalAlbumScreen(album: album)
            } else {
                Text(L("no_results_found"))
            }
        case let route where route.hasPrefix("friendlikes:"):
            FriendLikesScreen(pubkey: String(route.dropFirst("friendlikes:".count)))
        default: Text(env.debugSheet ?? "")
        }
    }

    @ViewBuilder private var tabs: some View {
        #if compiler(>=6.2)
        if #available(iOS 26.0, *) {
            TabView(selection: $tab) {
                Tab(value: AppTab.home) {
                    tabPage(HomeScreen().barsOnSwipe(), route: .home)
                } label: { tabLabel(.home) }
                Tab(L("search"), systemImage: "magnifyingglass", value: AppTab.search, role: .search) {
                    tabPage(SearchScreen())
                }
                Tab(value: AppTab.library) {
                    tabPage(LibraryScreen().barsOnSwipe(), route: .library)
                } label: { tabLabel(.library) }
            }
        } else {
            classicTabs
        }
        #else
        classicTabs
        #endif
    }

    private func tabLabel(_ id: AppTab) -> some View {
        let home = id == .home
        let theme = AppTheme.current
        return Label {
            Text(L(home ? "home" : "filter_library"))
        } icon: {
            if let icon = theme.tabIcon(home: home, selected: tab == id) {
                Image(icon).renderingMode(.template)
            } else {
                Image(systemName: home ? "house.fill" : "music.note.list")
            }
        }
    }

    private var classicTabs: some View {
        TabView(selection: $tab) {
            tabPage(HomeScreen().barsOnSwipe(), route: .home)
                .tabItem { tabLabel(.home) }
                .tag(AppTab.home)
            tabPage(SearchScreen())
                .tabItem { Label(L("search"), systemImage: "magnifyingglass") }
                .tag(AppTab.search)
            tabPage(LibraryScreen().barsOnSwipe(), route: .library)
                .tabItem { tabLabel(.library) }
                .tag(AppTab.library)
        }
    }

    private func tabPage<Content: View>(_ content: Content, route: ThemeRoute = .home) -> some View {
        // Фон экрана — цвет темы: иначе под строкой поиска, фишками и т. п. просвечивает системный чёрный.
        AdaptiveNavigation { content.background(ThemeBackdrop(route)) }
            .safeAreaInset(edge: .bottom) {
                if !AdaptiveOS.isLiquidGlass { ClassicMiniPlayer(showPlayer: $showPlayer) }
            }
    }
}

/// Отступ под мини-плеер задаётся один раз у навигации каждой вкладки через `safeAreaInset`.
struct MiniPlayerInset: ViewModifier {
    func body(content: Content) -> some View { content }
}

/// Списки получают безопасную область от корня; дополнительный отступ здесь не нужен.
struct ListMiniPlayerSpace: ViewModifier {
    func body(content: Content) -> some View { content }
}

extension View {
    func listMiniPlayerSpace() -> some View { modifier(ListMiniPlayerSpace()) }
    func miniPlayerInset() -> some View { modifier(MiniPlayerInset()) }
    /// Прячет системную панель вкладок в полноэкранном чате.
    func hidesTabChrome() -> some View { modifier(HidesTabChrome()) }

    /// Системная шапка корня вкладки прячется при прокрутке.
    func barsOnSwipe() -> some View { background(BarsOnSwipe()) }
}

struct HidesTabChrome: ViewModifier {
    func body(content: Content) -> some View {
        if #available(iOS 16.0, *) {
            content.toolbar(.hidden, for: .tabBar)
        } else {
            content.background(TabBarHider())
        }
    }
}

/// Верхняя панель (история, «Вместе», интеграции, настройки) уходит при прокрутке вниз и возвращается
/// при прокрутке вверх, как на Android; только на корне вкладки — на вложенных экранах шапка стоит.
private struct BarsOnSwipe: UIViewControllerRepresentable {
    var enabled = true

    final class Controller: UIViewController {
        var enabled = true
        override func viewWillAppear(_ animated: Bool) {
            super.viewWillAppear(animated)
            navigationController?.hidesBarsOnSwipe = enabled
        }
        override func viewWillDisappear(_ animated: Bool) {
            super.viewWillDisappear(animated)
            navigationController?.hidesBarsOnSwipe = false
        }
    }
    func makeUIViewController(context: Context) -> Controller {
        let c = Controller()
        c.enabled = enabled
        return c
    }
    func updateUIViewController(_ controller: Controller, context: Context) { controller.enabled = enabled }
}

#if compiler(>=6.2)
@available(iOS 26.0, *)
private struct AccessoryMiniPlayer: View {
    @Binding var showPlayer: Bool
    @Environment(\.tabViewBottomAccessoryPlacement) private var placement

    var body: some View {
        MiniPlayerView(style: .accessory, showPlayer: $showPlayer, accessoryExpanded: placement == .expanded)
    }
}
#endif

/// Мини-плеер над системной панелью вкладок; в чате он скрыт вместе с панелью.
private struct ClassicMiniPlayer: View {
    @Binding var showPlayer: Bool
    @ObservedObject private var chrome = ChromeState.shared

    var body: some View {
        if !chrome.chatOpen {
            MiniPlayerView(style: .classic, showPlayer: $showPlayer)
                .transition(.move(edge: .bottom).combined(with: .opacity))
        }
    }
}

/// Возврат свайпом от края работает и там, где системная шапка спрятана (экран исполнителя).
extension UINavigationController: @retroactive UIGestureRecognizerDelegate {
    override open func viewDidLoad() {
        super.viewDidLoad()
        interactivePopGestureRecognizer?.delegate = self
    }

    public func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
        viewControllers.count > 1
    }
}

/// Экран, на который ведёт ссылка приложения или Spotify.
struct LinkTargetScreen: View {
    let target: AppLinks.Target
    /// Закрыть лист (у исполнителя своя кнопка «назад» вместо шапки).
    var onClose: (() -> Void)? = nil

    var body: some View {
        switch target.kind {
        case .album: SpotifyAlbumScreen(albumId: target.id, name: target.title ?? "")
        case .playlist: SpotifyPlaylistScreen(playlistId: target.id, name: target.title ?? "")
        case .artist: SpotifyArtistScreen(artistId: target.id, name: target.title ?? "", onClose: onClose)
        case .track: LinkedTrackScreen(target: target)
        case .collab:
            let parts = target.id.split(separator: "/", maxSplits: 1).map(String.init)
            if parts.count == 2 { CollabPlaylistScreen(owner: parts[0], playlistId: parts[1]) }
        }
    }
}

/// Трек по ссылке: показывает его и даёт запустить.
struct LinkedTrackScreen: View {
    let target: AppLinks.Target
    @EnvironmentObject private var env: AppEnvironment
    @StateObject private var loader = Loader<Track>()

    var body: some View {
        List {
            if let t = loader.value {
                SpotifyHeader(imageUrl: t.artworkUrl, title: t.title, subtitle: t.artistNames, detail: t.albumName)
                TrackPlayShuffleRow(tracks: [t], queueTitle: t.title)
                TrackRow(track: t, queueTitle: t.title)
            } else if case .failed(let message) = loader.state {
                LoadStatusRow(isLoading: false, error: message, retry: { load(force: true) })
            } else {
                LoadStatusRow(isLoading: true, error: nil, retry: {})
            }
        }
        .listStyle(PlainListStyle())
        .navigationTitle(target.title ?? "")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear { load(force: false) }
    }

    private func load(force: Bool) {
        let api = env.spotify
        let id = target.id
        loader.load(force: force) {
            if id.hasPrefix(AppLinks.youtubePrefix) {
                return try await Self.youTubeTrack(String(id.dropFirst(AppLinks.youtubePrefix.count)))
            }
            return Track(try await api.track(id))
        }
    }

    private static func youTubeTrack(_ videoId: String) async throws -> Track {
        var components = URLComponents(string: "https://www.youtube.com/oembed")
        components?.queryItems = [
            URLQueryItem(name: "url", value: "https://www.youtube.com/watch?v=" + videoId),
            URLQueryItem(name: "format", value: "json"),
        ]
        guard let url = components?.url else { throw URLError(.badURL) }
        let response = try await HTTP.get(url, timeout: 10)
        guard response.isSuccess, let object = JSON.object(response.data),
              let title = object.str("title"), !title.isEmpty else { throw URLError(.badServerResponse) }
        let author = (object.str("author_name") ?? "").replacingOccurrences(of: " - Topic", with: "")
        let catalogId = YouTubeProvider.catalogPrefix + videoId
        return Track(id: FallbackIds.of(catalogId), catalogId: catalogId, title: title,
                     artists: author.isEmpty ? [] : [Track.Artist(id: nil, name: author)],
                     albumId: nil, albumName: nil, durationMs: 0,
                     artworkUrl: "https://i.ytimg.com/vi/\(videoId)/hqdefault.jpg")
    }
}

/// Значки в шапке главной и библиотеки, как на Android: история, «Вместе» (с числом непрочитанных), интеграции, настройки.
struct TopBarIcons: View {
    /// Главная: «Вместе» открывается и снаружи (приглашение по ссылке, `env.showTogether`).
    var followsTogether = false
    private var env: AppEnvironment { AppEnvironment.shared }
    @EnvironmentObject private var chats: ChatHub
    @State private var together = false

    var body: some View {
        let _ = RenderCount.hit("topbar")
        // Значки вплотную, каждый — квадрат во всю высоту шапки: раньше между ними и под ними были щели, куда
        // палец попадал мимо (по журналу касаний — каждое пятое нажатие).
        HStack(spacing: 0) {
            NavigationLink(destination: HistoryScreen()) { Image(systemName: "clock.arrow.circlepath").barIcon() }
                .accessibility(label: Text(L("history")))
            NavigationLink(destination: TogetherScreen(), isActive: Binding(get: { together }, set: { v in
                together = v
                if followsTogether, env.showTogether != v { env.showTogether = v }
            })) {
                Image(systemName: "person.2")
                    .overlay(badge, alignment: .topTrailing)
                    .barIcon()
            }
            .accessibility(label: Text(L("together")))
            NavigationLink(destination: IntegrationsScreen(settings: env.prefs.settings)) { Image(systemName: "puzzlepiece").barIcon() }
                .accessibility(label: Text(L("integrations")))
            NavigationLink(destination: SettingsScreen()) { Image(systemName: "gearshape").barIcon() }
                .accessibility(label: Text(L("settings")))
        }
        .font(.system(size: 17, weight: .regular))
        .padding(.trailing, -8)
        .onReceive(env.showTogetherSubject) { v in
            if followsTogether, v != together { together = v }
        }
    }

    @ViewBuilder private var badge: some View {
        if chats.unreadTotal > 0 {
            Text("\(min(chats.unreadTotal, 99))")
                .font(.system(size: 10, weight: .bold)).foregroundColor(.white)
                .padding(.horizontal, 4).frame(minWidth: 16, minHeight: 16)
                .background(Capsule().fill(Color.red))
                .offset(x: 9, y: -7)
        }
    }
}

/// Лист на половину экрана с возможностью развернуть; на iOS 15 высоты задаёт системный UISheetPresentationController.
struct MediumSheet: ViewModifier {
    func body(content: Content) -> some View {
        if #available(iOS 16.0, *) {
            content.presentationDetents([.medium, .large]).presentationDragIndicator(.hidden)
        } else {
            content.background(MediumSheetBridge())
        }
    }
}

private struct MediumSheetBridge: UIViewControllerRepresentable {
    final class Controller: UIViewController {
        override func viewWillAppear(_ animated: Bool) {
            super.viewWillAppear(animated)
            configureSheet()
        }

        override func viewDidAppear(_ animated: Bool) {
            super.viewDidAppear(animated)
            configureSheet()
        }

        func configureSheet() {
            DispatchQueue.main.async { [weak self] in
                guard let sheet = self?.sheetPresentationController else { return }
                sheet.detents = [.medium(), .large()]
                sheet.selectedDetentIdentifier = .medium
                sheet.prefersGrabberVisible = false
            }
        }
    }

    func makeUIViewController(context: Context) -> Controller { Controller() }

    func updateUIViewController(_ controller: Controller, context: Context) {
        controller.configureSheet()
    }
}

/// Системная шапка корня вкладки: крупный заголовок и действия справа.
struct RootTitleBar<Trailing: View>: ViewModifier {
    let title: String
    let trailing: Trailing

    func body(content: Content) -> some View {
        content
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.large)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) { trailing }
            }
    }
}

extension View {
    /// Кнопка панели: зона нажатия 36×36 вокруг значка (раньше — только сам значок).
    func barHit() -> some View {
        frame(minWidth: 36, minHeight: 36).contentShape(Rectangle())
    }

    /// Значок шапки: квадрат 44×44 (высота шапки) — нажатие засчитывается по всей клетке, а не только по рисунку.
    func barIcon() -> some View {
        frame(width: UIMetrics.isNarrow ? 40 : 44, height: 44).contentShape(Rectangle())
    }

    func rootTitle<T: View>(_ title: String, @ViewBuilder trailing: () -> T) -> some View {
        modifier(RootTitleBar(title: title, trailing: trailing()))
    }
}

/// Общие листы: «Добавить в плейлист» и отладочное меню `DRX_SCREEN`. Показывает их только самый верхний
/// открытый экран: корень (`level` 0) или лист поверх него (`level` 1 — экран по ссылке, отладочный лист).
/// Рабочие меню треков используют системные `Menu`/`contextMenu` непосредственно в строках.
struct GlobalSheets: ViewModifier {
    let level: Int
    @EnvironmentObject private var env: AppEnvironment
    @EnvironmentObject private var player: PlayerController

    private var active: Bool { env.sheetLevel == level }

    func body(content: Content) -> some View {
        content
            #if DEBUG
            .background(EmptyView().sheet(item: Binding(get: { active ? env.trackMenu : nil },
                                                        set: { if $0 == nil { env.trackMenu = nil } })) { req in
                DebugTrackMenuSheet(track: req.track,
                                    isCurrent: player.current?.id == req.track.id,
                                    navigate: { env.linkTarget = $0 },
                                    addToPlaylist: { env.addToPlaylist = TrackBatch(tracks: [req.track]) },
                                    removeTitle: req.removeTitle,
                                    onRemove: req.onRemove)
                    .environmentObject(env)
                    .environmentObject(player)
                    .environmentObject(env.likes)
                    .environmentObject(env.downloads)
                    .modifier(ThemedRoot())
                    .modifier(MediumSheet())
            })
            #endif
            .background(EmptyView().sheet(item: Binding(get: { active ? env.addToPlaylist : nil },
                                                        set: { if $0 == nil { env.addToPlaylist = nil } })) { batch in
                AddToPlaylistSheet(batch: batch)
                    .environmentObject(env)
                    .environmentObject(env.downloads)
                    .modifier(ThemedRoot())
            })
    }
}
