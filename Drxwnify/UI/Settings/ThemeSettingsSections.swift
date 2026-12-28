import SwiftUI

struct ThemeSettingsSections: View {
    @EnvironmentObject private var env: AppEnvironment
    @Environment(\.colorScheme) private var colorScheme
    @ObservedObject var settings: TypedStore
    @State private var changingIcon = false
    @State private var iconError: String?
    @State private var currentIcon = AppIconOption(rawValue: UIApplication.shared.alternateIconName ?? "") ?? .standard

    private var selected: AppTheme {
        AppTheme(rawValue: settings.get(PK.appThemePreset) ?? "") ?? .standard
    }

    private var mode: String {
        let value = settings.get(PK.darkMode) ?? "AUTO"
        return value == "ON" && selected == .satanic && settings.get(PK.pureBlack) != true ? "DUSK" : value
    }

    var body: some View {
        Section(header: Text(L("theme_mode"))) {
            Picker(L("theme_mode"), selection: Binding(get: { mode }, set: env.setThemeMode)) {
                Text(L("ios_mode_auto")).tag("AUTO")
                Text(L("ios_mode_day")).tag("OFF")
                if selected == .satanic { Text(L("satanic_dusk")).tag("DUSK") }
                Text(L("ios_mode_night")).tag("ON")
            }
            .pickerStyle(.segmented)
            .accessibilityIdentifier("theme.mode")
            if selected != .satanic && mode != "OFF" {
                themeToggle("pure_black", PK.pureBlack)
            }
            themeToggle("pure_black_mini_player", PK.pureBlackMiniPlayer)
            if selected != .standard {
                themeToggle("theme_animations", PK.themeAnimations, defaultValue: true)
            }
        }
        Section(header: Text(L("app_theme_title"))) {
            grid(AppTheme.allCases.filter { !$0.isExperimental })
        }
        Section(header: Text(L("experimental_themes_title"))) {
            grid(AppTheme.allCases.filter(\.isExperimental))
        }
        Section(header: Text(L("app_icon_title"))) {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 65), spacing: 10)], spacing: 12) {
                ForEach(AppIconOption.allCases) { icon in
                    iconCell(icon)
                }
            }
            .padding(.vertical, 6)
            .alert(L("ios_icon_failed"), isPresented: Binding(get: { iconError != nil }, set: { if !$0 { iconError = nil } })) {
                Button("OK") { iconError = nil }
            } message: { Text(iconError ?? "") }
        }
    }

    private func themeToggle(_ key: String, _ pref: PrefKey<Bool>, defaultValue: Bool = false) -> some View {
        Toggle(L(key), isOn: Binding(
            get: { settings.get(pref) ?? defaultValue },
            set: { settings.set(pref, $0); env.refreshTheme() }
        ))
        .tint(selected.accent)
    }

    private func grid(_ themes: [AppTheme]) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 127), spacing: 10)], spacing: 10) {
                ForEach(themes) { theme in
                    let active = theme == selected
                    let shade = active ? selected.shade : (colorScheme == .dark ? AppTheme.Shade.night : .day)
                    Button {
                        env.setTheme(active ? .standard : theme)
                    } label: {
                        ThemeCard(theme: theme, shade: shade, selected: active)
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("theme." + theme.rawValue)
                    .accessibilityLabel(Text(L(theme.titleKey)))
                    .accessibilityHint(Text(L(theme == .standard ? "ios_theme_standard" : theme.descriptionKey)))
                    .accessibilityAddTraits(active ? .isSelected : [])
                }
            }
            if themes.contains(selected) {
                Text(L(selected == .standard ? "ios_theme_standard" : selected.descriptionKey))
                    .font(.footnote).foregroundColor(AppTheme.current.softInk).fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(.vertical, 4)
    }

    private func iconCell(_ icon: AppIconOption) -> some View {
        let current = icon == currentIcon
        let image = icon == .standard ? "AppIcon60x60" : "AppIcon-" + icon.rawValue + "60x60"
        return Button {
            guard !current, !changingIcon else { return }
            guard UIApplication.shared.supportsAlternateIcons else { iconError = L("ios_icon_unsupported"); return }
            changingIcon = true
            UIApplication.shared.setAlternateIconName(icon.alternateIconName) { error in
                DispatchQueue.main.async {
                    changingIcon = false
                    if let error { iconError = error.localizedDescription } else { currentIcon = icon }
                }
            }
        } label: {
            VStack(spacing: 5) {
                Image(image).resizable().scaledToFit().frame(width: 56, height: 56)
                    .clipShape(RoundedRectangle(cornerRadius: 13, style: .continuous))
                    .padding(3)
                    .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .strokeBorder(current ? Color.accentColor : .clear, lineWidth: 2))
                Text(icon.displayName).font(.caption).lineLimit(1).minimumScaleFactor(0.7)
            }
        }
        .buttonStyle(.plain)
        .disabled(changingIcon)
        .accessibilityLabel(Text(icon.displayName))
        .accessibilityAddTraits(current ? .isSelected : [])
    }
}

private struct ThemeCard: View {
    let theme: AppTheme
    let shade: AppTheme.Shade
    let selected: Bool

    var body: some View {
        let palette = theme.colors(shade)
        let ink = palette.map { Color(UIColor(hex: $0.text)) } ?? Color.primary
        let accent = palette.map { Color(UIColor(hex: $0.accent)) } ?? Color.accentColor
        let fill = palette.map { Color(UIColor(hex: $0.background)) } ?? Color(.secondarySystemGroupedBackground)
        let border = RoundedRectangle(cornerRadius: theme == .linux ? 4 : 14, style: .continuous)
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 6) {
                if let icon = theme.tabIcon(home: true, selected: true) {
                    Image(icon).renderingMode(.template).resizable().scaledToFit().frame(width: 21, height: 21)
                        .foregroundColor(accent)
                } else {
                    ForEach(0..<3, id: \.self) { n in
                        Circle().fill(n == 0 ? accent : ink.opacity(n == 1 ? 0.7 : 0.35)).frame(width: 11, height: 11)
                    }
                }
                Spacer()
                Image(systemName: selected ? "checkmark.circle.fill" : "circle")
                    .foregroundColor(selected ? accent : ink.opacity(0.36))
            }
            .frame(height: 22)
            Text(L(theme.titleKey)).font(theme.heading(L(theme.titleKey), size: 20, relativeTo: .headline))
                .foregroundColor(ink).lineLimit(1).minimumScaleFactor(0.66)
        }
        .padding(12)
        .frame(maxWidth: .infinity, minHeight: 82, alignment: .leading)
        .background(fill.overlay(ExperimentalThemeBackground(theme: theme, route: .home, shade: shade)))
        .clipShape(border)
        .overlay(border.strokeBorder(selected ? accent : ink.opacity(0.22), lineWidth: selected ? 2 : 1))
        .contentShape(border)
    }
}
