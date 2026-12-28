import SwiftUI
import Nuke

/// Полноэкранный плеер (UI-052). Компоновка — как `ui/player/Player.kt`:
/// шапка «Сейчас играет», обложка, название с кнопками справа, ползунок, три кнопки управления,
/// внизу ряд: очередь, таймер сна, перемешивание, текст, повтор, меню.
struct PlayerScreen: View {
    @EnvironmentObject private var player: PlayerController
    @EnvironmentObject private var env: AppEnvironment
    @EnvironmentObject private var likes: LikeManager
    @EnvironmentObject private var downloads: DownloadManager
    @Environment(\.presentationMode) private var presentation

    @State private var scrub: Double?
    @State private var showQueue = false
    @State private var showSleep = false
    @State private var showSources = false
    @State private var showLyrics = false
    @State private var shareItems: [Any]?
    /// Прослушивания Spotify у играющего трека (из ответа альбома, как на Android 2.1.5).
    @State private var plays: Int?
    @State private var showCover = false
    @State private var showShare = false
    @State private var seekHint: Int?
    @State private var showVolumeBar = false
    @State private var showArtists = false
    @State private var coverAngle: Double = 0
    private let spinTimer = Timer.publish(every: 1.0 / 30.0, on: .main, in: .common).autoconnect()

    var body: some View {
        // Пункт 0б: обложка (или текст) занимает только оставшееся место, поэтому нижний ряд виден на любом экране,
        // включая 320×568 («Увеличенный» масштаб). Кнопки на коротком экране меньше.
        // Как на Android: обложка сверху, название сразу под ней, управление внизу, между ними — воздух.
        VStack(spacing: 0) {
            header
            GeometryReader { box in
                VStack(spacing: 0) {
                    middle(in: CGSize(width: box.size.width, height: coverBox(box.size)))
                        .frame(height: coverBox(box.size))
                    titleRow.padding(.top, compact ? 12 : 18)
                    Spacer(minLength: 6)
                }
            }
            if let banner = player.sponsorBlockToast ?? player.versionStatus {
                Text(banner)
                    .font(.caption.weight(.semibold))
                    .foregroundColor(.primary)
                    .padding(.horizontal, 12).padding(.vertical, 6)
                    .adaptiveGlassCapsule(interactive: false)
                    .padding(.top, 4)
                    .transition(.opacity)
            }
            if showVolumeBar {
                AimpVolumeBar().padding(.top, compact ? 4 : 8)
            }
            slider.padding(.top, compact ? 2 : 8)
            controls.padding(.top, compact ? 6 : 12)
            bottomBar.padding(.top, compact ? 6 : 12)
        }
        .padding(.horizontal, compact ? 16 : 24)
        .padding(.bottom, compact ? 4 : 8)
        .cappedDynamicType()
        .background(playerBackground)
        .sheet(isPresented: $showQueue) {
            QueueScreen()
                .environmentObject(env)
                .environmentObject(player)
                .environmentObject(likes)
                .environmentObject(downloads)
                .themedSheet()
        }
        .background(EmptyView().sheet(isPresented: $showSources) {
            SourcePickerScreen().environmentObject(player).themedSheet()
        })
        .background(EmptyView().sheet(isPresented: $showArtists) {
            List(player.current?.artists ?? [], id: \.self) { artist in
                Button(action: { openArtist(artist) }) {
                    HStack {
                        Image(systemName: "person.circle.fill")
                            .font(.largeTitle)
                            .foregroundColor(.secondary)
                        Text(artist.name)
                        Spacer()
                        if artist.id?.isEmpty == false { Image(systemName: "chevron.right").foregroundColor(.secondary) }
                    }
                }
                .disabled(artist.id?.isEmpty != false)
            }
            .listStyle(InsetGroupedListStyle())
            .listMiniPlayerSpace()
            .navigationTitle(L("artists"))
            .modifier(MediumSheet())
            .modifier(ThemedRoot())
        })
        .sheet(isPresented: Binding(get: { shareItems != nil }, set: { if !$0 { shareItems = nil } })) {
            ShareSheet(items: shareItems ?? [])
        }
        .background(EmptyView().sheet(isPresented: $showShare) {
            if let t = player.current {
                SendTracksSheet(tracks: [t], addToPlaylist: { open(nil) { env.addToPlaylist = TrackBatch(tracks: [t]) } })
                    .environmentObject(env).environmentObject(downloads)
                    .modifier(MediumSheet())
                    .modifier(ThemedRoot())
            }
        })
        .overlay(showSleep ? SleepTimerDialog(isPresented: $showSleep).environmentObject(player) : nil)
        .onChange(of: player.current == nil) { empty in
            if empty { presentation.wrappedValue.dismiss() }
        }
        .onAppear {
            loadPlays()
            if let t = player.current { likes.refresh([t]) }
            UIApplication.shared.isIdleTimerDisabled = env.prefs.settings.get(PK.keepScreenOn) ?? false
        }
        .onDisappear { UIApplication.shared.isIdleTimerDisabled = false }
        .onChange(of: player.current?.id) { _ in
            loadPlays()
            if let t = player.current { likes.refresh([t]) }
        }
    }

