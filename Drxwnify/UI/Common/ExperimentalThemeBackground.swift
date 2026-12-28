import SwiftUI

enum ThemeRoute: String { case home, library, chat, player }

/// Each tab, pushed screen and player owns its background. A presented sheet must not
/// change the route of the view underneath it.
struct ThemeBackdrop: View {
    let route: ThemeRoute
    @Environment(\.colorScheme) private var colorScheme
    @AppStorage("appThemePreset") private var preset = AppTheme.standard.rawValue
    @AppStorage("darkMode") private var mode = "AUTO"
    @AppStorage("pureBlack") private var pureBlack = false
    @AppStorage("themeAnimations") private var animations = true
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var phase

    init(_ route: ThemeRoute) { self.route = route }

    var body: some View {
        let theme = AppTheme(rawValue: preset) ?? .standard
        let shade = theme.shade(mode: mode, pureBlack: pureBlack, systemDark: colorScheme == .dark)
        ZStack {
            AppTheme.rowBackground
            if theme.hasArtwork {
                ExperimentalThemeBackground(theme: theme, route: route, shade: shade)
                ThemeEmbellishments(theme: theme, shade: shade, animated: animations && !reduceMotion && phase == .active)
            }
        }
        .ignoresSafeArea()
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

struct ExperimentalThemeBackground: View {
    let theme: AppTheme
    let route: ThemeRoute
    let shade: AppTheme.Shade

    @ViewBuilder private func image(_ base: String, satanic: Bool = false) -> some View {
        let suffix = shade == .night ? "" : (satanic && shade == .dusk ? "_dusk" : "_light")
        // WebP files are copied as standalone bundle resources. Extensionless UIImage lookup
        // does not reliably find them. Clip inside the proposed bounds to keep text on screen.
        if let file = Bundle.main.url(forResource: base + route.rawValue + suffix, withExtension: "webp"),
           let image = ThemeImageCache.image(at: file) {
            GeometryReader { proxy in
                Image(uiImage: image)
                    .resizable()
                    .scaledToFill()
                    .frame(width: proxy.size.width, height: proxy.size.height)
                    .clipped()
                    .opacity(satanic ? 0.96 : 0.88)
            }
        }
    }

    var body: some View {
        switch theme {
        case .satanic:
            image("satanic_", satanic: true)
        case .gothic:
            image("gothic_")
        case .street:
            Canvas { context, size in
                let paint = (theme.accent ?? .pink).opacity(0.32)
                let ink = Color.primary.opacity(0.06)
                for index in 0..<500 {
                    let x = themeUnit(index, 83, 29, 101) * size.width
                    let y = themeUnit(index, 47, 17, 103) * size.height
                    let radius = 0.4 + themeUnit(index, 31, 7, 97)
                    context.fill(Path(ellipseIn: CGRect(x: x, y: y, width: radius, height: radius)), with: .color(ink))
                }
                for (x, y, radius) in [(0.04, 0.08, 26.0), (0.97, 0.42, 20.0), (0.1, 0.94, 30.0)] {
                    splatter(&context, center: CGPoint(x: size.width * x, y: size.height * y), radius: radius, color: paint, seed: Int(x * 1000))
                }
                for index in 0..<5 {
                    let x = size.width * (0.05 + themeUnit(index, 73, 11, 97) * 0.9)
                    let length = 20 + themeUnit(index, 37, 5, 89) * 70
                    drip(&context, x: x, length: length, width: 2 + themeUnit(index, 19, 3, 83) * 2, color: paint)
                }
                for (x, y, radius) in [(0.9, 0.07, 9.0), (0.12, 0.5, 7.0), (0.88, 0.86, 8.0)] {
                    sparkle(&context, center: CGPoint(x: size.width * x, y: size.height * y), radius: radius, color: paint)
                }
                var halo = Path()
                halo.addEllipse(in: CGRect(x: size.width * 0.8 - 34, y: size.height * 0.13 - 34, width: 68, height: 68))
                context.stroke(halo, with: .color(paint), lineWidth: 5)
                for index in 0..<140 {
                    let x = themeUnit(index, 61, 13, 107) * size.width
                    let y = themeUnit(index, 43, 23, 109) * size.height
                    let radius = 0.6 + themeUnit(index, 29, 5, 113) * 1.6
                    context.fill(Path(ellipseIn: CGRect(x: x, y: y, width: radius, height: radius)), with: .color(paint))
                }
            }
        case .breakcore:
            Canvas { context, size in
                let line = Color.primary.opacity(0.045)
                var y: CGFloat = 0
                while y < size.height {
                    context.fill(Path(CGRect(x: 0, y: y, width: size.width, height: 1)), with: .color(line))
                    y += 3
                }
                let grain = Color.primary.opacity(0.1)
                for index in 0..<160 {
                    let x = themeUnit(index, 67, 11, 101) * size.width
                    let y = themeUnit(index, 41, 19, 103) * size.height
                    let width = 1 + themeUnit(index, 23, 7, 97) * 5
                    context.fill(Path(CGRect(x: x, y: y, width: width, height: 1)), with: .color(grain))
                }
                let pen = Color.primary.opacity(0.32)
                for index in 0..<5 {
                    let x = themeUnit(index, 53, 3, 97) * size.width * 0.9
                    let y = (0.04 + CGFloat(index) * 0.19) * size.height
                    scribble(&context, origin: CGPoint(x: x, y: y), size: CGSize(width: size.width * 0.12, height: 35), color: pen, seed: index * 31 + 5)
                }
                shakyLine(&context, from: CGPoint(x: size.width * 0.97, y: size.height * 0.05), to: CGPoint(x: size.width * 0.93, y: size.height * 0.5), color: pen, seed: 900)
            }
        default:
            EmptyView()
        }
    }
}

func themeUnit(_ index: Int, _ multiplier: Int, _ offset: Int, _ modulus: Int) -> CGFloat {
    CGFloat((index * multiplier + offset) % modulus) / CGFloat(modulus - 1)
}

private func splatter(_ context: inout GraphicsContext, center: CGPoint, radius: CGFloat, color: Color, seed: Int) {
    for index in 0..<24 {
        let angle = themeUnit(index, 37, seed, 101) * .pi * 2
        let distance = themeUnit(index, 61, seed, 103) * radius
        let size = 0.8 + themeUnit(index, 17, seed, 97) * 3
        let point = CGPoint(x: center.x + cos(angle) * distance, y: center.y + sin(angle) * distance)
        context.fill(Path(ellipseIn: CGRect(x: point.x, y: point.y, width: size, height: size)), with: .color(color))
    }
}

private func drip(_ context: inout GraphicsContext, x: CGFloat, length: CGFloat, width: CGFloat, color: Color) {
    var path = Path()
    path.move(to: CGPoint(x: x - width, y: 0))
    path.addLine(to: CGPoint(x: x - width * 0.5, y: length))
    path.addQuadCurve(to: CGPoint(x: x + width * 0.5, y: length), control: CGPoint(x: x, y: length + width * 2))
    path.addLine(to: CGPoint(x: x + width, y: 0))
    path.closeSubpath()
    context.fill(path, with: .color(color))
}

private func sparkle(_ context: inout GraphicsContext, center: CGPoint, radius: CGFloat, color: Color) {
    var path = Path()
    path.move(to: CGPoint(x: center.x, y: center.y - radius))
    path.addQuadCurve(to: CGPoint(x: center.x, y: center.y + radius), control: CGPoint(x: center.x + radius * 0.25, y: center.y))
    path.move(to: CGPoint(x: center.x - radius, y: center.y))
    path.addQuadCurve(to: CGPoint(x: center.x + radius, y: center.y), control: CGPoint(x: center.x, y: center.y - radius * 0.25))
    context.stroke(path, with: .color(color), lineWidth: 1.5)
}

private func shakyLine(_ context: inout GraphicsContext, from: CGPoint, to: CGPoint, color: Color, seed: Int) {
    var path = Path()
    path.move(to: from)
    for index in 1...12 {
        let t = CGFloat(index) / 12
        let jitter = (themeUnit(index, 43, seed, 97) - 0.5) * 5
        path.addLine(to: CGPoint(x: from.x + (to.x - from.x) * t + jitter, y: from.y + (to.y - from.y) * t - jitter))
    }
    context.stroke(path, with: .color(color), lineWidth: 1.3)
}

private func scribble(_ context: inout GraphicsContext, origin: CGPoint, size: CGSize, color: Color, seed: Int) {
    for line in 0..<3 {
        var path = Path()
        for index in 0..<9 {
            let point = CGPoint(x: origin.x + CGFloat(index) / 8 * size.width, y: origin.y + themeUnit(index, 37 + line * 4, seed, 101) * size.height)
            if index == 0 { path.move(to: point) } else { path.addLine(to: point) }
        }
        context.stroke(path, with: .color(color), lineWidth: 1.2)
    }
}

private enum ThemeImageCache {
    static let cache: NSCache<NSURL, UIImage> = {
        let images = NSCache<NSURL, UIImage>()
        images.totalCostLimit = 45 * 1024 * 1024
        return images
    }()

    static func image(at url: URL) -> UIImage? {
        if let hit = cache.object(forKey: url as NSURL) { return hit }
        guard let value = UIImage(contentsOfFile: url.path) else { return nil }
        let bytes = value.cgImage.map { $0.height * $0.bytesPerRow } ?? 0
        cache.setObject(value, forKey: url as NSURL, cost: bytes)
        return value
    }
}
