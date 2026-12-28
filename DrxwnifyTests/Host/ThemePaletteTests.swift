import Foundation

func testThemePalette() {
    section("Палитры, режимы и иконки")
    let t = AppTheme.satanic
    expect(t.shade(mode: "OFF", pureBlack: true, systemDark: true) == .day, "Явный дневной режим сильнее pureBlack")
    expect(t.shade(mode: "ON", pureBlack: false, systemDark: false) == .dusk, "Сумерки из Android")
    expect(t.shade(mode: "ON", pureBlack: true, systemDark: false) == .night, "Ночь из Android")
    expect(t.shade(mode: "AUTO", pureBlack: false, systemDark: false) == .day, "Светлая системная схема")
    expect(t.shade(mode: "AUTO", pureBlack: false, systemDark: true) == .dusk, "Тёмная системная схема")
    expect(t.colors(.dusk)?.background == 0xA0957B && t.colors(.dusk)?.surface == 0x968A71, "Палитра старой бумаги")
    expect(t.likeIcon(true, shade: .day) == "theme_heart_dagger_filled_light", "Светлый кинжал")
    expect(t.likeIcon(true, shade: .night) == "theme_heart_dagger_filled", "Ночной кинжал")
    expect(t.tabIcon(home: true, selected: true) == "theme_pentagram_active", "Активная вкладка Главная")
    expect(t.tabIcon(home: false, selected: false) == "theme_cross_inverted_outline", "Неактивная вкладка Библиотека")
    for theme in AppTheme.allCases where theme != .standard {
        expect(theme.colors(.day) != theme.colors(.night), "Две палитры " + theme.rawValue)
        expect(theme.isExperimental == (theme.likeIcon(true, shade: .night) != nil), "Замена лайка " + theme.rawValue)
        if theme != .satanic {
            expect(theme.shade(mode: "ON", pureBlack: false, systemDark: false) == .night, "Обычная ночная тема " + theme.rawValue)
        }
    }
}