    /// Короткий экран (высота меньше 700 pt: iPhone 8, SE, «Увеличенный» масштаб).
    private var compact: Bool { UIMetrics.height < 700 }
    private var tiny: Bool { UIMetrics.isShort }
    private var controlHeight: CGFloat { tiny ? 52 : (compact ? 60 : 70) }
    private var squareSide: CGFloat { tiny ? 34 : (compact ? 38 : 42) }

    /// Высота места под обложку: квадрат по ширине, но так, чтобы под ним поместилось название.
    private func coverBox(_ size: CGSize) -> CGFloat {
        let titleSpace: CGFloat = compact ? 74 : 92
        return max(80, min(size.width, size.height - titleSpace))
    }

    /// Обложка или текст песни в оставшемся месте.
    @ViewBuilder private func middle(in size: CGSize) -> some View {
        let gap: CGFloat = compact ? 20 : 24
        // На маленьком экране обложка чуть меньше ширины, чтобы кнопкам и названию было где дышать.
        let widthShare: CGFloat = compact ? 0.86 : 1
        let side: CGFloat = max(60, min(size.width * widthShare, size.height - gap))
        if showLyrics {
            LyricsView().frame(width: size.width, height: size.height)
        } else {
            artwork(side: side).frame(width: size.width, height: size.height, alignment: .center)
        }
    }

    // MARK: - Шапка

    private var header: some View {
        HStack {
            Button(action: { presentation.wrappedValue.dismiss() }) {
                Image(systemName: "chevron.down").font(.title3.weight(.semibold)).frame(width: 56, height: 52).contentShape(Rectangle())
            }
            Spacer()
            VStack(spacing: 2) {
                Text(L("now_playing")).font(AppTheme.current.heading(L("now_playing"), size: 19, relativeTo: .headline))
                if let album = player.current?.albumName, !album.isEmpty {
                    Text(album).font(.subheadline).lineLimit(1)
                        .onTapGesture { openAlbum() }
                }
                qualityLine
                if let plays = plays {
                    Text(L("ios_spotify_plays", NumberFormatter.localizedString(from: NSNumber(value: plays), number: .decimal)))
                        .font(.caption).foregroundColor(.secondary).lineLimit(1)
                }
            }
            Spacer()
            // Лист закрывается сразу, вкладка «Главная» выбирается параллельно (раньше лист ждал перерисовки корня).
            Button(action: { presentation.wrappedValue.dismiss(); env.homeRequest.send() }) {
                // Клетка больше значка: по журналу палец часто попадал рядом с ним.
                Image(systemName: "house").font(.title3).frame(width: 56, height: 52).contentShape(Rectangle())
            }
        }
        .foregroundColor(.primary)
        .padding(.horizontal, -18)
        .padding(.top, compact ? 0 : 2)
        .gesture(DragGesture().onEnded { gesture in
            if gesture.translation.height > 80 && abs(gesture.translation.height) > abs(gesture.translation.width) {
                presentation.wrappedValue.dismiss()
            }
        })
    }

    private var sliderStyle: String {
        env.prefs.settings.get(PK.sliderStyle) ?? (AppTheme.current == .satanic ? "RING" : "DEFAULT")
    }
    private var isRingCover: Bool {
        sliderStyle == "RING"
    }
    private var isCircularCover: Bool {
        isRingCover || AppTheme.current == .satanic
    }
    private var playerBackgroundStyle: String {
        env.prefs.settings.get(PK.playerBackgroundStyle) ?? "DEFAULT"
    }
    private var ringCoverSpin: Bool {
        env.prefs.settings.get(PK.ringCoverSpin) ?? true
    }
    private var hidePlayerThumbnail: Bool {
        env.prefs.settings.get(PK.hidePlayerThumbnail) ?? false
    }
    private var cropAlbumArt: Bool {
        env.prefs.settings.get(PK.cropAlbumArt) ?? false
    }
    private var swipeThumbnail: Bool {
        env.prefs.settings.get(PK.swipeThumbnail) ?? true
    }
    private var playerButtonsStyle: String {
        env.prefs.settings.get(PK.playerButtonsStyle) ?? "DEFAULT"
    }
    private var primaryButtonFill: Color {
        switch playerButtonsStyle {
        case "TERTIARY": return Color.secondary.opacity(0.32)
        default: return AppTheme.current.accent ?? Color.primary
        }
    }
    private var primaryButtonInk: Color {
        switch playerButtonsStyle {
        case "TERTIARY": return .primary
        default: return LibraryAccent.onColorForButton
        }
    }

