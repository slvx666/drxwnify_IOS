import SwiftUI
import UIKit

/// Мини-плеер над навигацией (UI-051): тап разворачивает полный плеер, свайп в стороны листает треки.
/// На iOS 26+ компактный accessory оставляет основные действия, а развёрнутый показывает также подписку и скачивание.
struct MiniPlayerView: View {
    enum Style { case classic, accessory }

    static var classicHeight: CGFloat { UIMetrics.isNarrow ? 56 : 64 }

    let style: Style
    @Binding var showPlayer: Bool
    var accessoryExpanded = false
    @EnvironmentObject private var player: PlayerController
    @EnvironmentObject private var likes: LikeManager
    @EnvironmentObject private var downloads: DownloadManager

    var body: some View {
        let _ = RenderCount.hit("mini")
        if player.current == nil {
            if style == .accessory {
                EmptyView()
            }
        } else {
            switch style {
            case .classic:
                row
                    .cappedDynamicType(.large)
                    .padding(.leading, 12).padding(.trailing, 12)
                    .frame(height: Self.classicHeight)
                    .background(BlurView(style: .systemChromeMaterial))
                    .background(miniFill)
                    .overlay(SatanicOrnament("mini_player_frame"))
                    .overlay(Rectangle().fill(Color.secondary.opacity(0.25)).frame(height: 0.5), alignment: .top)
            case .accessory:
                row
                    .cappedDynamicType(.large)
                    .padding(.horizontal, 10)
                    .background(miniFill.clipShape(Capsule()))
                    .overlay(SatanicOrnament("mini_player_frame").opacity(0.68).clipShape(Capsule()))
            }
        }
    }

    @EnvironmentObject private var env: AppEnvironment
    @AppStorage("pureBlackMiniPlayer") private var pureBlackMiniPlayer = false
    private var miniBgStyle: String {
        env.prefs.settings.get(PK.miniPlayerBackgroundStyle) ?? "DEFAULT"
    }
    private var miniFill: Color {
        switch miniBgStyle {
        case "TRANSPARENT": return .clear
        case "PURE_BLACK": return .black
        case "BLUR": return (AppTheme.cardBackground ?? Color(.secondarySystemBackground)).opacity(0.45)
        case "GRADIENT": return (AppTheme.current.accent ?? Color.accentColor).opacity(0.18)
        default:
            if pureBlackMiniPlayer && AppTheme.current.shade == .night { return .black }
            return AppTheme.cardBackground?.opacity(0.76) ?? .clear
        }
    }

    private var actionSize: CGFloat {
        if style == .accessory {
            return UIMetrics.isNarrow ? 28 : 32
        }
        return circleSide
    }

    private struct ProgressRing: View {
        @ObservedObject var clock: PlaybackClock
        let duration: Double
        let side: CGFloat

        var body: some View {
            Circle().trim(from: 0, to: duration > 0 ? CGFloat(min(1, max(0, clock.position / duration))) : 0)
                .stroke(Color.accentColor, style: StrokeStyle(lineWidth: 2.5, lineCap: .round))
                .rotationEffect(.degrees(-90))
                .frame(width: side, height: side)
        }
    }

    private var playDisc: some View {
        let side: CGFloat = style == .classic ? (UIMetrics.isNarrow ? 44 : 52) : 36
        let inner: CGFloat = side - 6
        return Button(action: player.togglePlayPause) {
            ZStack {
                ArtworkView(url: player.current?.artworkUrl, size: inner, circle: true)
                Circle().fill(Color.black.opacity(0.35)).frame(width: inner, height: inner)
                Circle().stroke(Color.secondary.opacity(0.3), lineWidth: 2.5).frame(width: side, height: side)
                ProgressRing(clock: player.clock, duration: player.duration, side: side)
                if player.isLoading {
                    ProgressView().progressViewStyle(CircularProgressViewStyle(tint: .white))
                } else {
                    Image(systemName: player.isPlaying ? "pause.fill" : "play.fill")
                        .font(.system(size: style == .classic ? 18 : 13, weight: .bold)).foregroundColor(.white)
                }
            }
            .frame(width: side + 2, height: side + 2)
        }
        .buttonStyle(PlainButtonStyle())
    }

