import SwiftUI
import UIKit

extension AppTheme {
    static func restore(from store: TypedStore) {
        let defaults = UserDefaults.standard
        defaults.set(store.get(PK.appThemePreset) ?? AppTheme.standard.rawValue, forKey: "appThemePreset")
        defaults.set(store.get(PK.darkMode) ?? "AUTO", forKey: "darkMode")
        defaults.set(store.get(PK.pureBlack) ?? false, forKey: "pureBlack")
        defaults.set(store.get(PK.themeAnimations) ?? true, forKey: "themeAnimations")
        defaults.set(store.get(PK.pureBlackMiniPlayer) ?? false, forKey: "pureBlackMiniPlayer")
        current.applyAppearance()
    }

    static var mode: String { UserDefaults.standard.string(forKey: "darkMode") ?? "AUTO" }
    static var pureBlack: Bool { UserDefaults.standard.bool(forKey: "pureBlack") }
    var shade: Shade {
        shade(mode: Self.mode, pureBlack: Self.pureBlack, systemDark: UIScreen.main.traitCollection.userInterfaceStyle == .dark)
    }

    var palette: Palette? { colors(shade) }

    var preferredColorScheme: ColorScheme? {
        if Self.mode == "AUTO" && self != .satanic { return nil }
        return shade == .night ? .dark : .light
    }

    var ink: Color { palette.map { Color(UIColor(hex: $0.text)) } ?? .primary }
    var softInk: Color { palette.map { Color(UIColor(hex: $0.secondaryText)) } ?? .secondary }
    var hasArtwork: Bool { self != .standard }
    var headingFontName: String? {
        switch self {
        case .satanic: return "MetalMania-Regular"
        case .gothic: return "True Gothic Cyr"
        case .street: return "RubikWetPaint-Regular"
        case .breakcore: return "RubikGlitch-Regular"
        default: return nil
        }
    }

    // Metal Mania doesn't contain Cyrillic. Match the Android fallback instead of substituting SF.
    func heading(_ text: String, size: CGFloat = 22, relativeTo style: Font.TextStyle = .title3) -> Font {
        if self == .satanic && text.unicodeScalars.contains(where: { (0x0400...0x052F).contains($0.value) }) {
            return .custom("CormorantGaramond-Light", size: size + 2, relativeTo: style).weight(.bold)
        }
        if let face = headingFontName { return .custom(face, size: size, relativeTo: style) }
        return .system(style, design: monospaced ? .monospaced : .default).weight(.bold)
    }

    var secondaryFont: Font {
        if self == .gothic || self == .satanic {
            return .custom("CormorantGaramond-Light", size: 19, relativeTo: .body).weight(.semibold)
        }
        return self == .linux ? .system(.body, design: .monospaced) : .body
    }

    var monospaced: Bool { self == .gruvbox || self == .linux }
    static var current: AppTheme {
        AppTheme(rawValue: UserDefaults.standard.string(forKey: "appThemePreset") ?? "") ?? .standard
    }

    var accent: Color? { palette.map { Color(UIColor(hex: $0.accent)) } }
    /// Фон строк простых списков: на iOS 16+ ячейки иначе системно-чёрные при цветном фоне темы.
    /// Карточки сгруппированных списков (настройки): чуть светлее фона, как карточки Android (bg → surface на 30 %).
    static var cardBackground: Color? {
        guard let p = current.palette else { return nil }
        func mix(_ shift: Int) -> CGFloat {
            let a = CGFloat((p.background >> shift) & 0xFF), b = CGFloat((p.surface >> shift) & 0xFF)
            return (a + (b - a) * 0.3) / 255
        }
        return Color(red: Double(mix(16)), green: Double(mix(8)), blue: Double(mix(0)))
    }

    static var rowBackground: Color {
        if pureBlack && current.shade == .night && !current.isExperimental { return .black }
        return current.palette.map { Color(UIColor(hex: $0.background)) } ?? Color(.systemBackground)
    }

    var navigationFont: String? {
        // The large and inline navigation titles contain localized strings, including Cyrillic.
        self == .satanic && L("home").unicodeScalars.contains(where: { (0x0400...0x052F).contains($0.value) })
            ? "CormorantGaramond-Light" : headingFontName
    }

