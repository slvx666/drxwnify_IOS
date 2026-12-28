import SwiftUI
import Nuke

/// Корень настроек: группы и порядок как `ui/screens/settings/SettingsScreen.kt` на Android.
/// Аккаунты и источники — на экране «Интеграции» (значок пазла в шапке, как на Android).
struct SettingsScreen: View {
    @EnvironmentObject private var env: AppEnvironment

    var body: some View {
        let _ = RenderCount.hit("settings")
        List { ThemedRows {
            Section(header: Text(L("settings_section_ui"))) {
                settingsLink(L("appearance"), "paintpalette", AppearanceSettingsScreen(settings: env.prefs.settings))
            }
            Section(header: Text(L("settings_section_player_content"))) {
                settingsLink(L("player_and_audio"), "play", PlayerSettingsScreen(settings: env.prefs.settings))
                settingsLink(L("content"), "globe", ContentSettingsScreen(settings: env.prefs.settings))
                settingsLink(L("ai_lyrics_translation"), "sparkles", AiSettingsScreen(settings: env.prefs.settings))
                settingsLink(L("alarm"), "alarm", AlarmSettingsScreen())
            }
            Section(header: Text(L("settings_section_privacy"))) {
                settingsLink(L("privacy"), "lock.shield", PrivacySettingsScreen(settings: env.prefs.settings))
                settingsLink(L("settings_messages"), "text.bubble", MessagesSettingsScreen(chat: env.prefs.shared("chat")))
            }
            Section(header: Text(L("settings_section_storage"))) {
                settingsLink(L("storage"), "internaldrive", StorageSettingsScreen())
                settingsLink(L("backup_restore"), "externaldrive", BackupScreen())
            }
            Section(header: Text(L("settings_section_system"))) {
                settingsLink(L("integrations"), "puzzlepiece", IntegrationsScreen(settings: env.prefs.settings))
                settingsLink(L("app_update_title"), "arrow.down.app", AboutScreen())
                settingsLink(L("audio_search_log"), "ladybug", MusicSourcesScreen(), subtitle: L("app_logs_settings_desc"))
                settingsLink(L("suggest_title"), "lightbulb", SuggestionsScreen())
                settingsLink(L("donate_title"), "heart", DonateScreen(), subtitle: L("donate_settings_desc"))
                settingsLink(L("concerts_title"), "ticket", ConcertsScreen())
                Toggle(isOn: Binding(get: { Concerts.isEnabled }, set: { enabled in
                    env.prefs.shared("concerts").setBool(enabled, for: "enabled")
                    if !enabled { ConcertAlerts.cancel() }
                })) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(L("concerts_enable"))
                        Text(L("ios_concerts_enable_desc")).font(.caption).foregroundColor(.secondary)
                    }
                }
                settingsLink(L("changelog"), "doc.text", ChangelogScreen())
                settingsLink(L("about"), "info.circle", AboutScreen())
            }
            Color.clear.frame(height: 1).listRowBackground(Color.clear).miniPlayerInset()
        }}
        .themedList()
        .listStyle(InsetGroupedListStyle())
        .navigationTitle(L("settings"))
    }
}

/// Строка-переход настроек со значком в плашке, как на Android.
func settingsLink<D: View>(_ title: String, _ symbol: String, _ destination: D, subtitle: String? = nil) -> some View {
    NavigationLink(destination: destination) {
        HStack(spacing: 14) {
            Image(systemName: symbol)
                .font(.system(size: 16))
                .foregroundColor(.accentColor)
                .frame(width: 34, height: 34)
                .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Color.accentColor.opacity(0.15)))
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                if let s = subtitle, !s.isEmpty { Text(s).font(.caption).foregroundColor(.secondary).lineLimit(2) }
            }
        }
        .padding(.vertical, 2)
    }
}

/// Переключатель, привязанный к ключу настроек Android.
struct PrefToggle: View {
    let title: String
    var subtitle: String?
    let key: PrefKey<Bool>
    let defaultValue: Bool
    @ObservedObject var settings: TypedStore

    var body: some View {
        Toggle(isOn: Binding(get: { settings.get(key) ?? defaultValue }, set: { settings.set(key, $0) })) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                if let subtitle = subtitle { Text(subtitle).font(.caption).foregroundColor(.secondary) }
            }
        }
    }
}

/// Выбор из списка для строкового ключа (значения — как в enum Android).
struct PrefChoice: View {
    let title: String
    let key: PrefKey<String>
    let defaultValue: String
    let options: [(String, String)]
    @ObservedObject var settings: TypedStore

    var body: some View {
        Picker(selection: Binding(get: { settings.get(key) ?? defaultValue }, set: { settings.set(key, $0) }), label: Text(title)) {
            ForEach(options, id: \.0) { value, label in Text(label).tag(value) }
        }
    }
}

struct DonateScreen: View {
    private let donateURL = URL(string: "https://pay.cloudtips.ru/p/433a43ac")!

    var body: some View {
        ScrollView {
            VStack(spacing: 20) {
                Image(systemName: "heart.fill")
                    .font(.system(size: 56))
                    .foregroundColor(.accentColor)
                Text(L("donate_headline"))
                    .font(.title2.weight(.semibold))
                    .multilineTextAlignment(.center)
                Text(L("donate_text"))
                    .font(.body)
                    .foregroundColor(.secondary)
                    .multilineTextAlignment(.center)
                Button(action: { UIApplication.shared.open(donateURL) }) {
                    Label(L("donate_button"), systemImage: "heart.fill")
                        .frame(maxWidth: .infinity, minHeight: 52)
                }
                .buttonStyle(.borderedProminent)
                Text(L("donate_note"))
                    .font(.footnote)
                    .foregroundColor(.secondary)
                    .multilineTextAlignment(.center)
            }
            .padding(24)
        }
        .background(AppTheme.rowBackground.ignoresSafeArea())
        .navigationTitle(L("donate_title"))
        .navigationBarTitleDisplayMode(.inline)
    }
}

// MARK: - Внешний вид

enum AppIconOption: String, CaseIterable, Identifiable {
    case standard = "classic"
    case catppuccin = "catppuccin"
    case graffiti = "graffiti"
    case gruvbox = "gruvbox"
    case linux = "linux"
    case mono = "mono"
    case paper = "paper"
    case sakura = "sakura"

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .standard: return L("app_icon_classic")
        case .catppuccin: return "Catppuccin"
        case .graffiti: return "Graffiti"
        case .gruvbox: return "Gruvbox"
        case .linux: return "Linux"
        case .mono: return L("app_icon_mono")
        case .paper: return L("app_icon_paper")
        case .sakura: return "Sakura"
        }
    }

    var alternateIconName: String? {
        self == .standard ? nil : rawValue
    }
}

