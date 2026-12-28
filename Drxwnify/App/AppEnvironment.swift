import Foundation
import Combine

/// Единая точка зависимостей приложения. Передаётся через `EnvironmentObject`.
final class AppEnvironment: ObservableObject {
    let prefs: Prefs
    let database: AppDatabase
    let backup: BackupManager
    let player: PlayerController
    let spotifyTokens: SpotifyTokenManager
    let spotifyHashes: SpotifyHashes
    let spotify: SpotifyAPI
    let audio: AudioFallbackEngine
    let vk: VkProvider
    let vkChoices: VkLibraryChoices
    let likes: LikeManager
    let lastfm: LastFM
    let library: LibraryStore
    let downloads: DownloadManager
    let lyrics: LyricsStore
    let friends: FriendsHub
    let chats: ChatHub
    private var bag = Set<AnyCancellable>()
    /// Треки для листа «Добавить в плейлист».
    @Published var addToPlaylist: TrackBatch?
    /// Экран, который надо открыть поверх всего (ссылка, «перейти к альбому» из плеера).
    @Published var linkTarget: AppLinks.Target?
    /// Открыт ли лист поверх корня (экран по ссылке, отладочный лист): общие листы показывает самый верхний (`GlobalSheets`).
    /// Считается по состоянию, а не по onAppear/onDisappear — у содержимого листа onAppear бывает дважды.
    var sheetLevel: Int { linkTarget != nil || debugSheet != nil ? 1 : 0 }
    /// Кнопка «домой» в плеере: закрыть плеер и открыть главную. Событие, а не `@Published`: иначе нажатие сначала
    /// перерисовывало всё приложение (вместе с открытым плеером) и только потом лист начинал закрываться.
    let homeRequest = PassthroughSubject<Void, Never>()
    /// Отладка без нажатий (`DRX_SCREEN` при запуске с ноута): что открыть. Пользователям не видно.
    @Published var debugSearch: String?
    @Published var debugLibraryFilter: String?
    @Published var debugSheet: String?
    /// Открыть «Вместе» с главной (приглашение по ссылке, значок в шапке).
    /// Не `@Published`: на `env` подписан корень, и каждое открытие «Вместе» перерисовывало всё приложение прямо во время
    /// перехода (журнал 0.12.8: «changes env» + «renders root» на каждое нажатие, переход подвисал на 0,3–0,4 с).
    let showTogetherSubject = CurrentValueSubject<Bool, Never>(false)
    var showTogether: Bool {
        get { showTogetherSubject.value }
        set { if newValue != showTogetherSubject.value { showTogetherSubject.send(newValue) } }
    }
    #if DEBUG
    /// Открытое меню трека для автоматического маршрута `DRX_SCREEN`.
    @Published var trackMenu: TrackMenuRequest?
    #endif
    /// Единственный экземпляр — для видов, которым нужны службы, но не перерисовка на каждое изменение `env`
    /// (подписанные через `@EnvironmentObject` перерисовываются на любое из его полей).
    private(set) static var shared: AppEnvironment!

