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

    /// Высота стандартной панели вкладок над безопасной зоной (iOS 14–25).
    static let classicTabBarHeight: CGFloat = 49

    var body: some View {
        let _ = RenderCount.hit("root")
        content
            .onAppear {
                ChromeState.shared.currentTab = Self.name(tab)
                runDebugScreen()
                offerMonthReview()
            }
            .storyCover($monthStory)
            .background(EmptyView().sheet(isPresented: Binding(get: { env.debugSheet != nil }, set: { if !$0 { env.debugSheet = nil } })) {
                NavigationView { debugSheetContent }
                    .navigationViewStyle(StackNavigationViewStyle())
                    .environmentObject(env).environmentObject(player).environmentObject(env.likes)
                    .environmentObject(env.downloads).environmentObject(env.friends).environmentObject(env.chats)
                    .modifier(GlobalSheets(level: 1))
                    .preferredColorScheme(.dark)
                    .modifier(ThemedRoot(theme: AppTheme.current))
            })
            .onChange(of: tab) { ChromeState.shared.currentTab = Self.name($0) }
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
                NavigationView {
                    LinkTargetScreen(target: target, onClose: { env.linkTarget = nil })
                        .navigationBarItems(leading: Button(L("close")) { env.linkTarget = nil })
                }
                .navigationViewStyle(StackNavigationViewStyle())
                .environmentObject(env)
                .environmentObject(player)
                .environmentObject(env.likes)
                .environmentObject(env.downloads)
                .environmentObject(env.friends)
                .environmentObject(env.chats)
                .modifier(GlobalSheets(level: 1))
                .preferredColorScheme(.dark)
                    .modifier(ThemedRoot(theme: AppTheme.current))
            })
            // Меню трека, «в плейлист», выбор треков — с корня, пока поверх не открыт другой лист (см. GlobalSheets).
            .modifier(GlobalSheets(level: 0))
            .background(EmptyView().sheet(item: Binding(get: { suggestions.replies.first }, set: { _ in })) { reply in
                SuggestionReplySheet(reply: reply).preferredColorScheme(.dark)
                    .modifier(ThemedRoot(theme: AppTheme.current))
            })
            .sheet(isPresented: $showPlayer) {
                PlayerScreen()
                    .environmentObject(env)
                    .environmentObject(player)
                    .environmentObject(env.likes)
                    .environmentObject(env.downloads)
                    .environmentObject(env.friends)
                    .environmentObject(env.chats)
                    .preferredColorScheme(.dark)
                    .modifier(ThemedRoot(theme: AppTheme.current))
            }
    }

    @ViewBuilder private var content: some View {
        if #available(iOS 26.0, *) {
            tabs
                .adaptiveTabBarMinimize()
                .tabViewBottomAccessory {
                    MiniPlayerView(style: .accessory, showPlayer: $showPlayer)
                }
        } else {
            // iOS 14–25: своя нижняя панель вместо системной — капсула размером с мини-плеер; на экранах-деталях
            // уходит сразу в начале перехода, и мини-плеер встаёт на её место (как на Android).
            ZStack(alignment: .bottom) {
                ZStack {
                    tabPage(HomeScreen().tabRoot("home")).opacity(tab == .home ? 1 : 0).allowsHitTesting(tab == .home).accessibilityHidden(tab != .home)
                    tabPage(SearchScreen().tabRoot("search")).opacity(tab == .search ? 1 : 0).allowsHitTesting(tab == .search).accessibilityHidden(tab != .search)
                    tabPage(LibraryScreen().tabRoot("library")).opacity(tab == .library ? 1 : 0).allowsHitTesting(tab == .library).accessibilityHidden(tab != .library)
                }
                // Смена вкладки — плавное растворение, а не мгновенный скачок.
                .animation(.easeInOut(duration: 0.22), value: tab)
                BottomChrome(tab: $tab, showPlayer: $showPlayer)
            }
        }
    }

    /// `DRX_SCREEN`: `home|search|library`, `search:<запрос>`, `library:<фильтр>`, `player`, `queue`,
    /// `album:<id>`, `artist:<id>`, `playlist:<id>`, `settings`, `integrations`, `together`, `stats`, `history`,
    /// `recognition`, `recognitionhistory`, `cache`, `localfiles`, `import`, `soundcloudimport`, `alarm`, `youtube`, `sponsorblock`, `sources`, `spectrum`,
    /// `friendlikes:<pubkey>`.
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
        let key = parts[0], arg = parts.count > 1 ? parts[1] : ""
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
            case "album": env.linkTarget = AppLinks.Target(kind: .album, id: arg, title: nil, by: nil)
            case "artist": env.linkTarget = AppLinks.Target(kind: .artist, id: arg, title: nil, by: nil)
            case "playlist": env.linkTarget = AppLinks.Target(kind: .playlist, id: arg, title: nil, by: nil)
            case "menu":
                env.trackMenu = TrackMenuRequest(track: player.current ?? Track(
                    id: "mfb:debug", catalogId: nil, title: "Debug track", artists: [Track.Artist(id: nil, name: "Debug")],
                    albumId: nil, albumName: nil, durationMs: 180_000, artworkUrl: nil))
            case "friendlikes": env.debugSheet = raw
            case "close": env.linkTarget = nil; env.debugSheet = nil; showPlayer = false
            default: env.debugSheet = key
            }
        }
    }

    @ViewBuilder private var debugSheetContent: some View {
        switch env.debugSheet ?? "" {
        case "settings": SettingsScreen()
        case "integrations": IntegrationsScreen(settings: env.prefs.settings)
        case "together": TogetherScreen()
        case "stats": StatsScreen()
        case "newreleases": NewReleasesScreen()
        case "history": HistoryScreen()
        case "concerts": List { ConcertsSection() }.listStyle(PlainListStyle())
        case "recognition": RecognitionScreen()
        case "recognitionhistory": RecognitionHistorySheet()
        case "cache": CachePlaylistScreen()
        case "localfiles": LocalFilesScreen()
        case "import": ImportPlaylistScreen()
        case "soundcloudimport": SoundCloudImportScreen()
        case "alarm": AlarmSettingsScreen()
        case "youtube": YouTubeLoginScreen()
        case "sponsorblock": SponsorBlockSettingsScreen(settings: env.prefs.settings)
        case "sources": MusicSourcesScreen()
        case "spectrum": SpectrumSheet(track: player.current ?? Track(
            id: "mfb:debug", catalogId: nil, title: "Debug track", artists: [Track.Artist(id: nil, name: "Debug")],
            albumId: nil, albumName: nil, durationMs: 180_000, artworkUrl: nil))
        case let route where route.hasPrefix("friendlikes:"):
            FriendLikesScreen(pubkey: String(route.dropFirst("friendlikes:".count)))
        default: Text(env.debugSheet ?? "")
        }
    }

    static func name(_ t: AppTab) -> String {
        switch t {
        case .home: return "home"
        case .search: return "search"
        case .library: return "library"
        }
    }

    private var tabs: some View {
        TabView(selection: $tab) {
            tabPage(HomeScreen())
                .tabItem { Label(L("home"), systemImage: "house.fill") }
                .tag(AppTab.home)
            tabPage(SearchScreen())
                .tabItem { Label(L("search"), systemImage: "magnifyingglass") }
                .tag(AppTab.search)
            tabPage(LibraryScreen())
                .tabItem { Label(L("filter_library"), systemImage: "music.note.list") }
                .tag(AppTab.library)
        }
    }

    private func tabPage<Content: View>(_ content: Content) -> some View {
        // Фон экрана — цвет темы: иначе под строкой поиска, фишками и т. п. просвечивает системный чёрный.
        NavigationView { content.background(AppTheme.rowBackground.ignoresSafeArea()) }
            .navigationViewStyle(StackNavigationViewStyle())
    }
}