struct AppearanceSettingsScreen: View {
    @EnvironmentObject private var env: AppEnvironment
    @ObservedObject var settings: TypedStore
    var body: some View {
        List { ThemedRows {
            ThemeSettingsSections(settings: settings)
            Section(header: Text(L("app_language"))) {
                ForEach([AppLanguage.systemDefault, "ru", "en"], id: \.self) { code in
                    Button(action: { env.setLanguage(code) }) {
                        HStack {
                            Text(code == AppLanguage.systemDefault ? L("system_default") : (code == "ru" ? "Русский" : "English"))
                                .foregroundColor(.primary)
                            Spacer()
                            if (AppLanguage.code ?? AppLanguage.systemDefault) == code {
                                Image(systemName: "checkmark").foregroundColor(.accentColor)
                            }
                        }
                    }
                }
            }
            Section(header: Text(L("player"))) {
                PrefChoice(title: L("player_background_style"), key: PK.playerBackgroundStyle, defaultValue: "DEFAULT",
                           options: [("DEFAULT", L("follow_theme")), ("GRADIENT", L("gradient")), ("BLUR", L("player_background_blur"))], settings: settings)
                PrefChoice(title: L("mini_player_background_style"), key: PK.miniPlayerBackgroundStyle, defaultValue: "DEFAULT",
                           options: [("DEFAULT", L("follow_theme")), ("TRANSPARENT", L("transparent")), ("BLUR", L("player_background_blur")), ("GRADIENT", L("gradient")), ("PURE_BLACK", L("pure_black"))], settings: settings)
                PrefChoice(title: L("slider_style"), key: PK.sliderStyle, defaultValue: AppTheme.current == .satanic ? "RING" : "DEFAULT",
                           options: [("DEFAULT", L("default_")), ("SLIM", L("slim")), ("WAVY", L("wavy")), ("WAVEFORM", L("slider_waveform")), ("RING", L("slider_ring"))], settings: settings)
                PrefChoice(title: L("player_buttons_style"), key: PK.playerButtonsStyle, defaultValue: "DEFAULT",
                           options: [("DEFAULT", L("default_")), ("PRIMARY", L("primary_color_style")), ("TERTIARY", L("tertiary_color_style"))], settings: settings)
                PrefToggle(title: L("ring_cover_spin"), subtitle: L("ring_cover_spin_desc"), key: PK.ringCoverSpin, defaultValue: true, settings: settings)
                PrefToggle(title: L("hide_player_thumbnail"), subtitle: L("hide_player_thumbnail_desc"), key: PK.hidePlayerThumbnail, defaultValue: false, settings: settings)
                PrefToggle(title: L("crop_album_art"), subtitle: L("crop_album_art_desc"), key: PK.cropAlbumArt, defaultValue: false, settings: settings)
                PrefToggle(title: L("enable_swipe_thumbnail"), key: PK.swipeThumbnail, defaultValue: true, settings: settings)
                if settings.get(PK.swipeThumbnail) ?? true {
                    HStack {
                        Text(L("swipe_sensitivity"))
                        Spacer()
                        Text("\(Int((settings.get(PK.swipeSensitivity) ?? 0.73) * 100))%").foregroundColor(.secondary).monospacedDigit()
                    }
                    Slider(value: Binding(
                        get: { Double(settings.get(PK.swipeSensitivity) ?? 0.73) },
                        set: { settings.set(PK.swipeSensitivity, Float($0)) }
                    ), in: 0.1...1.0, step: 0.01)
                }
                PrefToggle(title: L("hide_status_bar_fullscreen"), subtitle: L("hide_status_bar_fullscreen_desc"), key: PK.hideStatusBarOnFullscreen, defaultValue: false, settings: settings)
                PrefToggle(title: L("keep_screen_on_when_player_is_expanded"), key: PK.keepScreenOn, defaultValue: false, settings: settings)
            }
            Section(header: Text(L("lyrics"))) {
                PrefChoice(title: L("lyrics_text_position"), key: PK.lyricsTextPosition, defaultValue: "CENTER",
                           options: [("LEFT", L("left")), ("CENTER", L("center")), ("RIGHT", L("right"))], settings: settings)
                PrefChoice(title: L("lyrics_animation_style_title"), key: PK.lyricsAnimationStyle, defaultValue: "FADE",
                           options: [
                               ("NONE", L("lyrics_animation_none")),
                               ("FADE", L("lyrics_animation_fade")),
                               ("GLOW", L("lyrics_animation_glow")),
                               ("SLIDE", L("lyrics_animation_slide")),
                               ("KARAOKE", L("lyrics_animation_karaoke")),
                               ("APPLE", L("lyrics_animation_apple")),
                           ], settings: settings)
                PrefToggle(title: L("lyrics_glow_effect"), subtitle: L("lyrics_glow_effect_desc"), key: PK.lyricsGlowEffect, defaultValue: false, settings: settings)
                PrefToggle(title: L("respect_agent_positioning"), subtitle: L("respect_agent_positioning_desc"), key: PK.respectAgentPositioning, defaultValue: true, settings: settings)
                Stepper(value: Binding(get: { Int(settings.get(PK.lyricsTextSize) ?? 24) },
                                       set: { settings.set(PK.lyricsTextSize, Float($0)) }), in: 14...36) {
                    HStack {
                        Text(L("lyrics_text_size"))
                        Spacer()
                        Text("\(Int(settings.get(PK.lyricsTextSize) ?? 24))").foregroundColor(.secondary)
                    }
                }
                Stepper(value: Binding(get: { Double(settings.get(PK.lyricsLineSpacing) ?? 1.2) },
                                       set: { settings.set(PK.lyricsLineSpacing, Float($0)) }), in: 1.0...2.0, step: 0.1) {
                    HStack {
                        Text(L("lyrics_line_spacing"))
                        Spacer()
                        Text(String(format: "%.1f", settings.get(PK.lyricsLineSpacing) ?? 1.2)).foregroundColor(.secondary)
                    }
                }
                PrefToggle(title: L("lyrics_click_change"), key: PK.lyricsClick, defaultValue: true, settings: settings)
                PrefToggle(title: L("lyrics_auto_scroll"), key: PK.lyricsScrollKey, defaultValue: true, settings: settings)
            }
            Section(header: Text(L("misc"))) {
                PrefChoice(title: L("default_open_tab"), key: PK.defaultOpenTab, defaultValue: "HOME",
                           options: [("HOME", L("home")), ("EXPLORE", L("search")), ("LIBRARY", L("filter_library"))], settings: settings)
                PrefChoice(title: L("grid_cell_size"), key: PK.gridItemSize, defaultValue: "BIG",
                           options: [("BIG", L("big")), ("SMALL", L("small"))], settings: settings)
                PrefToggle(title: L("show_liked_playlist"), key: PK.showLikedPlaylist, defaultValue: true, settings: settings)
                PrefToggle(title: L("show_downloaded_playlist"), key: PK.showDownloadedPlaylist, defaultValue: true, settings: settings)
                PrefToggle(title: L("show_top_playlist"), key: PK.showTopPlaylist, defaultValue: true, settings: settings)
                PrefToggle(title: L("show_cached_playlist"), key: PK.showCachedPlaylist, defaultValue: true, settings: settings)
                PrefToggle(title: L("show_uploaded_playlist"), key: PK.showUploadedPlaylist, defaultValue: false, settings: settings)
                PrefToggle(title: L("show_play_random_button"), key: PK.showPlayRandomButton, defaultValue: true, settings: settings)
                PrefToggle(title: L("ios_show_recognize_button"), key: PK.showRecognizeButton, defaultValue: true, settings: settings)
                PrefToggle(title: L("swipe_song_to_add"), key: PK.swipeToSong, defaultValue: true, settings: settings)
                PrefToggle(title: L("swipe_song_to_remove"), key: PK.swipeToRemoveSong, defaultValue: true, settings: settings)
            }
            Color.clear.frame(height: 1).listRowBackground(Color.clear).miniPlayerInset()
        }}
        .themedList()
        .listStyle(InsetGroupedListStyle())
        .navigationTitle(L("appearance"))
    }

}

