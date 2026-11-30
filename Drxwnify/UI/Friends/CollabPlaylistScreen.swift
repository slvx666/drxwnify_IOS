import SwiftUI

struct CollabPlaylistScreen: View {
    let owner: String
    let playlistId: String
    @EnvironmentObject private var env: AppEnvironment
    @Environment(\.dismiss) private var dismiss
    @ObservedObject private var manager = CollabPlaylistManager.shared
    @State private var adding = false
    @State private var editing = false
    @State private var sharing = false
    @State private var confirmingDelete = false
    @State private var selecting = false
    @State private var selected = Set<Int>()

    private var key: String { "\(owner):\(playlistId)" }
    private var playlist: CollabPlaylist? { manager.remote[key] ?? manager.playlists.first { $0.id == playlistId && $0.ownerPubkey == owner } }
    private var isOwner: Bool { env.friends.profile?.pubkey == owner }
    private var queue: [CollabTrack] { playlist.map(CollabRules.fairQueue) ?? [] }

    var body: some View {
        List {
            if let playlist {
                Section {
                    Button(action: { play() }) {
                        Label(L("play"), systemImage: "play.fill")
                    }
                    .disabled(queue.isEmpty)
                    Button(action: { adding = true }) {
                        Label(L("collab_add_track"), systemImage: "plus")
                    }
                    Button(action: { sharing = true }) {
                        Label(L("collab_share_link"), systemImage: "square.and.arrow.up")
                    }
                    if isOwner {
                        Button(action: { editing = true }) {
                            Label(L("settings"), systemImage: "gearshape")
                        }
                    }
                }
                Section(header: Text("\(playlist.tracks.count) • \(playlist.contributorsCount)")) {
                    ForEach(Array(queue.enumerated()), id: \.element.addedAt) { index, track in
                        HStack(spacing: 10) {
                            if selecting {
                                Image(systemName: selected.contains(index) ? "checkmark.circle.fill" : "circle")
                                    .foregroundColor(.accentColor)
                            }
                            ArtworkView(url: track.cover, size: 46, cornerRadius: 5)
                            VStack(alignment: .leading, spacing: 3) {
                                Text(track.title).font(.body).lineLimit(2)
                                    .foregroundColor(track.played ? .secondary : .primary)
                                Text(track.artist).font(.caption).foregroundColor(.secondary).lineLimit(1)
                                Text(L("collab_added_by", track.addedByName)).font(.caption2).foregroundColor(.secondary)
                            }
                            Spacer()
                            if let color = track.colorHex {
                                Circle().fill(Color(collabHex: color)).frame(width: 12, height: 12)
                            }
                        }
                        .contentShape(Rectangle())
                        .onTapGesture {
                            if selecting {
                                if selected.contains(index) { selected.remove(index) } else { selected.insert(index) }
                            } else {
                                env.player.play(queue.map { $0.ref.track }, startIndex: index, title: playlist.name, origin: .list)
                            }
                        }
                        .swipeActions(edge: .trailing) {
                            if isOwner || (track.addedByPubkey == env.friends.profile?.pubkey && !track.played) {
                                Button(role: .destructive) {
                                    manager.sendRemove(owner: owner, playlistId: playlistId, trackId: track.id)
                                } label: { Label(L("collab_delete_track"), systemImage: "trash") }
                            }
                        }
                        .swipeActions(edge: .leading) {
                            if isOwner {
                                Button {
                                    let original = playlist.tracks.firstIndex { $0.addedAt == track.addedAt } ?? index
                                    manager.setPlayed(playlistId, index: original, played: !track.played)
                                } label: { Image(systemName: track.played ? "arrow.uturn.backward" : "checkmark") }
                            }
                        }
                    }
                    .onMove { source, destination in
                        guard isOwner, let from = source.first, queue.indices.contains(from) else { return }
                        let to = destination > from ? destination - 1 : destination
                        guard queue.indices.contains(to) else { return }
                        guard let originalFrom = playlist.tracks.firstIndex(where: { $0.addedAt == queue[from].addedAt }),
                              let originalTo = playlist.tracks.firstIndex(where: { $0.addedAt == queue[to].addedAt }) else { return }
                        manager.moveOwn(playlistId, from: originalFrom, to: originalTo)
                    }
                    if queue.isEmpty {
                        Text(L("collab_empty_tracks")).foregroundColor(.secondary)
                        Text(L("collab_empty_tracks_desc")).font(.caption).foregroundColor(.secondary)
                    }
                }
            } else {
                ProgressView()
            }
            Color.clear.frame(height: 1).listRowBackground(Color.clear).miniPlayerInset()
        }
        .navigationTitle(playlist?.name ?? L("collab_playlists_title"))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .navigationBarTrailing) {
                if isOwner && !queue.isEmpty {
                    Button(selecting ? L("collab_deselect_all") : L("edit")) {
                        selecting.toggle()
                        selected.removeAll()
                    }
                }
            }
            ToolbarItemGroup(placement: .bottomBar) {
                if selecting && !selected.isEmpty {
                    Button(L("collab_play_selected")) { play(indices: selected) }
                    Menu(L("collab_palette_title")) {
                        ForEach(CollabPalette.colors, id: \.self) { color in
                            Button(action: { manager.applyColor(playlistId, indices: originalIndices(selected), color: color) }) {
                                Label(color, systemImage: "circle.fill")
                            }
                        }
                        Button(L("collab_palette_clear")) { manager.applyColor(playlistId, indices: originalIndices(selected), color: nil) }
                    }
                    Button(L("collab_delete_selected"), role: .destructive) {
                        manager.removeOwn(playlistId, indices: originalIndices(selected))
                        selected.removeAll()
                        selecting = false
                    }
                }
            }
        }
        .onAppear { manager.watch(owner: owner, id: playlistId) }
        .onDisappear { manager.unwatch(owner: owner, id: playlistId) }
        .sheet(isPresented: $adding) { CollabAddTrackSheet(owner: owner, playlistId: playlistId) }
        .sheet(isPresented: $editing) {
            if let playlist { CollabSettingsSheet(playlist: playlist, onDelete: { dismiss() }) }
        }
        .sheet(isPresented: $sharing) {
            if let playlist { ShareSheet(items: [CollabRules.shareLink(owner: owner, id: playlistId, title: playlist.name)]) }
        }
    }

    private func originalIndices(_ indices: Set<Int>) -> Set<Int> {
        guard let playlist else { return [] }
        return Set(indices.compactMap { index in
            guard queue.indices.contains(index) else { return nil }
            return playlist.tracks.firstIndex { $0.addedAt == queue[index].addedAt }
        })
    }

    private func play(indices: Set<Int>? = nil) {
        guard let playlist else { return }
        let chosen = indices.map { indices in queue.enumerated().filter { indices.contains($0.offset) }.map { $0.element } }
            ?? queue.filter { !$0.played }
        env.player.play(chosen.map { $0.ref.track }, title: playlist.name, origin: .list)
    }
}

