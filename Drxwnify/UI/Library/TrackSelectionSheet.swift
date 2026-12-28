import SwiftUI

private struct TrackSelectionStartKey: EnvironmentKey {
    static var defaultValue: (([Track]) -> Void)? = nil
}

extension EnvironmentValues {
    var trackSelectionStart: (([Track]) -> Void)? {
        get { self[TrackSelectionStartKey.self] }
        set { self[TrackSelectionStartKey.self] = newValue }
    }
}

struct SelectableTrackList<Content: View>: View {
    var editing: Binding<Bool>? = nil
    let content: Content

    @State private var tracks: [Track] = []
    @State private var selected = Set<String>()
    @State private var selecting = false

    init(editing: Binding<Bool>? = nil, @ViewBuilder content: () -> Content) {
        self.editing = editing
        self.content = content()
    }

    var body: some View {
        let isEditing = selecting || editing?.wrappedValue == true
        List(selection: $selected) {
            content
        }
        .transparentThemeList()
        .environment(\.trackSelectionStart, { tracks in
            self.tracks = tracks
            selected.removeAll()
            selecting = true
        })
        .environment(\.editMode, .constant(isEditing ? .active : .inactive))
        .modifier(TrackSelectionActions(tracks: tracks, selected: $selected, selecting: $selecting))
    }
}

private struct TrackSelectionActions: ViewModifier {
    let tracks: [Track]
    @Binding var selected: Set<String>
    @Binding var selecting: Bool

    @EnvironmentObject private var env: AppEnvironment
    @EnvironmentObject private var player: PlayerController
    @EnvironmentObject private var downloads: DownloadManager
    @ObservedObject private var blocked = BlockedTracks.shared
    @State private var shareItems: [Any]?
    @State private var filesToSave: [URL]?
    @State private var notice: String?
    @State private var sending: [Track]?
    @State private var adding: TrackBatch?

    private var picked: [Track] { tracks.filter { selected.contains($0.id) } }
    private var allBlocked: Bool { !picked.isEmpty && picked.allSatisfy(blocked.isBlocked) }

    func body(content: Content) -> some View {
        content
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    if selecting { Button(L("ios_done")) { finish() } }
                }
                ToolbarItem(placement: .navigationBarTrailing) {
                    if selecting {
                        Button(selected.count == tracks.count ? L("ios_select_none") : L("ios_select_all")) {
                            selected = selected.count == tracks.count ? [] : Set(tracks.map(\.id))
                        }
                    }
                }
                ToolbarItemGroup(placement: .bottomBar) {
                    if selecting {
                        HStack(spacing: 0) {
                            action(L("ios_to_playlist"), "text.badge.plus") { adding = TrackBatch(tracks: picked) }
                            action(L("add_to_queue"), "text.append") {
                                player.addToQueue(picked)
                                finish()
                            }
                            action(L("action_download"), "arrow.down.to.line") {
                                downloads.download(picked)
                                finish()
                            }
                            action(L(allBlocked ? "ios_unblock" : "ios_block"), allBlocked ? "checkmark.circle" : "nosign") {
                                blocked.set(picked, blocked: !allBlocked)
                            }
                            Menu {
                                Button(action: { sending = picked }) { Label(L("ios_send"), systemImage: "arrowshape.turn.up.right") }
                                Button(action: { shareDownloaded(toFiles: false) }) { Label(L("ios_send_files"), systemImage: "square.and.arrow.up") }
                                Button(action: { shareDownloaded(toFiles: true) }) { Label(L("ios_save_to_files"), systemImage: "folder") }
                                Button(action: { exportList("csv") }) { Label(L("ios_export_csv"), systemImage: "tablecells") }
                                Button(action: { exportList("m3u") }) { Label(L("ios_export_m3u"), systemImage: "music.note.list") }
                            } label: {
                                Image(systemName: "ellipsis.circle")
                            }
                        }
                        .disabled(picked.isEmpty)
                    }
                }
            }
            .sheet(isPresented: Binding(get: { shareItems != nil }, set: { if !$0 { shareItems = nil } })) {
                ShareSheet(items: shareItems ?? [])
            }
            .background(EmptyView().sheet(isPresented: Binding(get: { filesToSave != nil }, set: { if !$0 { filesToSave = nil } })) {
                ExportToFiles(urls: filesToSave ?? [])
            })
            .background(EmptyView().sheet(isPresented: Binding(get: { sending != nil }, set: { if !$0 { sending = nil } })) {
                SendTracksSheet(tracks: sending ?? []).environmentObject(env).environmentObject(downloads)
            })
            .background(EmptyView().sheet(item: $adding) { batch in
                AddToPlaylistSheet(batch: batch).environmentObject(env).environmentObject(downloads)
            })
            .alert(isPresented: Binding(get: { notice != nil }, set: { if !$0 { notice = nil } })) {
                Alert(title: Text(notice ?? ""))
            }
    }

    private func action(_ title: String, _ symbol: String, _ run: @escaping () -> Void) -> some View {
        Button(action: run) {
            VStack(spacing: 4) {
                Image(systemName: symbol).font(.system(size: 18))
                Text(title).font(.system(size: 10)).lineLimit(2).multilineTextAlignment(.center).minimumScaleFactor(0.8)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, minHeight: 52)
        }
        .foregroundColor(picked.isEmpty ? .secondary : .primary)
    }

    private func shareDownloaded(toFiles: Bool) {
        let urls = downloads.exportCopies(picked)
        if urls.isEmpty { notice = L("ios_no_downloaded_selected"); return }
        if toFiles { filesToSave = urls } else { shareItems = urls }
    }

    private func exportList(_ ext: String) {
        let text = ext == "csv" ? PlaylistExporter.csv(picked) : PlaylistExporter.m3u(picked)
        if let url = PlaylistExporter.file(text, name: "Drxwnify", ext: ext) { shareItems = [url] }
    }

    private func finish() {
        selected.removeAll()
        selecting = false
    }
}
