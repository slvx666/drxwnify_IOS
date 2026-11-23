import SwiftUI

/// Настройки SponsorBlock — перенос `ui/screens/settings/SponsorBlockSettings.kt`.
struct SponsorBlockSettingsScreen: View {
    @ObservedObject var settings: TypedStore
    @State private var cleared = false

    private var enabled: Bool { settings.get(PK.sponsorBlockEnabled) ?? false }
    private var selected: Set<String> { SponsorBlockManager.activeCategories(settings: settings) }

    var body: some View {
        List { ThemedRows {
            Section(footer: Text(L("sponsorblock_desc"))) {
                PrefToggle(title: L("sponsorblock"), key: PK.sponsorBlockEnabled, defaultValue: false, settings: settings)
                if enabled {
                    PrefToggle(title: L("sponsorblock_show_toast"), key: PK.sponsorBlockShowToast, defaultValue: true, settings: settings)
                }
            }

            if enabled {
                Section(header: Text(L("sponsorblock_categories"))) {
                    ForEach(SponsorBlockManager.allCategories, id: \.self) { category in
                        Toggle(L(SponsorBlockManager.localizationKey(for: category)), isOn: Binding(
                            get: { selected.contains(category) },
                            set: { on in
                                var next = selected
                                if on { next.insert(category) } else { next.remove(category) }
                                SponsorBlockManager.setActiveCategories(next, settings: settings)
                            }
                        ))
                    }
                }
            }

            Section(footer: Text(L("sponsorblock_attribution"))) {
                Button(cleared ? "✓" : L("clear")) {
                    SponsorBlockManager.shared.clearCache()
                    cleared = true
                    DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { cleared = false }
                }
            }
            Color.clear.frame(height: 1).listRowBackground(Color.clear).miniPlayerInset()
        }}
        .themedList()
        .listStyle(InsetGroupedListStyle())
        .navigationTitle(L("sponsorblock"))
        .navigationBarTitleDisplayMode(.inline)
    }
}
