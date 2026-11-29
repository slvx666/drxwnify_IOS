import SwiftUI

#if DEBUG
/// Запрос меню трека для автоматического маршрута `DRX_SCREEN`.
struct TrackMenuRequest: Identifiable {
    let id = UUID()
    let track: Track
    /// Пункт «Удалить из плейлиста / истории» в контексте экрана (как `SongMenu` на Android).
    var removeTitle: String? = nil
    var onRemove: (() -> Void)? = nil
}

/// Отладочный лист для скриншотов; рабочий интерфейс использует `TrackMenuItems` в системных меню.
struct DebugTrackMenuSheet: View {
    let track: Track
    /// Трек сейчас играет: показывать «Изменить версию трека».
    var isCurrent = false
    /// Переход к альбому или исполнителю (лист закрывается, экран открывает вызывающий).
    let navigate: (AppLinks.Target) -> Void
    var addToPlaylist: (() -> Void)?
    var changeVersion: (() -> Void)?
    var removeTitle: String? = nil
    var onRemove: (() -> Void)? = nil

    @EnvironmentObject private var env: AppEnvironment
    @EnvironmentObject private var player: PlayerController
    @EnvironmentObject private var likes: LikeManager
    @EnvironmentObject private var downloads: DownloadManager
    @ObservedObject private var blocked = BlockedTracks.shared
    @Environment(\.presentationMode) private var presentation
    @State private var sending = false
    @State private var showInfo = false
    @State private var showAudio = false
    @State private var showVersion = false
    @State private var exportURLs: [URL] = []
    @State private var showEq = false
    @State private var showClip = false
    @State private var showSpectrum = false