    @ViewBuilder private var playerBackground: some View {
        switch playerBackgroundStyle {
        case "BLUR":
            ZStack {
                AppTheme.rowBackground
                if let url = SpotifyImageCDN.large(player.current?.artworkUrl) {
                    ArtworkView(url: url, size: max(UIMetrics.width, UIMetrics.height) * 1.15, cornerRadius: 0)
                        .blur(radius: 42)
                        .opacity(0.65)
                }
                Color.black.opacity(AppTheme.current.shade == .night ? 0.35 : 0.12)
            }
            .ignoresSafeArea()
        case "GRADIENT":
            ZStack {
                LinearGradient(
                    colors: [
                        (AppTheme.current.accent ?? Color.accentColor).opacity(0.32),
                        AppTheme.cardBackground ?? AppTheme.rowBackground,
                        AppTheme.rowBackground,
                    ],
                    startPoint: .top,
                    endPoint: .bottom
                )
            }
            .ignoresSafeArea()
        default:
            ThemeBackdrop(.player)
        }
    }

    // MARK: - Обложка

    private func artwork(side: CGFloat) -> some View {
        let coverSide = isRingCover ? side * 0.88 : (isCircularCover ? side * 0.90 : side)
        let ringSide = isRingCover ? coverSide + 18 : coverSide
        return ZStack {
            Group {
                if hidePlayerThumbnail {
                    ZStack {
                        RoundedRectangle(cornerRadius: isCircularCover ? coverSide / 2 : (compact ? 12 : 16), style: .continuous)
                            .fill((AppTheme.current.accent ?? Color.accentColor).opacity(0.16))
                        Image(systemName: "music.note")
                            .font(.system(size: coverSide * 0.34, weight: .light))
                            .foregroundColor(AppTheme.current.accent ?? .primary)
                    }
                    .frame(width: coverSide, height: coverSide)
                } else {
                    ArtworkView(
                        url: SpotifyImageCDN.large(player.current?.artworkUrl),
                        size: coverSide,
                        cornerRadius: isCircularCover ? coverSide / 2 : (compact ? 12 : 16),
                        circle: isCircularCover,
                        crop: isCircularCover || cropAlbumArt
                    )
                }
            }
            .rotationEffect(.degrees(isCircularCover && ringCoverSpin ? coverAngle : 0))
            .shadow(color: Color.black.opacity(0.4), radius: 16, y: 8)
            .id(player.current?.artworkUrl ?? "")
            .overlay(seekOverlay(coverSide))
            .gesture(DragGesture(minimumDistance: max(18, CGFloat(85 - Double(env.prefs.settings.get(PK.swipeSensitivity) ?? 0.73) * 55))).onEnded { g in
                guard swipeThumbnail, abs(g.translation.width) > abs(g.translation.height) else { return }
                let threshold = max(24, CGFloat(90 - Double(env.prefs.settings.get(PK.swipeSensitivity) ?? 0.73) * 55))
                if g.translation.width < -threshold { player.skipNext() }
                if g.translation.width > threshold { player.skipPrevious() }
            })
            .onReceive(spinTimer) { _ in
                if isCircularCover && ringCoverSpin && player.isPlaying && !showLyrics {
                    coverAngle = (coverAngle + 0.35).truncatingRemainder(dividingBy: 360)
                }
            }
            // Как на Android: тап по левому/правому краю — перемотка на 5 с; тап по середине — обложка крупно.
            .overlay(HStack(spacing: 0) {
                Color.clear.contentShape(Rectangle()).frame(width: coverSide * 0.3)
                    .onTapGesture { seek(-5) }
                Color.clear.contentShape(Rectangle())
                    .onTapGesture { showCover = true }
                Color.clear.contentShape(Rectangle()).frame(width: coverSide * 0.3)
                    .onTapGesture { seek(5) }
            })
            if AppTheme.current == .satanic {
                SatanicOrnament("album_frame")
                    .frame(width: coverSide * 1.13, height: coverSide * 1.13)
                    .allowsHitTesting(false)
            }
            if isRingCover {
                RingProgressOverlay(clock: player.clock, scrub: $scrub, diameter: ringSide)
            }
        }
        .frame(width: side, height: side)
        .sheet(isPresented: $showCover) {
            CoverViewer(url: SpotifyImageCDN.large(player.current?.artworkUrl), title: player.current?.title ?? "cover")
                .modifier(ThemedRoot())
        }
    }