    init() {
        prefs = Prefs()
        ProxyConfig.load(from: prefs.settings)
        database = Self.openDatabase()
        vkChoices = VkLibraryChoices(prefs)
        backup = BackupManager(prefs: prefs, database: database, choices: vkChoices)
        vk = VkProvider(settings: prefs.settings)
        audio = AudioFallbackEngine(database: database, settings: prefs.settings,
                                    providers: [SoundCloudProvider(settings: prefs.settings), YouTubeProvider(), vk, LosslessProvider(), BandcampProvider(), AudiusProvider(), SoulseekProvider(settings: prefs.settings), QobuzProvider(settings: prefs.settings)])
        player = PlayerController(engine: audio, database: database, settings: prefs.settings)
        spotifyTokens = SpotifyTokenManager(settings: prefs.settings)
        spotifyHashes = SpotifyHashes(settings: prefs.settings)
        spotify = SpotifyAPI(tokens: spotifyTokens, hashes: spotifyHashes)
        spotify.settings = prefs.settings
        spotify.yandex = YandexAPI(settings: prefs.settings)
        spotify.vkCatalog = VkCatalog(vk: vk, choices: vkChoices)
        MainAccount.shared.configure(prefs.settings)
        ListenTogetherClient.shared.configure(prefs.settings)
        likes = LikeManager(database: database, settings: prefs.settings, spotify: spotify)
        player.catalog = spotify
        BlockedTracks.shared.configure(prefs)
        lastfm = LastFM(settings: prefs.settings)
        library = LibraryStore(database: database, choices: vkChoices)
        lyrics = LyricsStore(database: database)
        lyrics.settings = prefs.settings
        // Язык из настроек (в том числе из копии с Android) — до первого экрана.
        UserDefaults.standard.set(prefs.settings.get(PK.appLanguage) ?? AppLanguage.systemDefault, forKey: "appLanguage")
        AppTheme.restore(from: prefs.settings)
        friends = FriendsHub(prefs: prefs, database: database)
        let friendHub = friends
        Task { @MainActor in CollabPlaylistManager.shared.configure(friendHub) }
        chats = ChatHub(friends: friends, prefs: prefs)
        downloads = DownloadManager(engine: audio, database: database, settings: prefs.settings)
        LocalLikes.configure(api: spotify, database: database, audio: audio)
        let dl = downloads
        let lib = library
        player.onBrokenDownload = { track in
            dl.remove([track.id])
            dl.download([track])
        }
        player.localAudio = { track in
            if let url = dl.fileURL(track.id), let item = dl.item(track.id) {
                let provider = AudioProviderId(rawValue: item.provider) ?? .SOUNDCLOUD
                return ResolvedAudio(
                    match: ProviderMatch(provider: provider, trackId: "local", title: track.title, artist: track.artistNames,
                                         durationMs: track.durationMs, confidence: 1, thumbnailUrl: nil, qualityKbps: item.bitrate / 1000),
                    stream: AudioStream(url: url, mimeType: TransportAudio.mimeType(forExtension: url.pathExtension), codecs: item.codecs, bitrate: item.bitrate, expiresAt: .distantFuture),
                    isLocal: true)
            }
            if let path = lib.localFilePath(for: track.id), FileManager.default.fileExists(atPath: path) {
                let url = URL(fileURLWithPath: path)
                let ext = url.pathExtension.lowercased()
                let mime = ext == "m4a" ? "audio/mp4" : (ext == "flac" ? "audio/flac" : (ext == "wav" ? "audio/wav" : "audio/mpeg"))
                return ResolvedAudio(
                    match: ProviderMatch(provider: .SOUNDCLOUD, trackId: "local_doc", title: track.title, artist: track.artistNames,
                                         durationMs: track.durationMs, confidence: 1, thumbnailUrl: nil, qualityKbps: 320),
                    stream: AudioStream(url: url, mimeType: mime, codecs: ext, bitrate: 320000, expiresAt: .distantFuture),
                    isLocal: true)
            }
            return nil
        }
        // Свежие GQL-хеши при каждом запуске (INT-006).
        let hashes = spotifyHashes
        Task.detached { await hashes.sync() }
        Task.detached { await RemoteConfig.shared.refreshIfNeeded() }
        wireFriends()
        ListenTogetherManager.shared.attach(player: player)
        Self.shared = self
        // Ответы разработчика на предложку — немного после запуска, когда релеи подключатся.
        Suggestions.shared.friends = friends
        RemotePlaylists.shared.configure(self)
        DispatchQueue.main.asyncAfter(deadline: .now() + 4) { Suggestions.shared.checkReplies() }
    }

    /// Меняется при смене языка: корень перерисовывается целиком.
    @Published private(set) var languageVersion = 0

    /// Меняем только оформление. Пересоздание RootView закрыло бы экран настроек.
    @Published private(set) var themeVersion = 0

    func setTheme(_ theme: AppTheme) {
        prefs.settings.set(PK.appThemePreset, theme.rawValue)
        if theme == .satanic || theme == .street {
            prefs.settings.set(PK.darkMode, "ON")
            prefs.settings.set(PK.pureBlack, true)
        }
        refreshTheme()
    }

    func setThemeMode(_ mode: String) {
        prefs.settings.set(PK.darkMode, mode == "DUSK" ? "ON" : mode)
        if AppTheme.current == .satanic {
            prefs.settings.set(PK.pureBlack, mode == "ON")
        }
        refreshTheme()
    }

    func refreshTheme() {
        AppTheme.restore(from: prefs.settings)
        themeVersion += 1
    }