    var body: some View {
        ScrollView {
            VStack(spacing: 10) {
                Capsule().fill(Color.secondary.opacity(0.5)).frame(width: 36, height: 4).padding(.top, 8)
                header
                if !isCurrent {
                    group {
                        item(L("add_to_queue"), "text.append") { player.addToQueue([track]); close() }
                        item(L("queue_play_next"), "text.insert") { player.playNext([track]); close() }
                    }
                }
                group {
                    downloadItem
                    // Android «Перейти к расположению» (папка скачанного файла): на iOS файл сохраняется в «Файлы», куда выберешь.
                    if downloads.isDownloaded(track.id) {
                        item(L("ios_save_to_files"), "folder") {
                            exportURLs = downloads.exportCopies([track])
                        }
                    }
                    item(L(likeKey), isLiked ? "heart.slash" : "heart") { likes.toggle(track) }
                    item(L("add_to_playlist"), "text.badge.plus") { close(then: addToPlaylist) }
                    item(L("track_info"), "info.circle", subtitle: L("details_desc")) { showInfo = true }
                    item(L("spectrum_full"), "waveform.path.ecg") { showSpectrum = true }
                    item(L("share"), "arrowshape.turn.up.right") { sending = true }
                    if ListenTogetherClient.shared.roomState != nil {
                        item(L("ios_listen_together_suggest"), "person.2.wave.2") {
                            let ti = TrackInfo(
                                id: track.id,
                                title: track.title,
                                artist: track.artistNames,
                                album: track.albumName,
                                duration: Int64(track.durationMs),
                                thumbnail: track.artworkUrl
                            )
                            if ListenTogetherClient.shared.role == .host {
                                player.play([track], startIndex: 0)
                            } else {
                                ListenTogetherClient.shared.suggestTrack(ti)
                            }
                            close()
                        }
                    }
                    item(L("video_clip_download"), "film", subtitle: L("video_clip_download_desc")) { showClip = true }
                }
                if isCurrent {
                    group {
                        item(L("add_to_queue"), "text.append") { player.addToQueue([track]); close() }
                        item(L("queue_play_next"), "text.insert") { player.playNext([track]); close() }
                    }
                }
                group {
                    ForEach(track.artists.filter { !($0.id ?? "").isEmpty }, id: \.self) { a in
                        item(L("view_artist"), "person", subtitle: a.name) {
                            go(AppLinks.Target(kind: .artist, id: a.id ?? "", title: a.name, by: nil))
                        }
                    }
                    if let albumId = track.albumId, !albumId.isEmpty, track.catalogId != nil {
                        item(L("view_album"), "square.stack", subtitle: track.albumName) {
                            go(AppLinks.Target(kind: .album, id: albumId, title: track.albumName, by: nil))
                        }
                    }
                    // Трек ВК без альбома или страницы исполнителя (загрузка): ищется официальный релиз (Android 2.3.0).
                    if VkIds.fullId(track.catalogId) != nil {
                        if (track.albumId ?? "").isEmpty {
                            item(L("view_album"), "square.stack", subtitle: vkLooking == "album" ? L("vk_go_finding_album") : (vkMissing.contains("album") ? L("vk_go_album_not_found") : nil)) { vkGo(album: true) }
                        }
                        if !track.artists.contains(where: { !($0.id ?? "").isEmpty }) {
                            item(L("view_artist"), "person", subtitle: vkLooking == "artist" ? L("vk_go_finding_artist") : (vkMissing.contains("artist") ? L("vk_go_artist_not_found") : track.artistNames)) { vkGo(album: false) }
                        }
                    }
                }
                group {
                    item(L("start_radio"), "dot.radiowaves.left.and.right") {
                        player.play([track], title: L("radio"), origin: .album)
                        close()
                    }
                    item(L(isBlocked ? "ios_unblock" : "ios_block"), isBlocked ? "checkmark.circle" : "nosign") {
                        blocked.set([track], blocked: !isBlocked)
                        close()
                    }
                    if let title = removeTitle, let remove = onRemove {
                        item(title, "minus.circle") { remove(); close() }
                    }
                }
                if isCurrent {
                    group {
                        item(L("track_version"), "arrow.triangle.2.circlepath", subtitle: L("track_version_desc")) {
                            if let change = changeVersion { close(then: change) } else { showVersion = true }
                        }
                        item(L("equalizer"), "slider.vertical.3", subtitle: L("equalizer_desc")) { showEq = true }
                        item(L("advanced"), "slider.horizontal.3", subtitle: L("advanced_desc")) { showAudio = true }
                    }
                }
            }
            .padding(.horizontal, 14)
            .padding(.bottom, 20)
        }
        .background(AppTheme.rowBackground.ignoresSafeArea())
        .sheet(isPresented: $sending) {
            SendTracksSheet(tracks: [track], addToPlaylist: addToPlaylist.map { add in { close(then: add) } })
                .environmentObject(env).environmentObject(downloads)
                .modifier(MediumSheet())
                .modifier(ThemedRoot(theme: AppTheme.current))
        }
        .background(EmptyView().sheet(isPresented: $showInfo) {
            TrackInfoScreen(track: track, isCurrent: isCurrent).environmentObject(player).environmentObject(downloads).themedSheet()
        })
        .background(EmptyView().sheet(isPresented: $showSpectrum) {
            SpectrumSheet(track: track).environmentObject(downloads).environmentObject(player).themedSheet()
        })
        .background(EmptyView().sheet(isPresented: $showAudio) {
            AudioControlSheet().environmentObject(player).themedSheet().modifier(MediumSheet())
        })
        .background(EmptyView().sheet(isPresented: $showClip) {
            VideoClipSheet(track: track).themedSheet()
        })
        .background(EmptyView().sheet(isPresented: $showEq) {
            EqualizerSheet().environmentObject(player).themedSheet()
        })
        .background(EmptyView().sheet(isPresented: $showVersion) {
            SourcePickerScreen().environmentObject(env).environmentObject(player).themedSheet()
        })
        .background(EmptyView().sheet(isPresented: Binding(get: { !exportURLs.isEmpty }, set: { if !$0 { exportURLs = [] } })) {
            ExportToFiles(urls: exportURLs)
        })
        .onAppear { likes.refresh([track]) }
    }

    private var isBlocked: Bool { blocked.isBlocked(track) }

    /// Что ищется для трека ВК («album»/«artist») и что не нашлось.
    @State private var vkLooking: String?
    @State private var vkMissing = Set<String>()

    private func vkGo(album: Bool) {
        guard vkLooking == nil, let catalog = env.spotify.vkCatalog, let id = track.catalogId else { return }
        vkLooking = album ? "album" : "artist"
        let t = track
        Task {
            let r = await catalog.release(trackId: id, title: t.title, artist: t.artists.first?.name ?? "", durationMs: t.durationMs)
            await MainActor.run {
                vkLooking = nil
                if album, let a = r?.albumId {
                    go(AppLinks.Target(kind: .album, id: a, title: r?.albumName, by: nil))
                } else if !album, let a = r?.artistId {
                    go(AppLinks.Target(kind: .artist, id: a, title: r?.artistName, by: nil))
                } else {
                    vkMissing.insert(album ? "album" : "artist")
                }
            }
        }
    }