    @ViewBuilder private func seekOverlay(_ side: CGFloat) -> some View {
        if let s = seekHint {
            Label(s > 0 ? "+\(s) s" : "\(s) s", systemImage: s > 0 ? "goforward" : "gobackward")
                .font(.headline).foregroundColor(.white)
                .padding(.horizontal, 14).padding(.vertical, 8)
                .background(Capsule().fill(Color.black.opacity(0.55)))
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: s > 0 ? .trailing : .leading)
                .padding(16)
                .transition(.opacity)
        }
    }

    private func seek(_ delta: Int) {
        let cumulative = env.prefs.settings.get(PK.seekExtraSeconds) ?? false
        let current = seekHint ?? 0
        let sameDirection = (current > 0) == (delta > 0)
        let step = (cumulative && sameDirection && current != 0) ? (delta > 0 ? delta + 5 : delta - 5) : delta
        player.seek(to: max(0, min(player.duration, player.position + Double(step))))
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        withAnimation { seekHint = (sameDirection ? current : 0) + step }
        let mark = seekHint
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.9) { if seekHint == mark { withAnimation { seekHint = nil } } }
    }

    private func openAlbum() {
        guard let t = player.current, let id = t.albumId, !id.isEmpty, t.catalogId != nil else { return }
        open(AppLinks.Target(kind: .album, id: id, title: t.albumName, by: nil))
    }

    private func openArtist() {
        guard let artists = player.current?.artists else { return }
        if artists.count > 1, artists.contains(where: { $0.id?.isEmpty == false }) {
            showArtists = true
        } else if let artist = artists.first {
            openArtist(artist)
        }
    }

    private func openArtist(_ artist: Track.Artist) {
        guard let id = artist.id, !id.isEmpty else { return }
        showArtists = false
        open(AppLinks.Target(kind: .artist, id: id, title: artist.name, by: nil))
    }

    private func loadPlays() {
        plays = nil
        guard let t = player.current, let cid = t.catalogId, let albumId = t.albumId, !albumId.isEmpty else { return }
        let api = env.spotify
        Task {
            let album = try? await api.album(albumId)
            let n = album?.tracks.first { $0.id == cid }?.playCount
            await MainActor.run { if player.current?.id == t.id { plays = n } }
        }
    }

    // MARK: - Название и кнопки справа

    private var titleRow: some View {
        HStack(spacing: tiny ? 6 : 8) {
            VStack(alignment: .leading, spacing: tiny ? 2 : 4) {
                // Тап по названию — альбом, по исполнителю — его страница (как на Android); долгое нажатие — копировать.
                Text(player.current?.title ?? "")
                    .font(AppTheme.current.heading(player.current?.title ?? "", size: tiny ? 20 : 26, relativeTo: tiny ? .headline : .title3))
                    .lineLimit(1).minimumScaleFactor(0.75)
                    .onTapGesture { openAlbum() }
                    .onLongPressGesture { copy(player.current?.title) }
                Text(player.current?.artistNames ?? "")
                    .font(tiny ? .subheadline : AppTheme.current.secondaryFont)
                    .foregroundColor(AppTheme.current.softInk)
                    .lineLimit(1)
                    .onTapGesture { openArtist() }
                    .onLongPressGesture { copy(player.current?.artistNames) }
            }
            Spacer(minLength: 0)
            roundButton("arrowshape.turn.up.right", action: share)
            downloadButton
            if AppTheme.current == .satanic {
                Button(action: toggleLike) {
                    ThemeLikeIcon(liked: isLiked, size: 32)
                        .frame(width: squareSide + 4, height: squareSide + 8)
                        .contentShape(Rectangle())
                }
                .buttonStyle(PlainButtonStyle())
                .accessibilityLabel(Text(L("like")))
                .accessibilityAddTraits(isLiked ? .isSelected : [])
            } else {
                Button(action: toggleLike) {
                    ThemeLikeIcon(liked: isLiked, size: 19)
                        .frame(width: squareSide, height: squareSide)
                        .adaptiveGlassRect(cornerRadius: 14, classicFill: Color.secondary.opacity(0.2))
                }
                .buttonStyle(PlainButtonStyle())
                .accessibilityLabel(Text(L("like")))
                .accessibilityAddTraits(isLiked ? .isSelected : [])
            }
        }
    }

    @ViewBuilder private var downloadButton: some View {
        if let t = player.current {
            switch downloads.states[t.id] {
            case .done:
                Button(action: { downloads.remove([t.id]) }) { roundLabel("arrow.down.circle.fill") }
            case .queued, .resolving:
                Button(action: { downloads.cancel(t.id) }) { roundLabel("xmark") }
            case .downloading(let p):
                Button(action: { downloads.cancel(t.id) }) {
                    Text("\(Int(p * 100))%").font(.caption2.monospacedDigit())
                        .frame(width: squareSide, height: squareSide).background(Color.secondary.opacity(0.2))
                        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous)).foregroundColor(.primary)
                }
            default:
                Button(action: { downloads.download([t]) }) { roundLabel("arrow.down.to.line") }
            }
        }
    }

    private func roundLabel(_ symbol: String) -> some View {
        Image(systemName: symbol)
            .font(.system(size: 17, weight: .semibold))
            .frame(width: squareSide, height: squareSide)
            .foregroundColor(.primary)
            .adaptiveGlassRect(cornerRadius: 14, classicFill: Color.secondary.opacity(0.2))
    }

    private func roundButton(_ symbol: String, action: @escaping () -> Void) -> some View {
        Button(action: action) { roundLabel(symbol) }
    }

    private var isLiked: Bool { player.current.map(likes.isLiked) ?? false }

    private func toggleLike() {
        guard let t = player.current else { return }
        likes.toggle(t)
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
    }

    /// Закрывает плеер и открывает экран альбома или артиста (или выполняет `then`).
    private func open(_ target: AppLinks.Target?, then: (() -> Void)? = nil) {
        presentation.wrappedValue.dismiss()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.45) {
            if let target = target { env.linkTarget = target }
            then?()
        }
    }

    private func copy(_ text: String?) {
        guard let text = text, !text.isEmpty else { return }
        UIPasteboard.general.string = text
        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
    }

    /// «Поделиться» как на Android — нижнее окно: ссылкой, файлом (если скачан), в чат, в плейлист.
    private func share() { showShare = true }

    // MARK: - Ползунок

    private var slider: some View {
        PositionSlider(clock: player.clock, scrub: $scrub, style: sliderStyle)
            .overlay(SatanicOrnament("progress_decoration").frame(height: 15).offset(y: -5), alignment: .top)
    }

    // MARK: - Управление

    @ViewBuilder private var controls: some View {
        if AppTheme.current == .satanic {
            ritualControls
        } else {
            standardControls
        }
    }

    private var ritualControls: some View {
        HStack(spacing: compact ? 28 : 36) {
            Button(action: player.skipPrevious) {
                Image(systemName: "backward.end.fill").font(.title3)
                    .frame(width: controlHeight, height: controlHeight)
                    .overlay(SatanicOrnament("control_button_frame"))
            }
            .accessibilityLabel(Text(L("previous")))
            Button(action: player.togglePlayPause) {
                ZStack {
                    SatanicOrnament("play_button_frame")
                    if player.isLoading {
                        ProgressView().tint(AppTheme.current.ink)
                    } else {
                        Image(systemName: player.isPlaying ? "pause.fill" : "play.fill").font(.title2)
                    }
                }
                .frame(width: controlHeight + 15, height: controlHeight + 15)
                .contentShape(Circle())
            }
            .accessibilityLabel(Text(L(player.isPlaying ? "pause" : "play")))
            Button(action: player.skipNext) {
                Image(systemName: "forward.end.fill").font(.title3)
                    .frame(width: controlHeight, height: controlHeight)
                    .overlay(SatanicOrnament("control_button_frame"))
            }
            .accessibilityLabel(Text(L("next")))
            .disabled(!player.hasNext)
        }
        .buttonStyle(.plain)
        .foregroundColor(AppTheme.current.ink)
    }

    private var standardControls: some View {
        AdaptiveGlassContainer(spacing: compact ? 10 : 12) {
        HStack(spacing: compact ? 10 : 12) {
            Button(action: player.skipPrevious) {
                Image(systemName: "backward.end.fill").font(.title2)
                    .frame(width: controlHeight, height: controlHeight)
                    .adaptiveGlassCircle(classicFill: Color.secondary.opacity(0.2))
            }
            .buttonStyle(PlainButtonStyle())
            Button(action: player.togglePlayPause) {
                ZStack {
                    if player.isLoading {
                        ProgressView().progressViewStyle(CircularProgressViewStyle(tint: Color(.systemBackground)))
                    } else {
                        HStack(spacing: 10) {
                            Image(systemName: player.isPlaying ? "pause.fill" : "play.fill").font(.title2)
                            Text(L(player.isPlaying ? "pause" : "play")).font((tiny ? Font.headline : Font.title3).weight(.semibold)).lineLimit(1)
                        }
                    }
                }
                .frame(maxWidth: .infinity, minHeight: controlHeight)
                .foregroundColor(primaryButtonInk)
                .background(primaryButtonFill)
                .clipShape(RoundedRectangle(cornerRadius: player.isPlaying ? controlHeight * 0.32 : controlHeight / 2, style: .continuous))
                .animation(.easeInOut(duration: 0.2), value: player.isPlaying)
            }
            .layoutPriority(1)
            Button(action: player.skipNext) {
                Image(systemName: "forward.end.fill").font(.title2)
                    .frame(width: controlHeight, height: controlHeight)
                    .adaptiveGlassCircle(classicFill: Color.secondary.opacity(0.2))
            }
            .buttonStyle(PlainButtonStyle())
            .disabled(!player.hasNext)
        }
        .foregroundColor(.primary)
        }
    }

    /// Откуда идёт звук и в каком качестве; при ошибке — её текст.
    private var sampleRateLabel: String? {
        player.sampleRateHz.map { String(format: "%g kHz", $0 / 1000) }
    }

    private var qualityLine: some View {
        Group {
            if let error = player.errorText {
                Text(error).foregroundColor(.red)
            } else if player.servingLocal, let s = player.servingStream {
                let codec = displayCodec(s)
                Text([L("ios_downloaded"), codec, sampleRateLabel, s.bitrate > 0 ? "\(s.bitrate / 1000) kbps" : nil]
                        .compactMap { $0 }.joined(separator: " · "))
                    .foregroundColor(.secondary)
            } else if let m = player.serving, let s = player.servingStream {
                HStack(spacing: 4) {
                    qualityText(kbps: s.bitrate / 1000, codec: displayCodec(s), source: m.provider.displayName)
                    if let catId = player.current?.catalogId, SourceUpgrades.hasUpgrade(for: catId) {
                        Text("↑").font(.caption.weight(.bold)).foregroundColor(.green)
                    }
                }
            } else if player.isLoading {
                Text(L("ios_searching_audio")).foregroundColor(.secondary)
            } else {
                Text(" ")
            }
        }
        .font(.caption)
        .lineLimit(1)
        .contentShape(Rectangle())
        .onTapGesture { if player.current != nil { showSources = true } }
    }

    private func displayCodec(_ s: AudioStream) -> String? {
        let raw = s.codecs.trimmingCharacters(in: .whitespacesAndNewlines)
        if !raw.isEmpty {
            if raw.lowercased().hasPrefix("mp4a") { return "AAC" }
            if raw.lowercased().hasPrefix("opus") { return "OPUS" }
            return raw.uppercased()
        }
        let mime = s.mimeType.lowercased()
        if mime.contains("mpeg") && !mime.contains("mpegurl") { return "MP3" }
        if mime.contains("flac") { return "FLAC" }
        if mime.contains("mp4") || mime.contains("aac") { return "AAC" }
        if mime.contains("ogg") || mime.contains("opus") { return "OPUS" }
        if s.isHLS || mime.contains("mpegurl") { return "HLS" }
        let ext = s.url.pathExtension.lowercased()
        if ["mp3", "flac", "m4a", "aac", "ogg", "opus", "wav"].contains(ext) {
            return ext == "m4a" ? "AAC" : ext.uppercased()
        }
        return nil
    }

    /// Как на Android: «320 kbps · MP3 · VK», битрейт зелёным от 256 kbps, без пустых точек.
    private func qualityText(kbps: Int, codec: String?, source: String) -> Text {
        let tail = [codec, sampleRateLabel, source].compactMap { ($0?.isEmpty == false) ? $0 : nil }.joined(separator: " · ")
        guard kbps > 0 else { return Text(tail).foregroundColor(.secondary) }
        let rate = Text("\(kbps) kbps").foregroundColor(kbps >= 256 ? .green : .secondary)
        return rate + Text(tail.isEmpty ? "" : " · \(tail)").foregroundColor(.secondary)
    }

    // MARK: - Нижний ряд (как свёрнутая очередь на Android)

    private var bottomBar: some View {
        HStack {
            barButton("list.bullet", active: false) { showQueue = true }
            Spacer()
            barButton(player.sleepTimerActive ? "moon.zzz.fill" : "moon.zzz", active: player.sleepTimerActive) {
                if player.sleepTimerActive { player.cancelSleepTimer() } else { showSleep = true }
            }
            Spacer()
            barButton("shuffle", active: player.shuffle) { player.toggleShuffle() }
            Spacer()
            barButton(showLyrics ? "quote.bubble.fill" : "quote.bubble", active: showLyrics) { showLyrics.toggle() }
            Spacer()
            barButton(player.repeatMode == .one ? "repeat.1" : "repeat", active: player.repeatMode != .off) { player.cycleRepeat() }
            Spacer()
            barButton(showVolumeBar ? "speaker.wave.2.fill" : "speaker.wave.2", active: showVolumeBar) {
                withAnimation(.easeInOut(duration: 0.2)) { showVolumeBar.toggle() }
            }
            Spacer()
            if let track = player.current {
                TrackMoreButton(track: track, isCurrent: true, navigate: { open($0) },
                                addToPlaylist: { open(nil) { env.addToPlaylist = TrackBatch(tracks: [track]) } },
                                changeVersion: { DispatchQueue.main.async { showSources = true } }, prominent: true)
            }
        }
        .padding(.horizontal, -8)
    }

    private func barButton(_ symbol: String, active: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 18, weight: active ? .bold : .regular))
                .frame(width: 44, height: 44)
                .foregroundColor(active ? .accentColor : .secondary)
        }
    }
}