    func setLanguage(_ code: String) {
        prefs.settings.set(PK.appLanguage, code)
        UserDefaults.standard.set(code, forKey: "appLanguage")
        languageVersion += 1
    }

    /// Что играет — друзьям (now, с задержкой 1,5 с), прослушивания — в историю друзей; «слушать вместе» ведёт плеер за другом.
    private func wireFriends() {
        let f = friends, p = player, c = chats
        // Что играет — для подсветки карточек: ряды подписаны на это, а не на весь плеер.
        Publishers.CombineLatest(p.$currentIndex, p.$queue)
            .map { i, q in i.flatMap { q.indices.contains($0) ? q[$0].catalogId : nil } }
            .removeDuplicates()
            .sink { id in
                NowPlayingID.shared.catalogId = id
                if let track = p.current {
                    Task { @MainActor in CollabPlaylistManager.shared.notePlaying(title: track.title, artist: track.artistNames) }
                }
            }
            .store(in: &bag)
        Publishers.CombineLatest(p.$currentIndex, p.$isPlaying)
            .removeDuplicates { $0.0 == $1.0 && $0.1 == $1.1 }
            .sink { _, playing in
                f.playerChanged(track: p.current, positionMs: Int64(p.position * 1000), playing: playing, durationMs: Int64(p.duration * 1000))
                c.hold("playing", playing)
            }
            .store(in: &bag)
        let lf = lastfm
        lf.attach(p)
        p.onListened = {
            let t = p.current
            DispatchQueue.main.async {
                f.listened()
                if let t = t { lf.scrobble(t) }
            }
        }
        let dl = downloads, st = prefs.settings
        likes.onLike = { t, on in
            lf.love(t, on)
            // DL-010: лайк — сразу скачать (настройка «Скачивать при лайке»).
            if on, st.get(PK.autoDownloadOnLike) ?? false { DispatchQueue.main.async { dl.download([t]) } }
        }
        f.onFriendNow = { now in
            let wanted = now.track.track
            let position = Double(now.positionNow()) / 1000
            if p.current?.id != wanted.id {
                p.play([wanted], title: f.data[f.listeningTo ?? ""]?.name)
                if position > 3 { DispatchQueue.main.asyncAfter(deadline: .now() + 2) { p.seek(to: Double(now.positionNow()) / 1000) } }
            } else if abs(p.position - position) > 3 {
                // Расхождение больше 3 с — перемотка (`ListenAlong.kt:79`).
                p.seek(to: position)
            }
            if now.playing && !p.isPlaying { p.resume() }
            if !now.playing && p.isPlaying { p.pause() }
        }
    }

    /// После восстановления резервной копии: настройки друзей и чатов перечитываются.
    func reloadAfterRestore() {
        let language = prefs.settings.get(PK.appLanguage) ?? AppLanguage.systemDefault
        if language != (AppLanguage.code ?? AppLanguage.systemDefault) {
            UserDefaults.standard.set(language, forKey: "appLanguage")
            languageVersion += 1
        }
        refreshTheme()
        friends.load()
        chats.refresh()
        spotify.vkCatalog?.invalidate()
        MainAccount.shared.accountReplaced()
        likes.reload()
        LibraryPins.shared.reload()
        BlockedTracks.shared.reload()
    }

    /// Открывает базу; повреждённый файл откладывает в сторону и создаёт новый.
    private static func openDatabase() -> AppDatabase {
        if let db = try? AppDatabase() { return db }
        let url = AppDatabase.defaultURL
        let fm = FileManager.default
        let broken = url.deletingLastPathComponent().appendingPathComponent("song.broken.db")
        try? fm.removeItem(at: broken)
        try? fm.moveItem(at: url, to: broken)
        for suffix in ["-wal", "-shm"] { try? fm.removeItem(atPath: url.path + suffix) }
        do {
            return try AppDatabase()
        } catch {
            fatalError("Не удалось создать базу: \(error)")
        }
    }
}

/// Каталожный id играющего трека: карточки подсвечивают текущий, не подписываясь на весь плеер
/// (плеер меняется десятки раз за запуск трека, и вся главная перерисовывалась).
final class NowPlayingID: ObservableObject {
    static let shared = NowPlayingID()
    @Published var catalogId: String?
}