    /// «Добавить в Spotify / Яндекс Музыку» по основному аккаунту, как на Android.
    private var likeKey: String {
        if env.spotify.vkIsSource { return isLiked ? "like_remove_vk" : "like_add_vk" }
        if env.spotify.yandexIsSource { return isLiked ? "like_remove_yandex" : "like_add_yandex" }
        return isLiked ? "like_remove_spotify" : "like_add_spotify"
    }

    private var isLiked: Bool { likes.isLiked(track) }

    private var header: some View {
        HStack(spacing: 12) {
            ArtworkView(url: track.artworkUrl, size: 56, cornerRadius: 8)
            VStack(alignment: .leading, spacing: 2) {
                Text(track.title).font(.headline).lineLimit(1)
                Text(track.artistNames).font(.subheadline).foregroundColor(.secondary).lineLimit(1)
            }
            Spacer()
            Button(action: { likes.toggle(track); UIImpactFeedbackGenerator(style: .light).impactOccurred() }) {
                Image(systemName: isLiked ? "heart.fill" : "heart").font(.title2).foregroundColor(isLiked ? .red : .primary)
            }
        }
        .padding(.horizontal, 6)
        .padding(.vertical, 6)
    }

    @ViewBuilder private var downloadItem: some View {
        switch downloads.states[track.id] {
        case .done:
            item(L("remove_download"), "trash") { downloads.remove([track.id]) }
        case .downloading(let p):
            item("\(L("cancel_download")) · \(Int(p * 100))%", "xmark.circle") { downloads.cancel(track.id) }
        case .queued, .resolving:
            item(L("cancel_download"), "xmark.circle") { downloads.cancel(track.id) }
        default:
            item(downloadTitle, "arrow.down.to.line") { downloads.download([track]); close() }
        }
    }

    /// «Загрузить (VK · MP3 · 320 kbps)» для играющего трека, как на Android.
    private var downloadTitle: String {
        if isCurrent, let m = player.serving, let s = player.servingStream {
            let codec = s.codecs.hasPrefix("mp4a") ? "AAC" : s.codecs.uppercased()
            return "\(L("action_download")) (\(m.provider.displayName) · \(codec) · \(s.bitrate / 1000) kbps)"
        }
        return L("action_download")
    }

    private func group<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
        VStack(spacing: 2) { content() }
            .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
    }

    private func item(_ title: String, _ symbol: String, subtitle: String? = nil, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 16) {
                Image(systemName: symbol).font(.system(size: 18)).frame(width: 26)
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(.body).multilineTextAlignment(.leading)
                    if let subtitle = subtitle, !subtitle.isEmpty {
                        Text(subtitle).font(.caption).foregroundColor(.secondary).multilineTextAlignment(.leading)
                    }
                }
                Spacer(minLength: 0)
            }
            .foregroundColor(.primary)
            .padding(.horizontal, 16)
            .padding(.vertical, 14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(AppTheme.cardBackground ?? Color(.secondarySystemBackground))
        }
        .buttonStyle(PlainButtonStyle())
    }

    private func close(then action: (() -> Void)? = nil) {
        presentation.wrappedValue.dismiss()
        if let action = action {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.45, execute: action)
        }
    }

    private func go(_ target: AppLinks.Target) {
        close { navigate(target) }
    }
}
#endif

enum TrackMenuDialog: String, Identifiable {
    case share, info, spectrum, audio, clip, equalizer, version, export
    var id: String { rawValue }
}

final class TrackMenuDialogState: ObservableObject {
    @Published var active: TrackMenuDialog?
    @Published var exportURLs: [URL] = []

    func present(_ dialog: TrackMenuDialog) {
        DispatchQueue.main.async { self.active = dialog }
    }
}

struct TrackMenuItems: View {
    let track: Track
    var isCurrent = false
    let navigate: (AppLinks.Target) -> Void
    var addToPlaylist: (() -> Void)? = nil
    var changeVersion: (() -> Void)? = nil
    var removeTitle: String? = nil
    var onRemove: (() -> Void)? = nil
    @ObservedObject var dialogs: TrackMenuDialogState