// MARK: - Плеер и аудио

struct PlayerSettingsScreen: View {
    @ObservedObject var settings: TypedStore
    @EnvironmentObject private var player: PlayerController

    var body: some View {
        List { ThemedRows {
            SourcePickSection(settings: settings)
            Section(header: Text(L("audio")), footer: Text(L("download_format_best"))) {
                PrefChoice(title: L("audio_quality"), key: PK.audioQuality, defaultValue: "AUTO",
                           options: [("AUTO", L("audio_quality_auto")), ("HIGH", L("audio_quality_high")), ("LOW", L("audio_quality_low"))], settings: settings)
                PrefChoice(title: L("download_format"), key: PK.downloadFormat, defaultValue: "BEST",
                           options: [("BEST", L("audio_quality_auto")), ("MP3_320", "MP3 320"), ("M4A_256", "M4A 256")], settings: settings)
            }
            Section(header: Text(L("player"))) {
                NavigationLink(destination: MusicSourcesScreen()) { Text(L("music_sources")) }
                NavigationLink(destination: EqualizerSheet().environmentObject(player)) { Text(L("equalizer")) }
                NavigationLink(destination: SponsorBlockSettingsScreen(settings: settings)) { Text(L("sponsorblock")) }
                PrefToggle(title: L("audio_normalization"), key: PK.audioNormalization, defaultValue: false, settings: settings)
                PrefToggle(title: L("crossfade"), subtitle: L("crossfade_desc"), key: PK.crossfadeEnabled, defaultValue: false, settings: settings)
                if settings.get(PK.crossfadeEnabled) ?? false {
                    Stepper(value: Binding(get: { Double(settings.get(PK.crossfadeDurationFloat) ?? 4) },
                                           set: { settings.set(PK.crossfadeDurationFloat, Float($0)) }), in: 1...12, step: 1) {
                        HStack {
                            Text(L("crossfade_duration"))
                            Spacer()
                            Text("\(Int(settings.get(PK.crossfadeDurationFloat) ?? 4)) s").foregroundColor(.secondary)
                        }
                    }
                    PrefToggle(title: L("crossfade_gapless"), subtitle: L("crossfade_gapless_desc"), key: PK.crossfadeGapless, defaultValue: true, settings: settings)
                }
                PrefToggle(title: L("skip_silence"), subtitle: L("skip_silence_desc"), key: PK.skipSilence, defaultValue: false, settings: settings)
                if settings.get(PK.skipSilence) ?? false {
                    PrefToggle(title: L("skip_silence_instant"), subtitle: L("skip_silence_instant_desc"), key: PK.skipSilenceInstant, defaultValue: false, settings: settings)
                }
                PrefToggle(title: L("seek_seconds_addup"), subtitle: L("seek_seconds_addup_description"), key: PK.seekExtraSeconds, defaultValue: false, settings: settings)
                Stepper(value: Binding(get: { Int(settings.get(PK.historyDuration) ?? 30) },
                                       set: { settings.set(PK.historyDuration, Float($0)) }), in: 5...240, step: 5) {
                    HStack {
                        Text(L("history_duration"))
                        Spacer()
                        Text("\(Int(settings.get(PK.historyDuration) ?? 30)) s").foregroundColor(.secondary)
                    }
                }
                PrefToggle(title: L("embed_lyrics_downloads"), subtitle: L("embed_lyrics_downloads_desc"), key: PK.embedLyricsInDownloads, defaultValue: false, settings: settings)
                Toggle(L("varispeed"), isOn: Binding(get: { player.pitchFollowsRate }, set: { player.setPitchFollowsRate($0) }))
                Toggle(L("play_over_other_audio"), isOn: Binding(
                    get: { !(settings.get(PK.audioFocusEnabled) ?? true) },
                    set: { settings.set(PK.audioFocusEnabled, !$0); player.applySessionCategory() }
                ))
            }
            Section(header: Text(L("sleep_timer"))) {
                Stepper(value: Binding(get: { Int(settings.get(PK.sleepTimerDefault) ?? 30) },
                                       set: { settings.set(PK.sleepTimerDefault, Float($0)) }), in: 5...180, step: 5) {
                    HStack {
                        Text(L("sleep_timer"))
                        Spacer()
                        Text("\(Int(settings.get(PK.sleepTimerDefault) ?? 30)) min").foregroundColor(.secondary)
                    }
                }
                PrefToggle(title: L("end_of_song"), key: PK.sleepTimerStopAfterCurrentSong, defaultValue: false, settings: settings)
                PrefToggle(title: L("fade"), key: PK.sleepTimerFadeOut, defaultValue: false, settings: settings)
                PrefToggle(title: L("ios_auto_sleep"), subtitle: L("sleep_timer_repeat_description"), key: PK.sleepTimerEnabled, defaultValue: false, settings: settings)
                if settings.get(PK.sleepTimerEnabled) ?? false {
                    PrefChoice(title: L("sleep_timer_repeat"), key: PK.sleepTimerRepeat, defaultValue: "daily",
                               options: [("daily", L("sleep_timer_daily")), ("weekdays", L("sleep_timer_weekdays")), ("weekends", L("sleep_timer_weekends"))],
                               settings: settings)
                    TimePrefRow(title: L("sleep_timer_start_time"), key: PK.sleepTimerStartTime, fallback: "22:00", settings: settings)
                    TimePrefRow(title: L("sleep_timer_end_time"), key: PK.sleepTimerEndTime, fallback: "06:00", settings: settings)
                }
            }
            Section(header: Text(L("queue"))) {
                PrefToggle(title: L("persistent_queue"), subtitle: L("persistent_queue_desc"), key: PK.persistentQueue, defaultValue: true, settings: settings)
                PrefToggle(title: L("auto_load_more"), subtitle: L("auto_load_more_desc"), key: PK.autoLoadMore, defaultValue: true, settings: settings)
                PrefToggle(title: L("similar_content"), subtitle: L("similar_content_desc"), key: PK.similarContent, defaultValue: true, settings: settings)
                PrefToggle(title: L("disable_load_more_when_repeat_all"), subtitle: L("disable_load_more_when_repeat_all_desc"),
                           key: PK.disableLoadMoreWhenRepeatAll, defaultValue: false, settings: settings)
                PrefToggle(title: L("auto_skip_next_on_error"), subtitle: L("auto_skip_next_on_error_desc"),
                           key: PK.autoSkipNextOnError, defaultValue: true, settings: settings)
                PrefToggle(title: L("shuffle_playlist_first"), subtitle: L("shuffle_playlist_first_desc"),
                           key: PK.shufflePlaylistFirst, defaultValue: false, settings: settings)
                PrefToggle(title: L("persistent_shuffle_title"), subtitle: L("persistent_shuffle_desc"),
                           key: PK.persistentShuffleAcrossQueues, defaultValue: false, settings: settings)
                PrefToggle(title: L("ios_auto_download_like"), key: PK.autoDownloadOnLike, defaultValue: false, settings: settings)
                PrefToggle(title: L("remember_shuffle_and_repeat"), key: PK.rememberShuffleAndRepeat, defaultValue: true, settings: settings)
                PrefToggle(title: L("prevent_duplicate_tracks_in_queue"), key: PK.preventDuplicateTracksInQueue, defaultValue: false, settings: settings)
            }
            Color.clear.frame(height: 1).listRowBackground(Color.clear).miniPlayerInset()
        }}
        .themedList()
        .listStyle(InsetGroupedListStyle())
        .navigationTitle(L("player_and_audio"))
    }
}