    private var row: some View {
        let rowSpacing: CGFloat = style == .accessory ? 6 : (UIMetrics.isNarrow ? 6 : 10)
        return HStack(spacing: rowSpacing) {
            playDisc
            HStack(spacing: 0) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(player.current?.title ?? "")
                        .font(AppTheme.current.heading(player.current?.title ?? "", size: 17, relativeTo: .subheadline))
                        .lineLimit(1)
                    Text(player.errorText ?? player.current?.artistNames ?? "")
                        .font(.caption)
                        .foregroundColor(player.errorText == nil ? .secondary : .red)
                        .lineLimit(1)
                }
                Spacer(minLength: 0)
            }
            .frame(maxHeight: .infinity)
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 0).onEnded { g in
                let dx = g.translation.width, dy = g.translation.height
                if abs(dx) < 24 && abs(dy) < 24 {
                    showPlayer = true
                } else if abs(dx) > abs(dy) {
                    if dx < -40 { player.skipNext() }
                    if dx > 40 { player.skipPrevious() }
                } else if dy < -30 {
                    showPlayer = true
                }
            })

            HStack(spacing: style == .accessory ? 4 : 6) {
                if style == .classic || accessoryExpanded {
                    FollowArtistButton(artistId: player.current?.artists.first?.id, size: actionSize, bordered: style == .classic)
                    downloadButton
                }
                Button(action: toggleLike) {
                    ThemeLikeIcon(liked: isLiked, size: style == .accessory ? 16 : 18)
                        .frame(width: actionSize, height: actionSize)
                        .contentShape(Rectangle())
                }
                .buttonStyle(PlainButtonStyle())
                .accessibility(label: Text(L("like")))
                .accessibility(addTraits: isLiked ? .isSelected : [])
            }
        }
        .foregroundColor(.primary)
    }

    private func miniActionLabel(_ symbol: String, tint: Color) -> some View {
        let iconSize: CGFloat = style == .accessory ? 14 : 15
        return Image(systemName: symbol)
            .font(.system(size: iconSize, weight: .semibold))
            .foregroundColor(tint)
            .frame(width: actionSize, height: actionSize)
            .overlay(
                Circle().stroke(Color.secondary.opacity(style == .classic ? 0.35 : 0.0), lineWidth: 1)
            )
            .contentShape(Circle())
    }

    private var isLiked: Bool { player.current.map(likes.isLiked) ?? false }

    private func toggleLike() {
        guard let t = player.current else { return }
        likes.toggle(t)
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
    }

    @ViewBuilder private var downloadButton: some View {
        if let t = player.current {
            switch downloads.states[t.id] {
            case .done:
                Button(action: { downloads.remove([t.id]) }) { miniActionLabel("arrow.down.circle.fill", tint: .accentColor) }
                    .buttonStyle(PlainButtonStyle())
                    .accessibility(label: Text(L("remove_download")))
            case .downloading(let p):
                Button(action: { downloads.cancel(t.id) }) {
                    ZStack {
                        miniActionLabel("xmark", tint: .secondary)
                        Circle().trim(from: 0, to: CGFloat(p)).stroke(Color.accentColor, lineWidth: 2)
                            .rotationEffect(.degrees(-90)).frame(width: actionSize, height: actionSize)
                    }
                }
                .buttonStyle(PlainButtonStyle())
            case .queued, .resolving:
                Button(action: { downloads.cancel(t.id) }) { miniActionLabel("xmark", tint: .secondary) }
                    .buttonStyle(PlainButtonStyle())
            default:
                Button(action: { downloads.download([t]) }) { miniActionLabel("arrow.down.to.line", tint: .primary) }
                    .buttonStyle(PlainButtonStyle())
                    .accessibility(label: Text(L("action_download")))
            }
        }
    }
}

var circleSide: CGFloat { UIMetrics.isNarrow ? 34 : 40 }

func circleLabel(_ symbol: String, tint: Color, side: CGFloat = circleSide, bordered: Bool = true) -> some View {
    Image(systemName: symbol)
        .font(.system(size: side < 34 ? 14 : 15, weight: .semibold))
        .foregroundColor(tint)
        .frame(width: side, height: side)
        .overlay(Circle().stroke(Color.secondary.opacity(bordered ? 0.35 : 0), lineWidth: 1))
        .contentShape(Circle())
}

struct FollowArtistButton: View {
    let artistId: String?
    var size: CGFloat = circleSide
    var bordered: Bool = true
    private var env: AppEnvironment { AppEnvironment.shared }
    @State private var following: Bool?
    private static var cache: [String: Bool] = [:]

    var body: some View {
        Button(action: toggle) {
            circleLabel(following == true ? "person.fill.checkmark" : "person",
                        tint: following == true ? .accentColor : .primary,
                        side: size,
                        bordered: bordered)
        }
        .buttonStyle(PlainButtonStyle())
        .disabled(artistId == nil || following == nil)
        .opacity(artistId == nil ? 0.4 : 1)
        .onAppear(perform: load)
        .onChange(of: artistId) { _ in load() }
    }

    private func load() {
        guard let id = artistId, !id.isEmpty else { following = nil; return }
        if let v = Self.cache[id] { following = v; return }
        following = nil
        let api = env.spotify
        Task {
            let v = (try? await api.isFollowingArtist(id)) ?? false
            await MainActor.run {
                Self.cache[id] = v
                if artistId == id { following = v }
            }
        }
    }

    private func toggle() {
        guard let id = artistId, let now = following else { return }
        following = !now
        Self.cache[id] = !now
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        let api = env.spotify
        Task {
            do {
                try await api.setFollowingArtist(id, follow: !now)
            } catch {
                await MainActor.run {
                    Self.cache[id] = now
                    if artistId == id { following = now }
                }
            }
        }
    }
}

struct BlurView: UIViewRepresentable {
    let style: UIBlurEffect.Style

    func makeUIView(context: Context) -> UIVisualEffectView {
        UIVisualEffectView(effect: UIBlurEffect(style: style))
    }

    func updateUIView(_ uiView: UIVisualEffectView, context: Context) {
        uiView.effect = UIBlurEffect(style: style)
    }
}