    @EnvironmentObject private var env: AppEnvironment
    @EnvironmentObject private var player: PlayerController
    @EnvironmentObject private var likes: LikeManager
    @EnvironmentObject private var downloads: DownloadManager
    @ObservedObject private var blocked = BlockedTracks.shared
    @State private var vkLooking: String?
    @State private var vkMissing = Set<String>()

    var body: some View {
        Section {
            Button(action: { likes.toggle(track); UIImpactFeedbackGenerator(style: .light).impactOccurred() }) {
                HStack(spacing: 10) {
                    ArtworkView(url: track.artworkUrl, size: 40, cornerRadius: 6)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(track.title).lineLimit(1)
                        Text(track.artistNames).font(.caption).foregroundColor(.secondary).lineLimit(1)
                    }
                    Spacer(minLength: 8)
                    Image(systemName: isLiked ? "heart.fill" : "heart")
                        .foregroundColor(isLiked ? .red : .secondary)
                }
            }
        }
        Section {
            Button(action: { player.playNext([track]) }) {
                Label(L("queue_play_next"), systemImage: "text.insert")
            }
            Button(action: { player.addToQueue([track]) }) {
                Label(L("add_to_queue"), systemImage: "text.append")
            }
            if !SourceSearch.isSourceTrack(track.id) {
                Button(action: { player.play([track], title: L("radio"), origin: .album) }) {
                    Label(L("start_radio"), systemImage: "dot.radiowaves.left.and.right")
                }
            }
        }
        Section {
            Menu {
                Button(action: { likes.toggle(track) }) {
                    Label(L(likeKey), systemImage: isLiked ? "heart.slash" : "heart")
                }
                if let add = addToPlaylist {
                    Button(action: add) { Label(L("add_to_playlist"), systemImage: "text.badge.plus") }
                }
            } label: {
                Label(L("ios_menu_add"), systemImage: "plus")
            }
            Menu {
                downloadItem
                if downloads.isDownloaded(track.id) {
                    Button(action: {
                        dialogs.exportURLs = downloads.exportCopies([track])
                        dialogs.present(.export)
                    }) {
                        Label(L("ios_save_to_files"), systemImage: "folder")
                    }
                }
            } label: {
                Label(L("action_download"), systemImage: "arrow.down.to.line")
            }
            Button(action: { dialogs.present(.share) }) {
                Label(L("share"), systemImage: "arrowshape.turn.up.right")
            }
        }
        Section {
            Menu {
                ForEach(track.artists.filter { !($0.id ?? "").isEmpty }, id: \.self) { artist in
                    Button(artist.name) {
                        navigate(AppLinks.Target(kind: .artist, id: artist.id ?? "", title: artist.name, by: nil))
                    }
                }
                if let albumId = track.albumId, !albumId.isEmpty, track.catalogId != nil {
                    Button(track.albumName ?? L("view_album")) {
                        navigate(AppLinks.Target(kind: .album, id: albumId, title: track.albumName, by: nil))
                    }
                }
                if VkIds.fullId(track.catalogId) != nil {
                    if (track.albumId ?? "").isEmpty {
                        Button(vkLooking == "album" ? L("vk_go_finding_album") : (vkMissing.contains("album") ? L("vk_go_album_not_found") : L("view_album"))) {
                            vkGo(album: true)
                        }
                    }
                    if !track.artists.contains(where: { !($0.id ?? "").isEmpty }) {
                        Button(vkLooking == "artist" ? L("vk_go_finding_artist") : (vkMissing.contains("artist") ? L("vk_go_artist_not_found") : track.artistNames)) {
                            vkGo(album: false)
                        }
                    }
                }
            } label: {
                Label(L("ios_menu_go"), systemImage: "arrow.up.forward.app")
            }
            Menu {
                if isCurrent {
                    Button(action: { if let change = changeVersion { change() } else { dialogs.present(.version) } }) {
                        Label(L("track_version"), systemImage: "arrow.triangle.2.circlepath")
                    }
                    Button(action: { dialogs.present(.equalizer) }) {
                        Label(L("equalizer"), systemImage: "slider.vertical.3")
                    }
                    Button(action: { dialogs.present(.audio) }) {
                        Label(L("advanced"), systemImage: "slider.horizontal.3")
                    }
                }
                Button(action: { dialogs.present(.spectrum) }) {
                    Label(L("spectrum_full"), systemImage: "waveform.path.ecg")
                }
            } label: {
                Label(L("ios_menu_sound"), systemImage: "waveform")
            }
            Menu {
                Button(action: { dialogs.present(.info) }) {
                    Label(L("track_info"), systemImage: "info.circle")
                }
                Button(action: { dialogs.present(.clip) }) {
                    Label(L("video_clip_download"), systemImage: "film")
                }
                if ListenTogetherClient.shared.roomState != nil {
                    Button(action: listenTogether) {
                        Label(L("ios_listen_together_suggest"), systemImage: "person.2.wave.2")
                    }
                }
                Button(action: { blocked.set([track], blocked: !isBlocked) }) {
                    Label(L(isBlocked ? "ios_unblock" : "ios_block"), systemImage: isBlocked ? "checkmark.circle" : "nosign")
                }
                if let title = removeTitle, let remove = onRemove {
                    Button(role: .destructive, action: remove) {
                        Label(title, systemImage: "minus.circle")
                    }
                }
            } label: {
                Label(L("more_options"), systemImage: "ellipsis")
            }
        }
        .onAppear { likes.refresh([track]) }
    }

    private var isBlocked: Bool { blocked.isBlocked(track) }
    private var isLiked: Bool { likes.isLiked(track) }
    private var likeKey: String {
        if env.spotify.vkIsSource { return isLiked ? "like_remove_vk" : "like_add_vk" }
        if env.spotify.yandexIsSource { return isLiked ? "like_remove_yandex" : "like_add_yandex" }
        return isLiked ? "like_remove_spotify" : "like_add_spotify"
    }

    @ViewBuilder private var downloadItem: some View {
        switch downloads.states[track.id] {
        case .done:
            Button(action: { downloads.remove([track.id]) }) {
                Label(L("remove_download"), systemImage: "trash")
            }
        case .downloading(let progress):
            Button(action: { downloads.cancel(track.id) }) {
                Label("\(L("cancel_download")) · \(Int(progress * 100))%", systemImage: "xmark.circle")
            }
        case .queued, .resolving:
            Button(action: { downloads.cancel(track.id) }) {
                Label(L("cancel_download"), systemImage: "xmark.circle")
            }
        default:
            Button(action: { downloads.download([track]) }) {
                Label(downloadTitle, systemImage: "arrow.down.to.line")
            }
        }
    }

    private var downloadTitle: String {
        if isCurrent, let match = player.serving, let stream = player.servingStream {
            let codec = stream.codecs.hasPrefix("mp4a") ? "AAC" : stream.codecs.uppercased()
            return "\(L("action_download")) (\(match.provider.displayName) · \(codec) · \(stream.bitrate / 1000) kbps)"
        }
        return L("action_download")
    }

    private func listenTogether() {
        let info = TrackInfo(id: track.id, title: track.title, artist: track.artistNames,
                             album: track.albumName, duration: Int64(track.durationMs), thumbnail: track.artworkUrl)
        if ListenTogetherClient.shared.role == .host {
            player.play([track], startIndex: 0)
        } else {
            ListenTogetherClient.shared.suggestTrack(info)
        }
    }

    private func vkGo(album: Bool) {
        guard vkLooking == nil, let catalog = env.spotify.vkCatalog, let id = track.catalogId else { return }
        vkLooking = album ? "album" : "artist"
        Task {
            let result = await catalog.release(trackId: id, title: track.title,
                                               artist: track.artists.first?.name ?? "", durationMs: track.durationMs)
            await MainActor.run {
                vkLooking = nil
                if album, let albumId = result?.albumId {
                    navigate(AppLinks.Target(kind: .album, id: albumId, title: result?.albumName, by: nil))
                } else if !album, let artistId = result?.artistId {
                    navigate(AppLinks.Target(kind: .artist, id: artistId, title: result?.artistName, by: nil))
                } else {
                    vkMissing.insert(album ? "album" : "artist")
                }
            }
        }
    }
}