/// Диалог таймера сна (PLAY-014): ползунок 5–120 минут, «Конец песни», значение по умолчанию.
struct SleepTimerDialog: View {
    @Binding var isPresented: Bool
    @EnvironmentObject private var player: PlayerController
    @EnvironmentObject private var env: AppEnvironment
    @State private var minutes: Double = 30

    var body: some View {
        ZStack {
            Color.black.opacity(0.5).ignoresSafeArea().onTapGesture { isPresented = false }
            VStack(spacing: 14) {
                Image(systemName: "moon.zzz").font(.title2)
                Text(L("sleep_timer")).font(.headline)
                Text(LPlural("minute", Int(minutes))).font(.title3.monospacedDigit())
                Slider(value: $minutes, in: 5...120, step: 5)
                HStack {
                    Button(L("set_as_default")) {
                        env.prefs.settings.set(PK.sleepTimerDefault, Float(minutes))
                    }
                    Spacer()
                    Button(L("end_of_song")) {
                        player.startSleepTimerEndOfTrack()
                        isPresented = false
                    }
                }
                .font(.footnote)
                HStack(spacing: 24) {
                    Spacer()
                    Button(L("cancel")) { isPresented = false }
                    Button("OK") {
                        player.startSleepTimer(minutes: Int(minutes))
                        isPresented = false
                    }
                    .font(.body.weight(.semibold))
                }
            }
            .padding(20)
            .background(Color(.secondarySystemBackground))
            .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
            .padding(.horizontal, 32)
        }
        .onAppear { minutes = Double(env.prefs.settings.get(PK.sleepTimerDefault) ?? 30) }
    }
}


