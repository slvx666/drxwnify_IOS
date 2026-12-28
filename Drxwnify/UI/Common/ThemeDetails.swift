import SwiftUI

private func themeBundleImage(_ name: String) -> UIImage? {
    if let url = Bundle.main.url(forResource: name, withExtension: "png"),
       let image = UIImage(contentsOfFile: url.path) {
        return image
    }
    return UIImage(named: name)
}

struct ThemeLikeIcon: View {
    let liked: Bool
    var size: CGFloat = 18
    @AppStorage("appThemePreset") private var preset = AppTheme.standard.rawValue
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let theme = AppTheme(rawValue: preset) ?? .standard
        Group {
            if let icon = theme.likeIcon(liked, shade: scheme == .dark ? .night : .day),
               let image = themeBundleImage(icon) {
                Image(uiImage: image).renderingMode(.template).resizable().scaledToFit()
                    .frame(width: size * 1.16, height: size * (theme == .satanic ? 1.52 : 1.16))
            } else {
                Image(systemName: liked ? "heart.fill" : "heart").font(.system(size: size, weight: .semibold))
            }
        }
        .foregroundColor(liked ? (theme.accent ?? .red) : theme.ink)
        .accessibilityLabel(Text(L("like")))
        .accessibilityAddTraits(liked ? .isSelected : [])
    }
}

struct SatanicOrnament: View {
    let asset: String
    init(_ asset: String) { self.asset = asset }

    var body: some View {
        if AppTheme.current == .satanic, let image = themeBundleImage("satanic_" + asset) {
            Image(uiImage: image).renderingMode(.template).resizable()
                .foregroundColor(AppTheme.current.ink)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
        }
    }
}

struct ThemeHeading: View {
    let title: String
    @AppStorage("appThemePreset") private var preset = AppTheme.standard.rawValue

    var body: some View {
        let theme = AppTheme(rawValue: preset) ?? .standard
        Text(theme == .linux ? "$ " + title : title)
            .font(theme.heading(title, size: theme == .street ? 20 : 23))
            .foregroundColor(theme.accent ?? .accentColor)
            .lineLimit(2)
            .overlay(alignment: .bottomLeading) {
                if theme == .breakcore {
                    Rectangle().fill(theme.ink).frame(height: 1).offset(x: 2, y: 1).rotationEffect(.degrees(-1))
                }
            }
    }
}

extension View {
    /// Let the artwork behind the List show through its system scroll surface.
    @ViewBuilder func transparentThemeList() -> some View {
        if #available(iOS 16.0, *), AppTheme.current.hasArtwork {
            scrollContentBackground(.hidden)
        } else {
            self
        }
    }
}

extension LibraryAccent {
    static var onColorForButton: Color {
        guard let rgb = AppTheme.current.palette?.accent else { return Color(.systemBackground) }
        let r = Double((rgb >> 16) & 255), g = Double((rgb >> 8) & 255), b = Double(rgb & 255)
        return 0.2126 * r + 0.7152 * g + 0.0722 * b > 140 ? .black : .white
    }
}

/// Keep animations in a separate layer so the feed, artwork, and player do not update per frame.
struct ThemeEmbellishments: View {
    let theme: AppTheme
    let shade: AppTheme.Shade
    let animated: Bool

    private var moves: Bool {
        [.sakura, .gothic, .satanic, .linux, .synthwave, .gruvbox].contains(theme)
    }