/// Отступ снизу под мини-плеер и свою нижнюю панель (на iOS 26 система делает это сама).
struct MiniPlayerInset: ViewModifier {
    func body(content: Content) -> some View {
        if #available(iOS 26.0, *) {
            content
        } else {
            // Постоянный отступ (мини-плеер + панель): если менять его вместе с панелью, список дёргается при переходе.
            content.padding(.bottom, MiniPlayerView.classicHeight + 8 + CapsuleTabBar.height)
        }
    }
}

/// Отступ списка под мини-плеер через safe area (iOS 15+): фон списка остаётся сплошным до низа,
/// а последние пункты прокручиваются выше мини-плеера. Раньше отступ у всего списка оставлял чёрную полосу.
struct ListMiniPlayerSpace: ViewModifier {
    func body(content: Content) -> some View {
        if #available(iOS 26.0, *) {
            content
        } else if #available(iOS 15.0, *) {
            content.safeAreaInset(edge: .bottom) {
                Color.clear.frame(height: MiniPlayerView.classicHeight + 8 + CapsuleTabBar.height)
            }
        } else {
            content
        }
    }
}

extension View {
    func listMiniPlayerSpace() -> some View { modifier(ListMiniPlayerSpace()) }
    func miniPlayerInset() -> some View { modifier(MiniPlayerInset()) }
    /// Прячет нижнюю панель, пока экран открыт (детали, «Вместе», чат).
    func hidesTabChrome() -> some View { modifier(HidesTabChrome()) }
}