struct TrackMenuDialogsModifier: ViewModifier {
    let track: Track
    var isCurrent = false
    var addToPlaylist: (() -> Void)? = nil
    @ObservedObject var dialogs: TrackMenuDialogState
    @EnvironmentObject private var env: AppEnvironment
    @EnvironmentObject private var player: PlayerController
    @EnvironmentObject private var downloads: DownloadManager

    func body(content: Content) -> some View {
        content.background(EmptyView().sheet(item: $dialogs.active) { dialog in
            Group {
                switch dialog {
                case .share:
                    SendTracksSheet(tracks: [track], addToPlaylist: addToPlaylist)
                        .modifier(MediumSheet())
                case .info:
                    TrackInfoScreen(track: track, isCurrent: isCurrent)
                case .spectrum:
                    SpectrumSheet(track: track)
                case .audio:
                    AudioControlSheet().modifier(MediumSheet())
                case .clip:
                    VideoClipSheet(track: track)
                case .equalizer:
                    EqualizerSheet()
                case .version:
                    SourcePickerScreen()
                case .export:
                    ExportToFiles(urls: dialogs.exportURLs)
                }
            }
            .environmentObject(env)
            .environmentObject(player)
            .environmentObject(downloads)
            .themedSheet()
        })
    }
}

struct TrackContextMenu: ViewModifier {
    let track: Track
    var isCurrent = false
    var navigate: ((AppLinks.Target) -> Void)? = nil
    var addToPlaylist: (() -> Void)? = nil
    var removeTitle: String? = nil
    var onRemove: (() -> Void)? = nil
    @StateObject private var dialogs = TrackMenuDialogState()
    @EnvironmentObject private var env: AppEnvironment