// MARK: - Контент

struct ContentSettingsScreen: View {
    @EnvironmentObject private var env: AppEnvironment
    @ObservedObject var settings: TypedStore

    var body: some View {
        List { ThemedRows {
            Section(header: Text(L("general"))) {
                PrefChoice(title: L("content_language"), key: PK.contentLanguage, defaultValue: "SYSTEM_DEFAULT",
                           options: [("SYSTEM_DEFAULT", L("system_default")), ("ru", "Русский"), ("en", "English"), ("de", "Deutsch"), ("es", "Español"), ("fr", "Français"), ("ja", "日本語"), ("ko", "한국어")], settings: settings)
                PrefChoice(title: L("content_country"), key: PK.contentCountry, defaultValue: "SYSTEM_DEFAULT",
                           options: [("SYSTEM_DEFAULT", L("system_default")), ("RU", "RU"), ("US", "US"), ("GB", "GB"), ("DE", "DE"), ("FR", "FR"), ("JP", "JP"), ("KR", "KR"), ("KZ", "KZ"), ("BY", "BY")], settings: settings)
                PrefToggle(title: L("hide_explicit"), key: PK.hideExplicit, defaultValue: false, settings: settings)
                PrefToggle(title: L("hide_video_songs"), key: PK.hideVideoSongs, defaultValue: false, settings: settings)
                PrefToggle(title: L("hide_youtube_shorts"), key: PK.hideYoutubeShorts, defaultValue: false, settings: settings)
                NavigationLink(destination: ProxySettingsScreen(settings: settings)) {
                    HStack {
                        Text(L("config_proxy"))
                        Spacer()
                        Text((settings.get(PK.proxyEnabled) ?? false) ? L("eq_on") : L("eq_off")).foregroundColor(.secondary)
                    }
                }
            }
            Section(header: Text(L("ios_artist"))) {
                PrefToggle(title: L("show_artist_description"), key: PK.showArtistDescription, defaultValue: true, settings: settings)
                PrefToggle(title: L("show_artist_subscriber_count"), key: PK.showArtistSubscriberCount, defaultValue: true, settings: settings)
                PrefToggle(title: L("show_artist_monthly_listeners"), key: PK.showMonthlyListeners, defaultValue: true, settings: settings)
            }
            Section(header: Text(L("lyrics"))) {
                NavigationLink(destination: LyricsSettingsScreen(settings: settings)) { Text(L("lyrics")) }
                NavigationLink(destination: AiSettingsScreen(settings: settings)) { Text(L("ai_lyrics_translation")) }
            }
            Section(header: Text(L("misc"))) {
                PrefToggle(title: L("randomize_home_order"), key: PK.randomizeHomeOrder, defaultValue: false, settings: settings)
                PrefToggle(title: L("show_wrapped_card"), key: PK.showWrappedCard, defaultValue: true, settings: settings)
                PrefChoice(title: L("top_length"), key: PK.topSize, defaultValue: "50",
                           options: ["10", "20", "50", "100"].map { ($0, $0) }, settings: settings)
            }
            Color.clear.frame(height: 1).listRowBackground(Color.clear).miniPlayerInset()
        }}
        .themedList()
        .listStyle(InsetGroupedListStyle())
        .navigationTitle(L("content"))
    }
}

// MARK: - Интеграции (Android: `settings/integrations`, `IntegrationScreen.kt`)

/// Строка интеграции как на Android: значок в плашке, название, подпись, галочка «подключено».
private func integrationRow<D: View>(_ title: String, _ symbol: String, _ subtitle: String, connected: Bool, _ destination: D) -> some View {
    NavigationLink(destination: destination) {
        HStack(spacing: 14) {
            Image(systemName: symbol)
                .font(.system(size: 17, weight: .medium))
                .foregroundColor(.accentColor)
                .frame(width: 38, height: 38)
                .background(RoundedRectangle(cornerRadius: 11, style: .continuous).fill(Color.accentColor.opacity(0.15)))
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.body.weight(.medium))
                Text(subtitle).font(.caption).foregroundColor(.secondary).lineLimit(2)
            }
            Spacer(minLength: 4)
            if connected { Image(systemName: "checkmark").font(.body.weight(.semibold)).foregroundColor(.accentColor) }
        }
        .padding(.vertical, 4)
    }
}

struct IntegrationsScreen: View {
    @EnvironmentObject private var env: AppEnvironment
    @ObservedObject var settings: TypedStore

    private var spotifyLinked: Bool { !(settings.get(PK.spotifySpDc) ?? "").isEmpty }
    private var yandexLinked: Bool { !(settings.get(PK.yandexAccessToken) ?? "").isEmpty }
    private var vkLinked: Bool { !(settings.get(PK.vkAccessToken) ?? "").isEmpty }
    private var lastfmLinked: Bool { !(settings.get(PK.lastfmSession) ?? "").isEmpty }