/// Обложка во весь экран: щипок — приближение, тап — закрыть, удержание — «Сохранить» / «Поделиться» (как на Android).
struct CoverViewer: View {
    let url: String?
    var title = "cover"
    @Environment(\.presentationMode) private var presentation
    @State private var scale: CGFloat = 1
    @State private var actions = false
    @State private var shareItems: [Any]?
    @State private var saved = false

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            ArtworkView(url: url, size: UIMetrics.width, cornerRadius: 0)
                .scaleEffect(scale)
                .gesture(MagnificationGesture().onChanged { scale = max(1, min(4, $0)) }.onEnded { _ in withAnimation { scale = 1 } })
            if saved {
                Text(L("ios_cover_saved")).font(.subheadline.weight(.semibold)).foregroundColor(.white)
                    .padding(.horizontal, 14).padding(.vertical, 8).background(Capsule().fill(Color.black.opacity(0.7)))
                    .frame(maxHeight: .infinity, alignment: .bottom).padding(.bottom, 40)
            }
        }
        .onTapGesture { presentation.wrappedValue.dismiss() }
        .onLongPressGesture {
            UIImpactFeedbackGenerator(style: .medium).impactOccurred()
            actions = true
        }
        .actionSheet(isPresented: $actions) {
            ActionSheet(title: Text(title), buttons: [
                .default(Text(L("ios_cover_save"))) { withImage { img in
                    UIImageWriteToSavedPhotosAlbum(img, nil, nil, nil)
                    withAnimation { saved = true }
                    DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { withAnimation { saved = false } }
                } },
                .default(Text(L("share"))) { withImage { shareItems = [$0] } },
                .cancel(),
            ])
        }
        .sheet(isPresented: Binding(get: { shareItems != nil }, set: { if !$0 { shareItems = nil } })) {
            ShareSheet(items: shareItems ?? [])
        }
    }

    /// Картинка в полном размере (без уменьшения под экран).
    private func withImage(_ use: @escaping (UIImage) -> Void) {
        guard let u = SpotifyImageCDN.candidates(url).first else { return }
        ImagePipeline.shared.loadImage(with: u) { result in
            if case .success(let r) = result { use(r.image) }
        }
    }
}