    func body(content: Content) -> some View {
        Group {
            if #available(iOS 16.0, *) {
                content.contextMenu(menuItems: { menuItems }, preview: { preview })
            } else {
                content.contextMenu(menuItems: { menuItems })
            }
        }
        .modifier(TrackMenuDialogsModifier(track: track, isCurrent: isCurrent,
                                           addToPlaylist: addToPlaylist, dialogs: dialogs))
    }

    @ViewBuilder private var menuItems: some View {
        TrackMenuItems(track: track, isCurrent: isCurrent, navigate: open,
                       addToPlaylist: addToPlaylist ?? { env.addToPlaylist = TrackBatch(tracks: [track]) },
                       removeTitle: removeTitle, onRemove: onRemove, dialogs: dialogs)
    }

    @ViewBuilder private var preview: some View {
        VStack(spacing: 10) {
            ArtworkView(url: track.artworkUrl, size: 220, cornerRadius: 12)
            Text(track.title).font(.headline).multilineTextAlignment(.center)
            Text(track.artistNames).font(.subheadline).foregroundColor(.secondary)
        }
        .padding()
    }

    private func open(_ target: AppLinks.Target) {
        if let navigate = navigate { navigate(target) } else { env.linkTarget = target }
    }
}

extension View {
    func trackContextMenu(_ track: Track,
                          isCurrent: Bool = false,
                          navigate: ((AppLinks.Target) -> Void)? = nil,
                          addToPlaylist: (() -> Void)? = nil,
                          removeTitle: String? = nil,
                          onRemove: (() -> Void)? = nil) -> some View {
        modifier(TrackContextMenu(track: track, isCurrent: isCurrent, navigate: navigate,
                                  addToPlaylist: addToPlaylist, removeTitle: removeTitle, onRemove: onRemove))
    }
}

/// «Информация о треке»: сначала качество звука (как на Android 1.3.0), потом сведения.
struct TrackInfoScreen: View {
    let track: Track
    var isCurrent = false
    @EnvironmentObject private var player: PlayerController
    @Environment(\.presentationMode) private var presentation

    var body: some View {
        NavigationView {
            List {
                if isCurrent, let s = player.servingStream {
                    Section(header: Text(L("ios_track_info_audio"))) {
                        row(L("ios_track_info_source"), player.servingLocal ? L("ios_downloaded") : (player.serving?.provider.displayName ?? "—"))
                        row(L("ios_track_info_codec"), s.codecs.hasPrefix("mp4a") ? "AAC" : s.codecs.uppercased())
                        row(L("ios_track_info_bitrate"), "\(s.bitrate / 1000) kbps")
                    }
                }
                Section {
                    row(L("ios_track_info_title"), track.title)
                    row(L("ios_track_info_artists"), track.artistNames)
                    if let album = track.albumName, !album.isEmpty { row(L("ios_track_info_album"), album) }
                    if track.durationMs > 0 { row(L("ios_track_info_duration"), formatDuration(ms: track.durationMs)) }
                    if let id = track.catalogId { row("Spotify ID", id) }
                }
            }
            .listStyle(InsetGroupedListStyle())
            .navigationTitle(L("track_info"))
            .navigationBarTitleDisplayMode(.inline)
            .navigationBarItems(trailing: Button(L("close")) { presentation.wrappedValue.dismiss() })
        }
        .navigationViewStyle(StackNavigationViewStyle())
    }