    var body: some View {
        List { ThemedRows {
            Section(header: Text(L("general"))) {
                integrationRow(L("music_sources"), "music.note.list", L("ios_integrations_sources_desc"), connected: false, MusicSourcesScreen())
                integrationRow("Spotify", "music.note", L("integration_spotify_description"), connected: spotifyLinked,
                               SpotifyAccountScreen(settings: settings))
                integrationRow(L("yandex_music"), "y.circle", L("integration_yandex_description"), connected: yandexLinked,
                               YandexAccountScreen(settings: settings))
                integrationRow(L("vk_music"), "music.note.house", L("integration_vk_description"), connected: vkLinked,
                               VkAccountScreen(settings: settings))
                integrationRow(L("listen_together"), "person.2.wave.2", L("ios_listen_together_desc"), connected: ListenTogetherClient.shared.roomState != nil,
                               ListenTogetherSettingsScreen(settings: settings))
                integrationRow("YouTube Music", "play.rectangle", L("integration_youtube_description"), connected: YouTubeAuth.isLoggedIn, YouTubeLoginScreen())
                integrationRow("SoundCloud", "cloud", L("integration_soundcloud_description"), connected: false, SoundCloudImportScreen())
                integrationRow("Last.fm", "dot.radiowaves.up.forward", L("ios_lastfm_genres_desc"), connected: lastfmLinked,
                               LastFMSettingsScreen(settings: settings))
            }
            Section {
                integrationRow(L("import_playlist"), "square.and.arrow.down.on.square", L("import_no_download"), connected: false,
                               ImportPlaylistScreen())
                // «Статистика»: итоги месяца и числа приложения (Android 2.3.0).
                integrationRow(L("app_stats_title"), "chart.bar", L("app_stats_desc"), connected: false, AppStatsScreen())
            }
            Color.clear.frame(height: 1).listRowBackground(Color.clear).miniPlayerInset()
        }}
        .themedList()
        .listStyle(InsetGroupedListStyle())
        .navigationTitle(L("integrations"))
    }
}

/// Шапка экрана аккаунта: большой значок, название, состояние.
private func accountHeader(_ symbol: String, _ title: String, _ status: String, connected: Bool) -> some View {
    VStack(spacing: 8) {
        Image(systemName: symbol).font(.system(size: 34, weight: .medium)).foregroundColor(.accentColor)
            .frame(width: 76, height: 76)
            .background(Circle().fill(Color.accentColor.opacity(0.15)))
        Text(title).font(.title3.weight(.bold))
        Text(status).font(.subheadline).foregroundColor(connected ? .accentColor : .secondary)
    }
    .frame(maxWidth: .infinity)
    .padding(.vertical, 10)
    .listRowBackground(Color.clear)
}

struct SpotifyAccountScreen: View {
    @EnvironmentObject private var env: AppEnvironment
    @ObservedObject var settings: TypedStore
    @State private var showLogin = false
    @State private var confirmLogout = false
    private var linked: Bool { !(settings.get(PK.spotifySpDc) ?? "").isEmpty }

    var body: some View {
        List { ThemedRows {
            accountHeader("music.note", "Spotify", linked ? (settings.get(PK.spotifyUsername) ?? L("vk_connected")) : L("spotify_login_description"), connected: linked)
            Section {
                if linked {
                    PrefToggle(title: L("spotify_sync_likes"), key: PK.spotifySyncLikes, defaultValue: true, settings: settings)
                } else {
                    Button(action: { showLogin = true }) { Label(L("spotify_login"), systemImage: "person.crop.circle.badge.plus") }
                }
            }
            if linked {
                AccountCommonSection(source: .SPOTIFY)
                Section {
                    NavigationLink(destination: SpotifyPreloadScreen()) {
                        Label(L("spotify_preload_songs"), systemImage: "arrow.down.circle")
                    }
                }
                Section(header: Text(L("account_section_account"))) {
                    Button(L("login_switch_account")) { showLogin = true }
                    Button(L("action_logout")) { confirmLogout = true }.foregroundColor(.red)
                }
            }
        }}
        .themedList()
        .listStyle(InsetGroupedListStyle())
        .listMiniPlayerSpace()
        .navigationTitle("Spotify")
        .navigationBarTitleDisplayMode(.inline)
        .sheet(isPresented: $showLogin) { SpotifyLoginScreen().environmentObject(env) }
        .confirmationDialog(L("ios_spotify_logout_confirm"), isPresented: $confirmLogout, titleVisibility: .visible) {
            Button(L("action_logout"), role: .destructive) {
                let tokens = env.spotifyTokens
                Task {
                    await tokens.logout()
                    await MainActor.run { MainAccount.shared.didUnlink(.SPOTIFY) }
                }
            }
            Button(L("cancel"), role: .cancel) {}
        }
    }
}

struct YandexAccountScreen: View {
    @EnvironmentObject private var env: AppEnvironment
    @ObservedObject var settings: TypedStore
    @State private var showLogin = false
    private var linked: Bool { !(settings.get(PK.yandexAccessToken) ?? "").isEmpty }

    var body: some View {
        List { ThemedRows {
            accountHeader("y.circle", L("yandex_music"), linked ? (settings.get(PK.yandexUsername) ?? L("vk_connected")) : L("integration_yandex_description"), connected: linked)
            if linked {
                AccountCommonSection(source: .YANDEX)
                Section(header: Text(L("account_section_account"))) {
                    Button(L("login_switch_account")) { showLogin = true }
                    Button(L("ios_yandex_logout")) {
                        settings.set(PK.yandexAccessToken, nil)
                        settings.set(PK.yandexUid, nil)
                        settings.set(PK.yandexUsername, nil)
                        env.spotify.yandex?.logout()
                        MainAccount.shared.didUnlink(.YANDEX)
                    }
                    .foregroundColor(.red)
                }
            } else {
                Section {
                    Button(action: { showLogin = true }) { Label(L("yandex_login"), systemImage: "person.crop.circle.badge.plus") }
                }
            }
        }}
        .themedList()
        .listStyle(InsetGroupedListStyle())
        .listMiniPlayerSpace()
        .navigationTitle(L("yandex_music"))
        .navigationBarTitleDisplayMode(.inline)
        .sheet(isPresented: $showLogin) { YandexLoginScreen().environmentObject(env) }
    }
}

struct VkAccountScreen: View {
    @EnvironmentObject private var env: AppEnvironment
    @ObservedObject var settings: TypedStore
    private var linked: Bool { !(settings.get(PK.vkAccessToken) ?? "").isEmpty }

    var body: some View {
        List { ThemedRows {
            accountHeader("music.note.house", L("vk_music"), linked ? L("vk_connected") : L("integration_vk_description"), connected: linked)
            if linked {
                AccountCommonSection(source: .VK)
                if let choices = env.spotify.vkCatalog?.choices {
                    VkExclusionsLink(choices: choices)
                }
                Section(header: Text(L("account_section_account"))) {
                    NavigationLink(destination: VkLoginScreen()) { Text(L("login_switch_account")) }
                    Button(L("ios_vk_logout")) {
                        settings.set(PK.vkAccessToken, nil)
                        settings.set(PK.vkUserId, nil)
                        env.spotify.vkCatalog?.invalidate()
                        MainAccount.shared.didUnlink(.VK)
                    }
                    .foregroundColor(.red)
                }
            } else {
                Section {
                    NavigationLink(destination: VkLoginScreen()) { Label(L("vk_login"), systemImage: "person.crop.circle.badge.plus") }
                }
            }
        }}
        .themedList()
        .listStyle(InsetGroupedListStyle())
        .listMiniPlayerSpace()
        .navigationTitle(L("vk_music"))
        .navigationBarTitleDisplayMode(.inline)
    }
}

// MARK: - Конфиденциальность

struct PrivacySettingsScreen: View {
    @ObservedObject var settings: TypedStore
    @EnvironmentObject private var friends: FriendsHub
    @State private var confirmClear = false
    @State private var clearingListen = false