/// Интерактивный кольцевой прогресс вокруг круглой обложки (Android `SliderStyle.RING`).
private struct RingProgressOverlay: View {
    @ObservedObject var clock: PlaybackClock
    @Binding var scrub: Double?
    let diameter: CGFloat
    @EnvironmentObject private var player: PlayerController

    var body: some View {
        let total = max(player.duration, 1)
        let progress = CGFloat(min(1, max(0, (scrub ?? clock.position) / total)))
        let radius = diameter / 2
        let angle = -Double.pi / 2 + Double(progress) * 2 * Double.pi
        let thumbX = radius + cos(angle) * radius
        let thumbY = radius + sin(angle) * radius
        let accent = AppTheme.current.accent ?? Color.accentColor
        ZStack {
            Circle()
                .stroke(AppTheme.current.ink.opacity(0.22), lineWidth: 2)
                .frame(width: diameter, height: diameter)
            Circle()
                .trim(from: 0, to: progress)
                .stroke(accent, style: StrokeStyle(lineWidth: 2.5, lineCap: .round))
                .rotationEffect(.degrees(-90))
                .frame(width: diameter, height: diameter)
            Circle()
                .fill(accent)
                .frame(width: 11, height: 11)
                .position(x: thumbX, y: thumbY)
                .shadow(color: Color.black.opacity(0.45), radius: 3)
        }
        .frame(width: diameter, height: diameter)
        .allowsHitTesting(false)
    }
}