    private func row(_ title: String, _ value: String) -> some View {
        HStack(alignment: .top) {
            Text(title).foregroundColor(.secondary)
            Spacer(minLength: 12)
            Text(value).multilineTextAlignment(.trailing)
        }
        .contextMenu {
            Button(action: { UIPasteboard.general.string = value }) { Label(L("ios_copy"), systemImage: "doc.on.doc") }
        }
    }
}

struct TrackMoreButton: View {
    let track: Track
    var isCurrent = false
    var navigate: ((AppLinks.Target) -> Void)? = nil
    var addToPlaylist: (() -> Void)? = nil
    var changeVersion: (() -> Void)? = nil
    var removeTitle: String? = nil
    var onRemove: (() -> Void)? = nil
    var prominent = false
    @StateObject private var dialogs = TrackMenuDialogState()
    @EnvironmentObject private var env: AppEnvironment

    var body: some View {
        Menu {
            TrackMenuItems(track: track, isCurrent: isCurrent, navigate: open,
                           addToPlaylist: addToPlaylist ?? { env.addToPlaylist = TrackBatch(tracks: [track]) },
                           changeVersion: changeVersion, removeTitle: removeTitle, onRemove: onRemove,
                           dialogs: dialogs)
        } label: {
            Image(systemName: "ellipsis").rotationEffect(.degrees(90))
                .font(.system(size: prominent ? 18 : 16, weight: .semibold))
                .foregroundColor(prominent ? .primary : .secondary)
                .frame(width: prominent ? 44 : 32, height: prominent ? 44 : 40)
                .contentShape(Rectangle())
                .adaptiveGlassCircle(classicFill: prominent ? Color.secondary.opacity(0.2) : Color.clear)
        }
        .buttonStyle(BorderlessButtonStyle())
        .modifier(TrackMenuDialogsModifier(track: track, isCurrent: isCurrent,
                                           addToPlaylist: addToPlaylist, dialogs: dialogs))
    }

    private func open(_ target: AppLinks.Target) {
        if let navigate = navigate { navigate(target) } else { env.linkTarget = target }
    }
}

/// «Контроль аудио» (UI-319): скорость, и меняется ли тон вместе с ней.
struct AudioControlSheet: View {
    @EnvironmentObject private var player: PlayerController
    @ObservedObject private var eq = Equalizer.shared
    @Environment(\.presentationMode) private var presentation

    var body: some View {
        NavigationView {
            Form {
                Section(header: Text(L("volume"))) {
                    AimpVolumeBar()
                }
                Section(header: Text(L("speed")), footer: Text(String(format: "%.2fx", Double(player.playbackRate)))) {
                    Slider(value: Binding(get: { Double(player.playbackRate) }, set: { v in player.setRate(Float((v * 20).rounded() / 20)) }),
                           in: 0.5...2.0)
                }
                Section(header: Text(L("stereo_balance"))) {
                    HStack(spacing: 8) {
                        Text(L("stereo_left_short")).font(.caption2).foregroundColor(.secondary)
                        Slider(value: Binding(
                            get: { Double(eq.stereoBalance) },
                            set: { v in
                                let snapped = abs(v) < 0.05 ? 0 : (v * 20).rounded() / 20
                                eq.stereoBalance = Float(snapped)
                                player.applyEqualizer()
                            }
                        ), in: -1.0...1.0)
                        Text(L("stereo_right_short")).font(.caption2).foregroundColor(.secondary)
                    }
                }
                Section {
                    Toggle(L("tempo_and_pitch"), isOn: Binding(get: { player.pitchFollowsRate }, set: { player.setPitchFollowsRate($0) }))
                    Button(L("reset")) {
                        player.setRate(1)
                        player.setPitchFollowsRate(false)
                        eq.stereoBalance = 0
                    }
                }
            }
            .themedList()
            .navigationTitle(L("advanced"))
            .navigationBarTitleDisplayMode(.inline)
            .navigationBarItems(trailing: Button(L("close")) { presentation.wrappedValue.dismiss() })
        }
        .navigationViewStyle(StackNavigationViewStyle())
    }
}