    var body: some View {
        ZStack(alignment: .top) {
            switch theme {
            case .gruvbox, .catppuccin:
                HStack(spacing: 0) {
                    ForEach(ribbon, id: \.self) { rgb in
                        Color(UIColor(hex: rgb))
                    }
                }
                .frame(height: 3).padding(.top, 56).opacity(0.7)
            case .linux:
                Rectangle().strokeBorder(theme.ink.opacity(0.2), lineWidth: 1)
                    .padding(.horizontal, 4).padding(.vertical, 54)
            case .monochrome:
                if shade == .day {
                    Canvas { context, size in
                        for i in 0..<900 {
                            let p = CGPoint(x: themeUnit(i, 113, 71, 997) * size.width, y: themeUnit(i, 53, 19, 991) * size.height)
                            context.fill(Path(CGRect(origin: p, size: CGSize(width: 1, height: 1))), with: .color(.black.opacity(0.065)))
                        }
                    }
                }
            case .sakura:
                blossomBranch
            case .synthwave:
                Circle().fill(LinearGradient(colors: [.orange, .pink], startPoint: .top, endPoint: .bottom))
                    .frame(width: 200, height: 200).padding(.top, 72).opacity(0.08)
            case .gothic:
                RadialGradient(colors: [.clear, .black.opacity(shade == .night ? 0.35 : 0.1)],
                               center: .center, startRadius: 120, endRadius: 510)
            default: EmptyView()
            }
            if moves && animated {
                TimelineView(.animation(minimumInterval: 1.0 / 15)) { tick in
                    particles(time: tick.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 1440))
                }
            } else if moves && theme != .gruvbox {
                particles(time: 0)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .accessibilityHidden(true).allowsHitTesting(false)
    }

    private var ribbon: [UInt32] {
        theme == .gruvbox
            ? [0xFB4934, 0xFE8019, 0xFABD2F, 0xB8BB26, 0x8EC07C, 0x83A598, 0xD3869B]
            : [0xF5C2E7, 0xCBA6F7, 0x89B4FA, 0x94E2D5, 0xA6E3A1, 0xF9E2AF]
    }

    private var blossomBranch: some View {
        Canvas { context, size in
            var branch = Path()
            branch.move(to: CGPoint(x: size.width, y: 52))
            branch.addQuadCurve(to: CGPoint(x: size.width - 156, y: 148),
                                control: CGPoint(x: size.width - 58, y: 128))
            context.stroke(branch, with: .color(theme.ink.opacity(0.16)), lineWidth: 2.5)
            for i in 0..<10 {
                let t = CGFloat(i) / 10
                let x = size.width - 16 - 141 * t
                let y = 69 + 116 * t - 39 * t * t
                for j in 0..<5 {
                    let a = CGFloat(j) * 2 * CGFloat.pi / 5
                    let petal = CGRect(x: x + cos(a) * 6 - 4, y: y + sin(a) * 6 - 4, width: 8, height: 8)
                    context.fill(Path(ellipseIn: petal), with: .color(Color.pink.opacity(0.21)))
                }
            }
        }
    }

    private func particles(time: TimeInterval) -> some View {
        Canvas { context, size in
            guard size.width > 0, size.height > 0 else { return }
            if theme == .synthwave {
                grid(&context, size: size, phase: CGFloat(time / 2).truncatingRemainder(dividingBy: 1))
                return
            }
            if theme == .gruvbox {
                if Int(time * 2) % 2 == 0 {
                    context.fill(Path(CGRect(x: size.width - 20, y: 114, width: 8, height: 15)),
                                 with: .color(Color.orange.opacity(0.4)))
                }
                return
            }
            let tint = theme.accent ?? .primary
            let count = theme == .linux ? 8 : (theme == .sakura ? 21 : 46)
            for i in 0..<count {
                let start = themeUnit(i, 61, 11, 97)
                let phase = (start + CGFloat(time) / CGFloat(24 + (i % 5) * 6)).truncatingRemainder(dividingBy: 1)
                let x = themeUnit(i, 79, 17, 103) * size.width + 12 * sin(phase * 9 + CGFloat(i))
                let y = (theme == .satanic ? 1 - phase : phase) * size.height
                if theme == .linux {
                    let labels = ["$ drx --play", "pcm_s16le", "now_playing", "~/music", "curl -s", "queue[]", "flac", "shuffle"]
                    let text = Text(labels[i]).font(.system(size: 12, design: .monospaced)).foregroundColor(tint.opacity(0.08))
                    context.draw(text, at: CGPoint(x: x, y: y))
                } else {
                    let radius: CGFloat = theme == .sakura ? 5 : (i.isMultiple(of: 3) ? 1.4 : 0.8)
                    var layer = context
                    layer.translateBy(x: x, y: y)
                    layer.rotate(by: .radians(Double(phase) * 8 + Double(i)))
                    let rect = CGRect(x: -radius, y: -radius / 2, width: radius * 2, height: radius)
                    layer.fill(Path(ellipseIn: rect), with: .color(tint.opacity(theme == .sakura ? 0.34 : 0.22)))
                }
            }
        }
    }

    private func grid(_ context: inout GraphicsContext, size: CGSize, phase: CGFloat) {
        let horizon = size.height * 0.64
        var lines = Path()
        for i in -8...8 {
            lines.move(to: CGPoint(x: size.width / 2 + CGFloat(i * 16), y: horizon))
            lines.addLine(to: CGPoint(x: size.width / 2 + CGFloat(i * 90), y: size.height))
        }
        for i in 0..<12 {
            let t = (CGFloat(i) + phase) / 12
            let y = horizon + (size.height - horizon) * t * t
            lines.move(to: CGPoint(x: 0, y: y))
            lines.addLine(to: CGPoint(x: size.width, y: y))
        }
        context.stroke(lines, with: .color(.purple.opacity(0.16)), lineWidth: 1)
    }
}