    /// Цвета UIKit-основы (списки, панели, навигация) — на них стоят экраны SwiftUI на iOS 15–25.
    func applyAppearance() {
        let tint = palette.map { UIColor(hex: $0.accent) }
        let bg = palette.map { _ in UIColor(Self.rowBackground) }
        let surface = palette.map { UIColor(hex: $0.surface) }
        let text = palette.map { UIColor(hex: $0.text) }
        UIView.appearance(whenContainedInInstancesOf: [UIAlertController.self]).tintColor = tint
        UITableView.appearance().backgroundColor = hasArtwork ? .clear : bg
        UITableViewCell.appearance().backgroundColor = surface
        UICollectionView.appearance().backgroundColor = hasArtwork ? .clear : bg

        let nav = UINavigationBarAppearance()
        if let bg = bg {
            if #available(iOS 26.0, *) {
                nav.configureWithDefaultBackground()
            } else {
                nav.configureWithOpaqueBackground()
                nav.backgroundColor = bg
                nav.shadowColor = .clear
            }
        } else {
            nav.configureWithDefaultBackground()
        }
        if let text = text {
            nav.titleTextAttributes = [.foregroundColor: text]
            nav.largeTitleTextAttributes = [.foregroundColor: text]
        }
        if let headingFontName = navigationFont, let titleFont = UIFont(name: headingFontName, size: 20), let largeFont = UIFont(name: headingFontName, size: 34) {
            nav.titleTextAttributes[.font] = titleFont
            nav.largeTitleTextAttributes[.font] = largeFont
        } else if monospaced {
            nav.titleTextAttributes[.font] = UIFont.monospacedSystemFont(ofSize: 17, weight: .semibold)
            nav.largeTitleTextAttributes[.font] = UIFont.monospacedSystemFont(ofSize: 32, weight: .bold)
        }
        UINavigationBar.appearance().standardAppearance = nav
        UINavigationBar.appearance().compactAppearance = nav
        UINavigationBar.appearance().scrollEdgeAppearance = nav
        UINavigationBar.appearance().tintColor = tint

        let tab = UITabBarAppearance()
        if let bg = bg {
            if #available(iOS 26.0, *) {
                tab.configureWithDefaultBackground()
            } else {
                tab.configureWithOpaqueBackground()
                tab.backgroundColor = bg
            }
        } else {
            tab.configureWithDefaultBackground()
        }
        UITabBar.appearance().standardAppearance = tab
        UITabBar.appearance().scrollEdgeAppearance = tab
        UITabBar.appearance().tintColor = tint
        UISwitch.appearance().onTintColor = tint
        UISlider.appearance().minimumTrackTintColor = tint

        // UIAppearance only affects new instances. Repaint the visible navigation stack in place.
        func update(_ controller: UIViewController) {
            if let n = controller as? UINavigationController {
                n.navigationBar.standardAppearance = nav
                n.navigationBar.compactAppearance = nav
                n.navigationBar.scrollEdgeAppearance = nav
                n.navigationBar.tintColor = tint
            }
            if let tabs = controller as? UITabBarController {
                tabs.tabBar.standardAppearance = tab
                tabs.tabBar.scrollEdgeAppearance = tab
                tabs.tabBar.tintColor = tint
            }
            controller.children.forEach(update)
            if let presented = controller.presentedViewController { update(presented) }
        }
        for scene in UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene }) {
            for window in scene.windows where window.isKeyWindow {
                if let root = window.rootViewController { update(root) }
            }
        }
    }
}

extension UIColor {
    convenience init(hex: UInt32) {
        self.init(red: CGFloat((hex >> 16) & 0xFF) / 255, green: CGFloat((hex >> 8) & 0xFF) / 255, blue: CGFloat(hex & 0xFF) / 255, alpha: 1)
    }
}

/// Тема на корне: акцент, фон экранов на `ScrollView` и шрифт.
struct ThemedRoot: ViewModifier {
    @AppStorage("appThemePreset") private var theme: AppTheme = .standard
    @AppStorage("darkMode") private var mode = "AUTO"
    @AppStorage("pureBlack") private var pureBlack = false
    @Environment(\.colorScheme) private var systemScheme

    func body(content: Content) -> some View {
        content
            .preferredColorScheme(theme.preferredColorScheme)
            .accentColor(theme.accent)
            .tint(theme.accent)
            .font(theme == .linux ? .system(.body, design: .monospaced) : .body)
            .background(AppTheme.rowBackground.ignoresSafeArea())
            .onChange(of: systemScheme) { _ in
                if AppTheme.mode == "AUTO" { theme.applyAppearance() }
            }
    }
}