    var body: some View {
        List { ThemedRows {
            Section(header: Text(L("listen_history"))) {
                PrefToggle(title: L("pause_listen_history"), key: PK.pauseListenHistory, defaultValue: false, settings: settings)
                Button(L("clear_listen_history")) { clearingListen = true; confirmClear = true }.foregroundColor(.red)
            }
            Section(header: Text(L("search_history"))) {
                PrefToggle(title: L("pause_search_history"), key: PK.pauseSearchHistory, defaultValue: false, settings: settings)
                Button(L("clear_search_history")) { clearingListen = false; confirmClear = true }.foregroundColor(.red)
            }
            if friends.hasProfile {
                Section(header: Text(L("friends_title"))) {
                    NavigationLink(destination: MyProfileScreen()) { Text(L("ios_friends_my_profile")) }
                }
            }
        }}
        .themedList()
        .listStyle(InsetGroupedListStyle())
        .listMiniPlayerSpace()
        .navigationTitle(L("privacy"))
        .confirmationDialog(clearingListen ? L("clear_listen_history") : L("clear_search_history"),
                            isPresented: $confirmClear, titleVisibility: .visible) {
            Button(clearingListen ? L("clear_listen_history") : L("clear_search_history"), role: .destructive) {
                let lib = AppEnvironment.shared.library
                if clearingListen { lib.clearListenHistory() } else { lib.clearSearchHistory() }
            }
            Button(L("cancel"), role: .cancel) {}
        } message: {
            Text(clearingListen ? L("clear_listen_history_confirm") : L("clear_search_history_confirm"))
        }
    }
}

// MARK: - Сообщения (Android: `settings/messages`, SharedPreferences `chat`)

struct MessagesSettingsScreen: View {
    @ObservedObject var chat: TypedStore
    @State private var query = ""

    var body: some View {
        List { ThemedRows {
            Section(header: Text(L("chat_quick_reaction")), footer: Text(L("settings_messages_quick_desc"))) {
                TextField(L("chat_reactions_search"), text: $query).disableAutocorrection(true)
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 42), spacing: 4)], spacing: 6) {
                    ForEach(ReactionCatalog.search(query), id: \.self) { e in
                        Button(action: { chat.setString(e, for: "quickReaction") }) {
                            ReactionGlyph(key: e, size: 28)
                                .frame(width: 44, height: 44)
                                .background(Circle().fill(ReactionCatalog.quick(chat) == e ? Color.accentColor.opacity(0.35) : Color.clear))
                        }
                        .buttonStyle(PlainButtonStyle())
                    }
                }
                .padding(.vertical, 6)
            }
            Section {
                Toggle(L("chat_notify"), isOn: Binding(get: { chat.bool("notify") ?? true }, set: { chat.setBool($0, for: "notify") }))
            }
        }}
        .themedList()
        .listStyle(InsetGroupedListStyle())
        .listMiniPlayerSpace()
        .navigationTitle(L("settings_messages"))
    }

}

// MARK: - Хранилище

struct StorageSettingsScreen: View {
    @EnvironmentObject private var downloads: DownloadManager
    @EnvironmentObject private var env: AppEnvironment
    private var settings: TypedStore { env.prefs.settings }
    @State private var confirmClear = false
    @State private var confirmClearSongCache = false
    @State private var confirmClearImageCache = false
    @State private var imageBytes = 0
    @State private var songCacheBytes = 0

    private static let cacheFolders = ["hls_stream", "soulseek", "qobuz"]
    private static let cacheSizes: [(Int, String)] = [(128, "128 MB"), (256, "256 MB"), (512, "512 MB"), (1024, "1 GB"), (2048, "2 GB"), (4096, "4 GB"), (-1, L("unlimited"))]

    var body: some View {
        List { ThemedRows {
            Section(header: Text(L("downloaded_songs"))) {
                HStack {
                    Text(L("downloaded_songs"))
                    Spacer()
                    Text(ByteCountFormatter.string(fromByteCount: Int64(downloads.totalBytes), countStyle: .file)).foregroundColor(.secondary)
                }
                PrefToggle(title: L("ios_auto_download_like"), key: PK.autoDownloadOnLike, defaultValue: false, settings: settings)
                Button(L("clear_all_downloads")) { confirmClear = true }
                    .foregroundColor(.red)
                    .disabled(downloads.totalBytes == 0)
            }
            Section(header: Text(L("song_cache"))) {
                HStack {
                    Text(L("song_cache"))
                    Spacer()
                    Text(ByteCountFormatter.string(fromByteCount: Int64(songCacheBytes), countStyle: .file)).foregroundColor(.secondary)
                }
                PrefToggle(title: L("enable_song_cache"), subtitle: L("enable_song_cache_desc"), key: PK.enableSongCache, defaultValue: true, settings: settings)
                Picker(L("max_song_cache_size"), selection: Binding(
                    get: { settings.get(PK.maxSongCacheSize) ?? 1024 },
                    set: { settings.set(PK.maxSongCacheSize, $0) }
                )) {
                    ForEach(Self.cacheSizes, id: \.0) { value, label in
                        Text(label).tag(value)
                    }
                }
                Button(L("clear_song_cache")) { confirmClearSongCache = true }
                    .foregroundColor(.red)
                    .disabled(songCacheBytes == 0)
            }
            Section(header: Text(L("pre_cache"))) {
                Picker(L("pre_cache_track_count"), selection: Binding(
                    get: { settings.get(PK.preCacheTracks) ?? 2 },
                    set: { settings.set(PK.preCacheTracks, $0) }
                )) {
                    Text(L("pre_cache_off")).tag(0)
                    ForEach([1, 2, 3, 5, 10], id: \.self) { count in
                        Text(L("pre_cache_count", count)).tag(count)
                    }
                }
                PrefToggle(title: L("pre_cache_only_wifi"), subtitle: L("pre_cache_only_wifi_desc"), key: PK.preCacheOnlyWifi, defaultValue: false, settings: settings)
            }
            Section(header: Text(L("image_cache"))) {
                HStack {
                    Text(L("image_cache"))
                    Spacer()
                    Text(ByteCountFormatter.string(fromByteCount: Int64(imageBytes), countStyle: .file)).foregroundColor(.secondary)
                }
                Picker(L("max_image_cache_size"), selection: Binding(
                    get: { settings.get(PK.maxImageCacheSize) ?? 512 },
                    set: {
                        settings.set(PK.maxImageCacheSize, $0)
                        if let dc = ImagePipeline.shared.configuration.dataCache as? DataCache, $0 > 0 {
                            dc.sizeLimit = $0 * 1024 * 1024
                        }
                    }
                )) {
                    ForEach(Self.cacheSizes, id: \.0) { value, label in
                        Text(label).tag(value)
                    }
                }
                Button(L("clear_image_cache")) { confirmClearImageCache = true }
                    .foregroundColor(.red)
            }
        }}
        .themedList()
        .listStyle(InsetGroupedListStyle())
        .listMiniPlayerSpace()
        .navigationTitle(L("storage"))
        .onAppear(perform: reloadSizes)
        .confirmationDialog(L("clear_all_downloads"), isPresented: $confirmClear, titleVisibility: .visible) {
            Button(L("ios_delete"), role: .destructive) { downloads.removeAll() }
            Button(L("cancel"), role: .cancel) {}
        }
        .confirmationDialog(L("clear_song_cache"), isPresented: $confirmClearSongCache, titleVisibility: .visible) {
            Button(L("clear_song_cache"), role: .destructive) {
                let fm = FileManager.default
                let caches = fm.urls(for: .cachesDirectory, in: .userDomainMask)[0]
                for folder in Self.cacheFolders {
                    try? fm.removeItem(at: caches.appendingPathComponent(folder))
                }
                songCacheBytes = 0
            }
            Button(L("cancel"), role: .cancel) {}
        } message: { Text(L("clear_song_cache_dialog")) }
        .confirmationDialog(L("clear_image_cache"), isPresented: $confirmClearImageCache, titleVisibility: .visible) {
            Button(L("clear_image_cache"), role: .destructive) {
                ImagePipeline.shared.cache.removeAll()
                (ImagePipeline.shared.configuration.dataCache as? DataCache)?.removeAll()
                URLCache.shared.removeAllCachedResponses()
                imageBytes = 0
            }
            Button(L("cancel"), role: .cancel) {}
        } message: { Text(L("clear_image_cache_dialog")) }
    }