private struct CollabAddTrackSheet: View {
    let owner: String
    let playlistId: String
    @EnvironmentObject private var env: AppEnvironment
    @Environment(\.dismiss) private var dismiss
    @State private var query = ""
    @State private var results: [SpotifyTrack] = []
    @State private var loading = false

    var body: some View {
        AdaptiveNavigation {
            List {
                ForEach(results) { track in
                    Button(action: { add(track) }) {
                        HStack {
                            ArtworkView(url: track.album?.images.best(minWidth: 100), size: 44, cornerRadius: 5)
                            VStack(alignment: .leading) {
                                Text(track.name).foregroundColor(.primary).lineLimit(2)
                                Text(track.artistNames).font(.caption).foregroundColor(.secondary).lineLimit(1)
                            }
                        }
                    }
                }
                if loading { ProgressView() }
            }
            .navigationTitle(L("collab_add_track"))
            .searchable(text: $query, prompt: L("search"))
            .onSubmit(of: .search, search)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button(L("cancel")) { dismiss() } } }
        }
    }

    private func search() {
        loading = true
        Task {
            let found = (try? await env.spotify.search(query))?.tracks ?? []
            await MainActor.run {
                results = found
                loading = false
            }
        }
    }

    private func add(_ track: SpotifyTrack) {
        let ref = FriendsHub.TrackRef(title: track.name, artist: track.artistNames, catalogId: track.id,
                                      mediaId: nil, cover: track.album?.images.best(minWidth: 300), durationMs: Int64(track.durationMs))
        CollabPlaylistManager.shared.sendAdd(owner: owner, playlistId: playlistId, tracks: [ref])
        dismiss()
    }
}

private struct CollabSettingsSheet: View {
    let playlist: CollabPlaylist
    let onDelete: () -> Void
    @ObservedObject private var manager = CollabPlaylistManager.shared
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @State private var roundRobin = true
    @State private var allowByLink = true
    @State private var maxTracks = 5
    @State private var confirmingDelete = false

    var body: some View {
        AdaptiveNavigation {
            List {
                TextField(L("collab_playlist_name_hint"), text: $name)
                Toggle(L("collab_party_round_robin"), isOn: $roundRobin)
                Picker(L("collab_access_toggle"), selection: $allowByLink) {
                    Text(L("collab_access_friends_and_link")).tag(true)
                    Text(L("collab_access_friends_only")).tag(false)
                }
                Stepper("\(L("collab_limit_per_friend")): \(maxTracks)", value: $maxTracks, in: 1...50)
                Button(L("collab_delete_playlist"), role: .destructive) { confirmingDelete = true }
            }
            .listStyle(InsetGroupedListStyle())
            .navigationTitle(L("settings"))
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button(L("cancel")) { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button(L("save")) {
                        manager.updateSettings(playlist.id, name: name, roundRobin: roundRobin, allowByLink: allowByLink, maxTracks: maxTracks)
                        dismiss()
                    }
                }
            }
            .onAppear {
                name = playlist.name
                roundRobin = playlist.roundRobin
                allowByLink = playlist.allowByLink
                maxTracks = playlist.maxTracksPerUser
            }
            .confirmationDialog(L("collab_delete_playlist"), isPresented: $confirmingDelete) {
                Button(L("delete"), role: .destructive) {
                    manager.delete(playlist.id)
                    onDelete()
                }
            }
        }
    }
}

private enum CollabPalette {
    static let colors = ["#E53935", "#FB8C00", "#FDD835", "#43A047", "#00897B", "#1E88E5", "#8E24AA", "#D81B60", "#8D6E63"]
}

private extension Color {
    init(collabHex: String) {
        let value = UInt64(collabHex.dropFirst(), radix: 16) ?? 0
        self.init(red: Double((value >> 16) & 255) / 255, green: Double((value >> 8) & 255) / 255, blue: Double(value & 255) / 255)
    }
}
