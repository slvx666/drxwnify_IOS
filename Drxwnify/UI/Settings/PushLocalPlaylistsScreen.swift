import SwiftUI

struct PushLocalPlaylistsScreen: View {
    @EnvironmentObject private var env: AppEnvironment
    @ObservedObject private var remote = RemotePlaylists.shared
    @ObservedObject private var mainAccount = MainAccount.shared
    @State private var picked: Set<String> = []
    @State private var loaded = false

    private var main: CatalogSource? { mainAccount.main }

    var body: some View {
        List {
            if let main = main {
                Section(footer: Text(L("push_local_explain", main.title))) {
                    ForEach(remote.importedPlaylists()) { playlist in
                        let job = remote.jobs.first { $0.localId == playlist.id && $0.target == main.rawValue }
                        row(playlist, job: job, main: main)
                    }
                }
                Section {
                    Button(L("push_local_start", picked.count, main.title)) {
                        remote.push(Array(picked), to: main)
                        picked.removeAll()
                    }
                    .disabled(picked.isEmpty || !remote.canCreate(main))
                }
            } else {
                Text(L("transfer_no_main"))
            }
        }
        .themedList()
        .listStyle(InsetGroupedListStyle())
        .listMiniPlayerSpace()
        .navigationTitle(L("push_local_screen_title"))
        .navigationBarTitleDisplayMode(.inline)
        .onAppear {
            remote.refreshImports()
            guard !loaded, let main = main else { return }
            picked = Set(remote.importedPlaylists().map(\.id).filter { !remote.isPushed($0, main) })
            loaded = true
        }
    }

    @ViewBuilder private func row(_ playlist: RemotePlaylists.ImportedPlaylist,
                                  job: RemotePlaylists.Job?, main: CatalogSource) -> some View {
        let selectable = job == nil || job?.step == .FAILED
        Button {
            guard selectable else { return }
            if picked.contains(playlist.id) { picked.remove(playlist.id) } else { picked.insert(playlist.id) }
        } label: {
            HStack {
                VStack(alignment: .leading, spacing: 4) {
                    Text(playlist.name).foregroundColor(.primary).lineLimit(1)
                    status(job).font(.caption).foregroundColor(job?.step == .FAILED ? .red : .secondary)
                    if let job = job, job.step == .FILL, job.total > 0 {
                        ProgressView(value: Double(job.cursor), total: Double(job.total))
                    }
                }
                Spacer()
                if selectable { Image(systemName: picked.contains(playlist.id) ? "checkmark.circle.fill" : "circle") }
            }
        }
        .buttonStyle(.plain)
    }

    @ViewBuilder private func status(_ job: RemotePlaylists.Job?) -> some View {
        switch job?.step {
        case nil: Text(L("push_state_app_only"))
        case .CREATE: Text(L("push_state_queued"))
        case .FILL: Text(L("push_state_filling", job?.cursor ?? 0, job?.total ?? 0))
        case .DONE:
            if let missing = job?.missing, !missing.isEmpty { Text(L("push_state_done_missing", missing.count)) }
            else { Text(L("push_state_done")) }
        case .FAILED: Text(L("push_state_failed", job?.error ?? ""))
        }
    }
}