    private func reloadSizes() {
        imageBytes = ((ImagePipeline.shared.configuration.dataCache as? DataCache)?.totalSize ?? 0) + URLCache.shared.currentDiskUsage
        DispatchQueue.global(qos: .utility).async {
            let fm = FileManager.default
            let caches = fm.urls(for: .cachesDirectory, in: .userDomainMask)[0]
            var total = 0
            for folder in Self.cacheFolders {
                let url = caches.appendingPathComponent(folder)
                guard let enumerator = fm.enumerator(at: url, includingPropertiesForKeys: [.fileSizeKey], options: [.skipsHiddenFiles]) else { continue }
                for case let fileURL as URL in enumerator {
                    total += (try? fileURL.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
                }
            }
            DispatchQueue.main.async { songCacheBytes = total }
        }
    }
}

// MARK: - О приложении и обновления

struct AboutScreen: View {
    @StateObject private var checker = UpdateChecker()

    private var version: String {
        let v = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "?"
        let b = Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "?"
        return "\(v) (\(b))"
    }

    var body: some View {
        List { ThemedRows {
            Section {
                HStack {
                    Text("Drxwnify")
                    Spacer()
                    Text(version).foregroundColor(.secondary)
                }
            }
            Section(header: Text(L("app_update_title"))) {
                switch checker.state {
                case .idle, .checking:
                    HStack { Text(L("ios_update_checking")); Spacer(); ProgressView() }
                case .upToDate:
                    Text(L("ios_update_latest"))
                case .available(let tag, let url):
                    Button(action: { UIApplication.shared.open(url) }) {
                        Label(L("ios_update_available", tag), systemImage: "arrow.down.circle.fill")
                    }
                case .failed:
                    Button(L("retry")) { checker.check() }
                }
            }
            Section(header: Text(L("about_qr_title")), footer: Text(L("about_qr_hint"))) {
                HStack {
                    Spacer()
                    QRCodeView(text: UpdateChecker.releasesPage.absoluteString, size: 164)
                    Spacer()
                }
                .padding(.vertical, 6)
            }
            Section(header: Text(L("ios_developer"))) {
                HStack {
                    Text("DrxwnSlvt")
                    Spacer()
                    Button("GitHub") { UIApplication.shared.open(URL(string: "https://github.com/slvx666")!) }
                        .buttonStyle(BorderlessButtonStyle())
                }
                Button(action: { UIApplication.shared.open(URL(string: "https://github.com/slvx666/DRXWNIFY")!) }) {
                    Label(L("about_source_code"), systemImage: "chevron.left.forwardslash.chevron.right")
                }
                Button(action: { UIApplication.shared.open(URL(string: "https://drxwnify.pages.dev/")!) }) {
                    Label(L("ios_website"), systemImage: "globe")
                }
                Button(action: { UIApplication.shared.open(URL(string: "https://github.com/slvx666/DRXWNIFY/blob/master/LICENSE")!) }) {
                    Label(L("about_license"), systemImage: "doc.plaintext")
                }
            }
            Section {
                NavigationLink(destination: ChangelogScreen()) {
                    Label(L("changelog"), systemImage: "doc.text")
                }
                Button(action: { UIApplication.shared.open(UpdateChecker.releasesPage) }) {
                    Label("iOS Releases", systemImage: "link")
                }
            }
        }}
        .themedList()
        .listStyle(InsetGroupedListStyle())
        .listMiniPlayerSpace()
        .navigationTitle(L("about"))
        .onAppear { if case .idle = checker.state { checker.check() } }
    }
}

/// Проверка обновлений (SYS-3xx): на iOS нельзя ставить самим, поэтому — версия с GitHub и ссылка на релиз.
final class UpdateChecker: ObservableObject {
    enum State { case idle, checking, upToDate, available(String, URL), failed }

    static let releasesPage = URL(string: "https://github.com/slvx666/drxwnify_IOS/releases")!
    private static let latestAPI = URL(string: "https://api.github.com/repos/slvx666/drxwnify_IOS/releases/latest")!

    @Published private(set) var state: State = .idle

    func check() {
        state = .checking
        var request = URLRequest(url: Self.latestAPI)
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        request.timeoutInterval = 15
        URLSession.shared.dataTask(with: request) { [weak self] data, _, _ in
            var next: State = .failed
            if let data = data,
               let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
               let tag = json["tag_name"] as? String {
                let remote = tag.hasPrefix("v") ? String(tag.dropFirst()) : tag
                let local = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "0"
                if Self.isNewer(remote, than: local) {
                    let page = (json["html_url"] as? String).flatMap(URL.init(string:)) ?? Self.releasesPage
                    next = .available(remote, page)
                } else {
                    next = .upToDate
                }
            }
            DispatchQueue.main.async { self?.state = next }
        }.resume()
    }

    static func isNewer(_ a: String, than b: String) -> Bool {
        let x = a.split(separator: ".").map { Int($0) ?? 0 }
        let y = b.split(separator: ".").map { Int($0) ?? 0 }
        for i in 0..<max(x.count, y.count) {
            let l = i < x.count ? x[i] : 0
            let r = i < y.count ? y[i] : 0
            if l != r { return l > r }
        }
        return false
    }
}

// MARK: - Last.fm

struct LastFMSettingsScreen: View {
    @EnvironmentObject private var env: AppEnvironment
    @ObservedObject var settings: TypedStore
    @State private var username = ""
    @State private var password = ""
    @State private var working = false
    @State private var error: String?