extension View {
    /// Строка простого списка в цвет фона темы.
    func themedRow() -> some View { listRowBackground(AppTheme.current.hasArtwork ? Color.clear : AppTheme.rowBackground) }
}

/// Строки сгруппированного списка в цвете карточек темы. На iOS 16+ списки сделаны на UICollectionView,
/// и `UITableViewCell.appearance()` их не красит — без этого настройки оставались системно-серыми при цветной теме.
struct ThemedRows<Content: View>: View {
    let content: Content
    init(@ViewBuilder content: () -> Content) { self.content = content() }

    var body: some View {
        Group { content }.listRowBackground(AppTheme.cardBackground?.opacity(AppTheme.current.isExperimental ? 0.84 : 1))
    }
}

/// Фон сгруппированного списка — фон темы (iOS 16+; раньше его красил `UITableView.appearance()`).
struct ThemedListBackground: ViewModifier {
    func body(content: Content) -> some View {
        if #available(iOS 16.0, *), AppTheme.current.hasArtwork {
            content.scrollContentBackground(.hidden).background(ThemeBackdrop(.home))
        } else if AppTheme.current.hasArtwork {
            content.background(ThemeBackdrop(.home))
        } else {
            content
        }
    }
}

extension View {
    func themedList() -> some View { modifier(ThemedListBackground()) }
}

/// Цвет библиотеки (выбранные фишки, закрепления, годы) — цвет основного аккаунта в оттенке темы,
/// как `libraryAccent()` / `ServiceColors.themed` на Android: Spotify зелёный, Яндекс жёлтый, ВК синий; без аккаунта — акцент темы.
enum LibraryAccent {
    static func color(_ source: CatalogSource? = MainAccount.shared.main) -> Color {
        guard let s = source else { return .accentColor }
        let hex: UInt32
        let theme = AppTheme.current
        if let accent = theme.accent, theme.isExperimental || theme == .monochrome || theme.shade == .day { return accent }
        switch (theme, s) {
        case (.standard, .SPOTIFY): hex = 0x1ED760
        case (.standard, .YANDEX): hex = 0xFFCC00
        case (.standard, .VK): hex = 0x2787F5
        case (.standard, .YOUTUBE): hex = 0xFF0000
        case (.gruvbox, .SPOTIFY): hex = 0xB8BB26
        case (.gruvbox, .YANDEX): hex = 0xFABD2F
        case (.gruvbox, .VK): hex = 0x83A598
        case (.gruvbox, .YOUTUBE): hex = 0xFB4934
        case (.catppuccin, .SPOTIFY): hex = 0xA6E3A1
        case (.catppuccin, .YANDEX): hex = 0xF9E2AF
        case (.catppuccin, .VK): hex = 0x89B4FA
        case (.catppuccin, .YOUTUBE): hex = 0xF38BA8
        case (.synthwave, .SPOTIFY): hex = 0x72F1B8
        case (.synthwave, .YANDEX): hex = 0xFEDE5D
        case (.synthwave, .VK): hex = 0x36F9F6
        case (.synthwave, .YOUTUBE): hex = 0xFF7C93
        case (.sakura, .SPOTIFY): hex = 0x9CCB9A
        case (.sakura, .YANDEX): hex = 0xE8C77A
        case (.sakura, .VK): hex = 0x9DB8E0
        case (.sakura, .YOUTUBE): hex = 0xE89A9A
        case (.linux, .SPOTIFY): hex = 0x8AE234
        case (.linux, .YANDEX): hex = 0xFCE94F
        case (.linux, .VK): hex = 0x729FCF
        case (.linux, .YOUTUBE): hex = 0xEF2929
        case (.monochrome, _): hex = 0xFFFFFF
        case (.satanic, _): hex = AppTheme.satanic.palette?.accent ?? 0xD0D0D0
        case (.gothic, _): hex = 0xB9A6C4
        case (.street, _): hex = 0xE38BD2
        case (.breakcore, _): hex = 0xA69BD6
        }
        return Color(UIColor(hex: hex))
    }

    /// Текст поверх цвета: чёрный на светлом, белый на тёмном.
    static func onColor(_ source: CatalogSource? = MainAccount.shared.main) -> Color {
        guard source != nil else { return Color(.systemBackground) }
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        UIColor(color(source)).getRed(&r, green: &g, blue: &b, alpha: &a)
        return 0.2126 * r + 0.7152 * g + 0.0722 * b > 0.45 ? .black : .white
    }
}