/// iOS 26: системное скрытие панели вкладок. iOS 14–25: своя панель и так видна только на корне вкладки.
struct HidesTabChrome: ViewModifier {
    func body(content: Content) -> some View {
        if #available(iOS 26.0, *) {
            content.toolbar(.hidden, for: .tabBar)
        } else {
            // iOS 14–25: своя панель видна только на корне вкладки (`ChromeState`), вложенный экран прячет её и так.
            content
        }
    }
}

extension View {
    /// Корень вкладки: пока он на экране, нижняя панель видна.
    func tabRoot(_ name: String) -> some View { modifier(TabRootSignal(name: name)) }
}

struct TabRootSignal: ViewModifier {
    let name: String

    func body(content: Content) -> some View {
        content
            .background(TabRootMarker(name: name))
            // В поиске шапка стоит: жест «прятать при прокрутке» там мешает нажатиям по фишкам и строке поиска.
            .background(BarsOnSwipe(enabled: name != "search"))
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
            navigationController?.setNavigationBarHidden(false, animated: true)
        }
    }
    func makeUIViewController(context: Context) -> Controller {
        let c = Controller()
        c.enabled = enabled
        return c
    }
    func updateUIViewController(_ controller: Controller, context: Context) { controller.enabled = enabled }
}

/// Метка корня вкладки в UIKit: по ней `ChromeState` находит экран корня в его навигации.
private struct TabRootMarker: UIViewControllerRepresentable {
    let name: String

    func makeUIViewController(context: Context) -> TabRootController {
        let c = TabRootController()
        c.name = name
        ChromeState.shared.register(c, root: name)
        return c
    }
    func updateUIViewController(_ controller: TabRootController, context: Context) {}
}

final class TabRootController: UIViewController {
    var name = ""
    /// Запасной признак, если экран в навигации не нашёлся: по событиям появления (на iOS 16 они бывают не парами).
    var appeared = false
    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        appeared = true
        ChromeState.shared.refreshAround(self)
    }
    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        ChromeState.shared.refresh()
    }
    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        appeared = false
        ChromeState.shared.refreshAround(self)
    }
    override func viewDidDisappear(_ animated: Bool) {
        super.viewDidDisappear(animated)
        ChromeState.shared.refresh()
    }
}

/// Своя нижняя панель и мини-плеер над ней (iOS 14–25). Подписан только на `ChromeState`: переход между экранами
/// перерисовывает лишь эту полоску, а не всё приложение.
private struct BottomChrome: View {
    @Binding var tab: AppTab
    @Binding var showPlayer: Bool
    @ObservedObject private var chrome = ChromeState.shared

    var body: some View {
        VStack(spacing: 0) {
            if !chrome.chatOpen {
                MiniPlayerView(style: .classic, showPlayer: $showPlayer)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }
            if !chrome.hidden {
                CapsuleTabBar(tab: $tab)
                    .padding(.top, 2)
                    .transition(.move(edge: .bottom))
            }
        }
        .ignoresSafeArea(.keyboard, edges: .bottom)
        .animation(.easeInOut(duration: 0.25), value: chrome.hidden)
        .animation(.easeOut(duration: 0.2), value: chrome.chatOpen)
    }
}

/// Своя нижняя панель (вместо системной, чтобы прятать её сразу и плавно): во всю ширину, как системная.
struct CapsuleTabBar: View {
    @Binding var tab: AppTab
    static var height: CGFloat { UIMetrics.isNarrow ? 52 : 56 }

    var body: some View {
        HStack(spacing: 0) {
            item(.home, L("home"), "house.fill")
            item(.search, L("search"), "magnifyingglass")
            item(.library, L("filter_library"), "music.note.list")
        }
        .frame(height: Self.height)
        // Как системная панель: во всю ширину до краёв и до низа экрана, материал iOS и линия сверху.
        .background(BlurView(style: .systemChromeMaterial).ignoresSafeArea(edges: .bottom))
        .overlay(Rectangle().fill(Color.secondary.opacity(0.3)).frame(height: 0.5), alignment: .top)
    }

    private func item(_ t: AppTab, _ title: String, _ symbol: String) -> some View {
        Button(action: {
            if tab != t { UISelectionFeedbackGenerator().selectionChanged() }
            tab = t
        }) {
            VStack(spacing: 3) {
                Image(systemName: symbol).font(.system(size: 21, weight: .regular))
                    .frame(height: 26)
                Text(title).font(.system(size: 10, weight: tab == t ? .semibold : .regular)).lineLimit(1)
            }
            .foregroundColor(tab == t ? .accentColor : .secondary)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .contentShape(Rectangle())
        }
        .buttonStyle(PlainButtonStyle())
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
        }
    }
}

/// Трек по ссылке: показывает его и даёт запустить.
struct LinkedTrackScreen: View {
    let target: AppLinks.Target
    @EnvironmentObject private var env: AppEnvironment
    @StateObject private var loader = Loader<SpotifyTrack>()

