import SwiftUI

struct AccountSetupScreen: View {
    let source: CatalogSource
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        List {
            Section {
                HStack(spacing: 14) {
                    Image(systemName: source.symbol)
                        .font(.largeTitle)
                        .foregroundColor(.accentColor)
                    VStack(alignment: .leading, spacing: 4) {
                        Text(L("account_linked_title", source.title)).font(.title3.weight(.semibold))
                        Text(L("account_linked_subtitle")).font(.subheadline).foregroundColor(.secondary)
                    }
                }
                .padding(.vertical, 8)
            }
            AccountCommonSection(source: source)
            Section {
                Button(L("account_setup_done")) { dismiss() }.frame(maxWidth: .infinity)
            }
        }
        .themedList()
        .listStyle(InsetGroupedListStyle())
        .listMiniPlayerSpace()
        .navigationTitle(source.title)
        .navigationBarTitleDisplayMode(.inline)
    }
}
