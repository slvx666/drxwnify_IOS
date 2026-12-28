import SwiftUI

struct VkExclusionsScreen: View {
    @ObservedObject var choices: VkLibraryChoices
    @State private var query = ""

    var body: some View {
        let entries = choices.snapshot.entries
        let rows = entries.filter { query.isEmpty || $0.value.localizedCaseInsensitiveContains(query) }
            .sorted { $0.value.localizedStandardCompare($1.value) == .orderedAscending }
        List { ThemedRows {
            Section(footer: Text(L("vk_exclusions_description"))) {
                if rows.isEmpty {
                    Text(L(entries.isEmpty ? "vk_exclusions_empty" : "no_results_found"))
                        .foregroundColor(.secondary)
                } else {
                    ForEach(rows, id: \.key) { entry in
                        HStack(spacing: 12) {
                            Text(entry.value).lineLimit(3)
                            Spacer()
                            Button(L("vk_exclusions_restore")) { choices.restore(entry.key) }
                                .buttonStyle(.borderless)
                                .accessibilityLabel(L("vk_exclusions_restore_semantics") + " " + entry.value)
                        }
                    }
                }
            }
        }}
        .themedList()
        .listStyle(.insetGrouped)
        .listMiniPlayerSpace()
        .searchable(text: $query, prompt: Text(L("search")))
        .navigationTitle(L("vk_exclusions_title"))
        .navigationBarTitleDisplayMode(.inline)
    }
}

struct VkExclusionsLink: View {
    @ObservedObject var choices: VkLibraryChoices

    var body: some View {
        if !choices.snapshot.scope.isEmpty {
            Section {
                NavigationLink(destination: VkExclusionsScreen(choices: choices)) {
                    Label(L("vk_exclusions_title"), systemImage: "heart.slash")
                    Spacer()
                    Text(String(choices.snapshot.entries.count)).foregroundColor(.secondary)
                }
            }
        }
    }
}