    var body: some View {
        List {
            if let t = loader.value {
                SpotifyHeader(imageUrl: t.album?.images.best(minWidth: 300), title: t.name, subtitle: t.artistNames, detail: t.album?.name)
                PlayShuffleRow(tracks: [t], queueTitle: t.name)
                SpotifyTrackRow(track: t, queueTitle: t.name)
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
        loader.load(force: force) { try await api.track(id) }
    }
}

/// Число непрочитанных на вкладке (`badge` есть только с iOS 15).
struct UnreadBadge: ViewModifier {
    let count: Int

    func body(content: Content) -> some View {
        if #available(iOS 15.0, *) {
            content.badge(count)
        } else {
            content
        }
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

/// Лист на половину экрана с iOS 16 (как нижний лист Android), раньше — обычный.
struct MediumSheet: ViewModifier {
    func body(content: Content) -> some View {
        if #available(iOS 16.0, *) {
            content.presentationDetents([.medium, .large]).presentationDragIndicator(.hidden)
        } else {
            content
        }
    }
}

/// Шапка вкладки как на Android: название слева в одной строке со значками справа (без крупного заголовка iOS).
struct RootTitleBar<Trailing: View>: ViewModifier {
    let title: String
    let trailing: Trailing

    func body(content: Content) -> some View {
        if #available(iOS 26.0, *) {
            // iOS 26 кладёт каждый элемент панели на стеклянную капсулу — название вкладки выглядело кнопкой.
            content
                .navigationTitle(title)
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .principal) { Color.clear.frame(width: 1, height: 1) }
                        .sharedBackgroundVisibility(.hidden)
                    ToolbarItem(placement: .navigationBarLeading) { titleText }
                        .sharedBackgroundVisibility(.hidden)
                    ToolbarItem(placement: .navigationBarTrailing) { trailing }
                }
        } else {
            content
                .navigationTitle(title)
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .principal) { Color.clear.frame(width: 1, height: 1) }
                    ToolbarItem(placement: .navigationBarLeading) { titleText }
                    ToolbarItem(placement: .navigationBarTrailing) { trailing }
                }
        }
    }

    private var titleText: some View {
        Text(title).font(.system(size: UIMetrics.isNarrow ? 22 : 24, weight: .bold)).lineLimit(1).fixedSize()
            .allowsHitTesting(false)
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

/// Общие листы: меню трека, «Добавить в плейлист», выбор треков. Показывает их только самый верхний открытый экран:
/// корень (`level` 0) или лист поверх него (`level` 1 — экран по ссылке, отладочный лист). Раньше их всегда показывал корень,
/// и «⋮» у трека внутри альбома, открытого листом, на iOS 26 закрывало альбом, а на iOS 14–25 не открывалось вовсе
/// (лист не может показать второй лист поверх своего же) — кнопка казалась неработающей до перезапуска.
struct GlobalSheets: ViewModifier {
    let level: Int
    @EnvironmentObject private var env: AppEnvironment
    @EnvironmentObject private var player: PlayerController

    private var active: Bool { env.sheetLevel == level }

    func body(content: Content) -> some View {
        content
            .background(EmptyView().sheet(item: Binding(get: { active ? env.trackMenu : nil },
                                                        set: { if $0 == nil { env.trackMenu = nil } })) { req in
                TrackMenuSheet(track: req.track,
                               isCurrent: player.current?.id == req.track.id,
                               navigate: { env.linkTarget = $0 },
                               addToPlaylist: { env.addToPlaylist = TrackBatch(tracks: [req.track]) },
                               removeTitle: req.removeTitle,
                               onRemove: req.onRemove)
                    .environmentObject(env)
                    .environmentObject(player)
                    .environmentObject(env.likes)
                    .environmentObject(env.downloads)
                    .preferredColorScheme(.dark)
                    .modifier(ThemedRoot(theme: AppTheme.current))
                    .modifier(MediumSheet())
            })
            .background(EmptyView().sheet(item: Binding(get: { active ? env.trackSelection : nil },
                                                        set: { if $0 == nil { env.trackSelection = nil } })) { batch in
                TrackSelectionSheet(tracks: batch.tracks)
                    .environmentObject(env)
                    .environmentObject(player)
                    .environmentObject(env.downloads)
                    .preferredColorScheme(.dark)
                    .modifier(ThemedRoot(theme: AppTheme.current))
            })
            .background(EmptyView().sheet(item: Binding(get: { active ? env.addToPlaylist : nil },
                                                        set: { if $0 == nil { env.addToPlaylist = nil } })) { batch in
                AddToPlaylistSheet(batch: batch)
                    .environmentObject(env)
                    .environmentObject(env.downloads)
                    .preferredColorScheme(.dark)
                    .modifier(ThemedRoot(theme: AppTheme.current))
            })
    }
}
