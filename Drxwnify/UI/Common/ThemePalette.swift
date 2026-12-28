import Foundation

/// Имена и палитры совпадают с AppThemes.kt и MonoThemes.kt.
enum AppTheme: String, CaseIterable, Identifiable {
    case standard = "STANDARD", gruvbox = "GRUVBOX", linux = "LINUX", sakura = "SAKURA", synthwave = "SYNTHWAVE", catppuccin = "CATPPUCCIN", monochrome = "MONOCHROME"
    case satanic = "SATANIC", gothic = "GOTHIC", street = "STREET", breakcore = "BREAKCORE"

    var id: String { rawValue }

    var titleKey: String { "app_theme_" + rawValue.lowercased() }
    var descriptionKey: String { titleKey + "_desc" }
    var isExperimental: Bool {
        switch self {
        case .satanic, .gothic, .street, .breakcore: return true
        default: return false
        }
    }

    struct Palette: Equatable {
        var accent: UInt32
        var background: UInt32
        var surface: UInt32
        var text: UInt32
        var secondaryText: UInt32
    }

    enum Shade: Equatable {
        case day, dusk, night
    }

    /// На Android сумерки хранятся как тёмный режим без pureBlack.
    func shade(mode: String, pureBlack: Bool, systemDark: Bool) -> Shade {
        let dark = mode == "ON" || (mode != "OFF" && systemDark)
        guard dark else { return .day }
        return self == .satanic && !pureBlack ? .dusk : .night
    }

    func colors(_ shade: Shade) -> Palette? {
        let dark = shade == .night
        switch self {
        case .standard: return nil
        case .gruvbox:
            return dark
                ? Palette(accent: 0xFABD2F, background: 0x282828, surface: 0x3C3836, text: 0xEBDBB2, secondaryText: 0xBDAE93)
                : Palette(accent: 0xB57614, background: 0xFBF1C7, surface: 0xEBDBB2, text: 0x3C3836, secondaryText: 0x665C54)
        case .linux:
            return dark
                ? Palette(accent: 0xFABD2F, background: 0x1D2021, surface: 0x32302F, text: 0xEBDBB2, secondaryText: 0xA89984)
                : Palette(accent: 0x9D6A0B, background: 0xF9F5D7, surface: 0xEBDBB2, text: 0x282828, secondaryText: 0x665C54)
        case .sakura:
            return dark
                ? Palette(accent: 0xF4A7BB, background: 0x1C171F, surface: 0x3A2E38, text: 0xF2E4EA, secondaryText: 0xD6C1CB)
                : Palette(accent: 0xB83E66, background: 0xFFF7F9, surface: 0xF6DFE6, text: 0x2B1D23, secondaryText: 0x5A4249)
        case .synthwave:
            return dark
                ? Palette(accent: 0xFF4FA8, background: 0x1A1033, surface: 0x34265A, text: 0xF3E8FF, secondaryText: 0xCBB8EE)
                : Palette(accent: 0xC2186F, background: 0xFBF5FF, surface: 0xEADFF7, text: 0x221A33, secondaryText: 0x4E4263)
        case .catppuccin:
            return dark
                ? Palette(accent: 0xCBA6F7, background: 0x1E1E2E, surface: 0x313244, text: 0xCDD6F4, secondaryText: 0xBAC2DE)
                : Palette(accent: 0x8839EF, background: 0xEFF1F5, surface: 0xDCE0E8, text: 0x4C4F69, secondaryText: 0x5C5F77)
        case .monochrome:
            return dark
                ? Palette(accent: 0xFFFFFF, background: 0x0A0A0A, surface: 0x1F1F1F, text: 0xF2F2F2, secondaryText: 0xA8A8A8)
                : Palette(accent: 0x151515, background: 0xE3E1DC, surface: 0xD1CFCA, text: 0x111111, secondaryText: 0x4A4947)
        case .satanic:
            if shade == .dusk {
                return Palette(accent: 0x0B0907, background: 0xA0957B, surface: 0x968A71, text: 0x0B0907, secondaryText: 0x2C271F)
            }
            return dark
                ? Palette(accent: 0xD0D0D0, background: 0x080808, surface: 0x171717, text: 0xE5E5E5, secondaryText: 0xA0A0A0)
                : Palette(accent: 0x0A0A0A, background: 0xD4CFC0, surface: 0xCEC7B4, text: 0x0A0A0A, secondaryText: 0x3F3C36)
        case .gothic:
            return dark
                ? Palette(accent: 0xB9A6C4, background: 0x0E0C10, surface: 0x221D27, text: 0xE6E0EA, secondaryText: 0xA69DAE)
                : Palette(accent: 0x574766, background: 0xDDD9D7, surface: 0xC8C3C2, text: 0x1C1820, secondaryText: 0x4C4551)
        case .street:
            return dark
                ? Palette(accent: 0xE38BD2, background: 0x121212, surface: 0x282828, text: 0xEDEDED, secondaryText: 0xA3A3A3)
                : Palette(accent: 0x9A3C88, background: 0xD7D6D2, surface: 0xC2C1BD, text: 0x141414, secondaryText: 0x464543)
        case .breakcore:
            return dark
                ? Palette(accent: 0xA69BD6, background: 0x08080C, surface: 0x1B1B24, text: 0xE4E4EC, secondaryText: 0x9A9AB0)
                : Palette(accent: 0x4C4480, background: 0xD2D2D8, surface: 0xBEBEC6, text: 0x121218, secondaryText: 0x45455A)
        }
    }

    func tabIcon(home: Bool, selected: Bool) -> String? {
        let suffix = selected ? "filled" : "outline"
        switch self {
        case .satanic:
            if home { return selected ? "theme_pentagram_active" : "theme_pentagram_outline" }
            return "theme_cross_inverted_\(suffix)"
        case .gothic: return home ? "theme_arch_\(suffix)" : "theme_cross_\(suffix)"
        case .street: return home ? "theme_crown_\(suffix)" : "theme_spray_\(suffix)"
        case .breakcore: return home ? "theme_crossed_box_\(suffix)" : "theme_glitch_bars"
        default: return nil
        }
    }

    func likeIcon(_ liked: Bool, shade: Shade) -> String? {
        let suffix = liked ? "filled" : "outline"
        switch self {
        case .satanic:
            guard liked else { return "theme_heart_outline" }
            return shade == .night ? "theme_heart_dagger_filled" : "theme_heart_dagger_filled_light"
        case .gothic: return "theme_cross_\(suffix)"
        case .street: return "theme_crown_\(suffix)"
        case .breakcore: return "theme_heart_broken_\(suffix)"
        default: return nil
        }
    }
}