    var body: some View {
        List { ThemedRows {
            if !LastFM.isConfigured {
                Text(L("ios_lastfm_no_key")).foregroundColor(.secondary)
            } else if let name = settings.get(PK.lastfmUsername), !(settings.get(PK.lastfmSession) ?? "").isEmpty {
                Section {
                    HStack { Text(L("ios_account")); Spacer(); Text(name).foregroundColor(.secondary) }
                    Button(L("action_logout")) { env.lastfm.logout() }.foregroundColor(.red)
                }
                Section {
                    PrefToggle(title: L("ios_lastfm_scrobble"), key: PK.lastfmScrobblingEnable, defaultValue: true, settings: settings)
                    PrefToggle(title: L("ios_lastfm_now_playing"), key: PK.lastfmUseNowPlaying, defaultValue: true, settings: settings)
                    PrefToggle(title: L("ios_lastfm_send_likes"), key: PK.lastfmUseSendLikes, defaultValue: false, settings: settings)
                }
            } else {
                Section(footer: Text(error ?? L("ios_lastfm_login_hint")).foregroundColor(error == nil ? .secondary : .red)) {
                    TextField(L("ios_lastfm_username"), text: $username).autocapitalization(.none).disableAutocorrection(true)
                    SecureField(L("ios_lastfm_password"), text: $password)
                    Button(action: login) {
                        HStack { Text(L("ios_lastfm_login")); if working { Spacer(); ProgressView() } }
                    }
                    .disabled(username.isEmpty || password.isEmpty || working)
                }
            }
        }}
        .themedList()
        .listStyle(InsetGroupedListStyle())
        .listMiniPlayerSpace()
        .navigationTitle("Last.fm")
    }

    private func login() {
        working = true
        error = nil
        let lf = env.lastfm, u = username, p = password
        Task {
            do {
                try await lf.login(username: u, password: p)
                await MainActor.run { working = false; password = "" }
            } catch {
                await MainActor.run { working = false; self.error = error.localizedDescription }
            }
        }
    }
}


/// Время «ЧЧ:ММ» в строковом ключе (формат Android).
struct TimePrefRow: View {
    let title: String
    let key: PrefKey<String>
    let fallback: String
    @ObservedObject var settings: TypedStore

    private var date: Binding<Date> {
        Binding(get: {
            let p = (settings.get(key) ?? fallback).split(separator: ":").compactMap { Int($0) }
            return Calendar.current.date(bySettingHour: p.first ?? 22, minute: p.count > 1 ? p[1] : 0, second: 0, of: Date()) ?? Date()
        }, set: { d in
            let c = Calendar.current.dateComponents([.hour, .minute], from: d)
            settings.set(key, String(format: "%02d:%02d", c.hour ?? 0, c.minute ?? 0))
        })
    }

    var body: some View {
        DatePicker(title, selection: date, displayedComponents: .hourAndMinute)
    }
}

/// «Качество и скорость звука» (Android `sourcePickMode`): Авто, Скорость, Качество — строки с галочкой и пояснением.
struct SourcePickSection: View {
    @ObservedObject var settings: TypedStore

    private static let modes: [(String, String)] = [("AUTO", "source_pick_auto"), ("SPEED", "source_pick_speed"), ("QUALITY", "source_pick_quality")]

    var body: some View {
        Section(header: Text(L("source_pick_mode"))) {
            ForEach(Self.modes, id: \.0) { value, key in
                Button(action: { settings.set(PK.sourcePickMode, value) }) {
                    HStack(alignment: .top, spacing: 12) {
                        VStack(alignment: .leading, spacing: 3) {
                            let parts = L(key).split(separator: ":", maxSplits: 1).map { String($0).trimmingCharacters(in: .whitespaces) }
                            Text(parts.first ?? "").foregroundColor(.primary)
                            if parts.count > 1 { Text(parts[1]).font(.caption).foregroundColor(.secondary) }
                        }
                        Spacer()
                        if (settings.get(PK.sourcePickMode) ?? "AUTO") == value {
                            Image(systemName: "checkmark").foregroundColor(.accentColor).font(.body.weight(.semibold))
                        }
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(PlainButtonStyle())
            }
        }
    }
}

/// Экран «YouTube Music» заменён на полноценный `YouTubeLoginScreen` с авторизацией и профилем.


// MARK: - Список изменений (Android `ChangelogScreen.kt`)

struct ChangelogScreen: View {
    private let entries: [(String, String)] = [
        ("2.3.0", L("changelog_2_3_0")),
        ("2.2.5", L("changelog_2_2_5")),
        ("2.2.4", L("changelog_2_2_4")),
        ("2.2.3", L("changelog_2_2_3")),
        ("2.2.2", L("changelog_2_2_2")),
        ("2.2.1", L("changelog_2_2_1")),
        ("2.2.0", L("changelog_2_2_0")),
        ("2.1.5", L("changelog_2_1_5")),
        ("2.1.4", L("changelog_2_1_4")),
        ("2.1.2", L("changelog_2_1_2")),
        ("2.1.0", L("changelog_2_1_0")),
        ("2.0.2", L("changelog_2_0_2")),
        ("2.0.1", L("changelog_2_0_1")),
        ("2.0.0", L("changelog_2_0_0")),
        ("1.6.0", L("changelog_1_6_0")),
        ("1.5.0", L("changelog_1_5_0")),
        ("1.4.0", L("changelog_1_4_0")),
        ("1.3.0", L("changelog_1_3_0")),
        ("1.1.0", L("changelog_1_1_0")),
        ("1.0.0", L("changelog_1_0_0")),
    ]

    var body: some View {
        List { ThemedRows {
            ForEach(entries.filter { !$0.1.isEmpty && !$0.1.hasPrefix("changelog_") }, id: \.0) { version, text in
                Section(header: Text("v\(version)")) {
                    VStack(alignment: .leading, spacing: 6) {
                        ForEach(Array(text.components(separatedBy: "\n").enumerated()), id: \.offset) { _, raw in
                            let line = raw.trimmingCharacters(in: .whitespaces)
                            if !line.isEmpty {
                                changelogLine(line)
                            }
                        }
                    }
                    .padding(.vertical, 2)
                }
            }
            Color.clear.frame(height: 1).listRowBackground(Color.clear).miniPlayerInset()
        }}
        .themedList()
        .listStyle(InsetGroupedListStyle())
        .navigationTitle(L("changelog"))
        .navigationBarTitleDisplayMode(.inline)
    }

    @ViewBuilder private func changelogLine(_ line: String) -> some View {
        if line.hasPrefix("### ") {
            Text(String(line.dropFirst(4)))
                .font(.subheadline.weight(.semibold))
                .foregroundColor(.accentColor)
                .padding(.top, 4)
        } else {
            let cleaned = line
                .replacingOccurrences(of: "__", with: "")
                .replacingOccurrences(of: "**", with: "")
            let bullet: String = {
                if cleaned.hasPrefix("* ") { return "• " + cleaned.dropFirst(2) }
                if cleaned.hasPrefix("- ") { return "• " + cleaned.dropFirst(2) }
                return cleaned
            }()
            Text(bullet)
                .font(.footnote)
                .foregroundColor(.primary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}