/// Ползунок и время: следит за `PlaybackClock`, так что дважды в секунду перерисовывается только он.
/// Поддерживает стили Android: `DEFAULT`, `SLIM`, `WAVY`, `WAVEFORM`, `RING`.
private struct PositionSlider: View {
    @ObservedObject var clock: PlaybackClock
    @Binding var scrub: Double?
    var style: String = "DEFAULT"
    @EnvironmentObject private var player: PlayerController

    private var timeFont: Font {
        let t = AppTheme.current
        if t == .satanic || t == .gothic {
            return .custom("CormorantGaramond-Light", size: 15, relativeTo: .caption).weight(.semibold).monospacedDigit()
        }
        return .caption.monospacedDigit()
    }

    var body: some View {
        let total = max(player.duration, 1)
        let current = min(max(0, scrub ?? clock.position), total)
        let progress = CGFloat(current / total)
        let customBar = style == "SLIM" || style == "WAVY" || style == "WAVEFORM" || style == "RING" || AppTheme.current == .satanic
        return VStack(spacing: 4) {
            if customBar {
                GeometryReader { geo in
                    let w = max(1, geo.size.width)
                    let h = geo.size.height
                    let activeX = w * progress
                    let accent = AppTheme.current.accent ?? Color.accentColor
                    ZStack(alignment: .leading) {
                        if style == "WAVEFORM" {
                            Canvas { context, size in
                                let count = max(24, Int(size.width / 5))
                                let step = size.width / CGFloat(count)
                                for i in 0..<count {
                                    let frac = CGFloat(i) / CGFloat(count)
                                    let amp = 0.25 + 0.72 * abs(sin(Double(i) * 0.73) * cos(Double(i) * 0.31))
                                    let barH = max(3, size.height * 0.78 * CGFloat(amp))
                                    let rect = CGRect(x: CGFloat(i) * step, y: (size.height - barH) / 2, width: max(1.8, step * 0.52), height: barH)
                                    context.fill(Path(roundedRect: rect, cornerRadius: 1), with: .color(frac <= progress ? accent : AppTheme.current.ink.opacity(0.24)))
                                }
                            }
                        } else if style == "WAVY" {
                            Canvas { context, size in
                                let midY = size.height / 2
                                var track = Path()
                                track.move(to: CGPoint(x: activeX, y: midY))
                                track.addLine(to: CGPoint(x: size.width, y: midY))
                                context.stroke(track, with: .color(AppTheme.current.ink.opacity(0.24)), lineWidth: 2)
                                var wave = Path()
                                var x: CGFloat = 0
                                while x <= activeX {
                                    let y = midY + sin(x * 0.28 + clock.position * 4) * 3.5
                                    if x == 0 { wave.move(to: CGPoint(x: x, y: y)) } else { wave.addLine(to: CGPoint(x: x, y: y)) }
                                    x += 2
                                }
                                context.stroke(wave, with: .color(accent), style: StrokeStyle(lineWidth: 2.2, lineCap: .round))
                            }
                        } else {
                            // SLIM / RING / Satanic thin ritual line
                            Capsule().fill(AppTheme.current.ink.opacity(0.24)).frame(height: 2)
                            Capsule().fill(accent).frame(width: max(2, activeX), height: 2.5)
                        }
                        if style != "WAVEFORM" {
                            Circle()
                                .fill(accent)
                                .frame(width: 9, height: 9)
                                .position(x: min(max(4.5, activeX), w - 4.5), y: h / 2)
                        }
                    }
                    .contentShape(Rectangle())
                    .gesture(DragGesture(minimumDistance: 0)
                        .onChanged { value in
                            let f = min(1, max(0, value.location.x / w))
                            scrub = Double(f) * total
                        }
                        .onEnded { value in
                            let f = min(1, max(0, value.location.x / w))
                            let target = Double(f) * total
                            scrub = target
                            player.seek(to: target)
                            DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { scrub = nil }
                        }
                    )
                }
                .frame(height: style == "WAVEFORM" ? 26 : 18)
            } else {
                Slider(value: Binding(get: { current }, set: { scrub = $0 }), in: 0...total) { editing in
                    if !editing, let s = scrub {
                        player.seek(to: s)
                        // Держим значение, пока плеер не доложит новую позицию.
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { scrub = nil }
                    }
                }
            }
            HStack {
                Text(formatDuration(ms: Int((scrub ?? clock.position) * 1000)))
                Spacer()
                Text(formatDuration(ms: Int(player.duration * 1000)))
            }
            .font(timeFont)
            .foregroundColor(AppTheme.current.softInk)
        }
    }
}
