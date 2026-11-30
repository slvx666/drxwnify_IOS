import SwiftUI

@MainActor
final class SpotifyPreloadModel: ObservableObject {
    enum State {
        case idle
        case fetchingPlaylists
        case counting(Int)
        case converting(Int, Int)
        case completed
        case cancelled
        case error(String)
    }

    @Published private(set) var state: State = .idle
    private var job: Task<Void, Never>?

    func start(api: SpotifyAPI, audio: AudioFallbackEngine) {
        guard case .idle = state else { return }
        state = .fetchingPlaylists
        job = Task { await run(api: api, audio: audio) }
    }

    func cancel() {
        job?.cancel()
    }

    private func run(api: SpotifyAPI, audio: AudioFallbackEngine) async {
        do {
            var tracks: [String: SpotifyTrack] = [:]
            let entries = try await allPlaylists(api: api, folderUri: nil)
            for entry in entries where entry.kind == .playlist {
                try Task.checkCancellation()
                var offset = 0
                while true {
                    let page = try await api.playlistTracks(entry.id, limit: 100, offset: offset)
                    let items = page.items.map(\.track).filter { !$0.isLocal && !$0.id.isEmpty }
                    for track in items { tracks[track.id] = track }
                    offset += items.count
                    if items.isEmpty || offset >= page.total { break }
                }
            }

            var likedOffset = 0
            while true {
                try Task.checkCancellation()
                let page = try await api.playlistTracks("liked_songs", limit: 50, offset: likedOffset)
                let items = page.items.map(\.track).filter { !$0.isLocal && !$0.id.isEmpty }
                for track in items { tracks[track.id] = track }
                likedOffset += items.count
                if items.isEmpty || likedOffset >= page.total { break }
            }

            let list = Array(tracks.values)
            state = .counting(list.count)
            for (index, track) in list.enumerated() {
                try Task.checkCancellation()
                _ = await audio.resolve(Track(track).audioQuery)
                state = .converting(index + 1, list.count)
            }
            state = .completed
        } catch is CancellationError {
            state = .cancelled
        } catch {
            state = .error(error.localizedDescription)
        }
    }

    private func allPlaylists(api: SpotifyAPI, folderUri: String?) async throws -> [SpotifyLibraryEntry] {
        var result: [SpotifyLibraryEntry] = []
        var offset = 0
        while true {
            try Task.checkCancellation()
            let page = try await api.myLibrary(filter: "Playlists", folderUri: folderUri, limit: 50, offset: offset)
            for entry in page.items {
                if entry.kind == .folder {
                    result.append(contentsOf: try await allPlaylists(api: api, folderUri: entry.uri))
                } else if entry.kind == .playlist {
                    result.append(entry)
                }
            }
            offset += page.items.count
            if page.items.isEmpty || offset >= page.total { break }
        }
        return result
    }
}

struct SpotifyPreloadScreen: View {
    @EnvironmentObject private var env: AppEnvironment
    @Environment(\.dismiss) private var dismiss
    @StateObject private var model = SpotifyPreloadModel()

    var body: some View {
        VStack(spacing: 20) {
            Spacer()
            content.padding(.horizontal, 24)
            Spacer()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color(.systemGroupedBackground))
        .navigationTitle(L("spotify_preload_songs"))
        .navigationBarTitleDisplayMode(.inline)
        .task { model.start(api: env.spotify, audio: env.audio) }
        .onDisappear { model.cancel() }
    }

    @ViewBuilder private var content: some View {
        switch model.state {
        case .idle:
            Text(L("spotify_preload_songs_description"))
                .foregroundColor(.secondary)
                .multilineTextAlignment(.center)
            Button(L("spotify_preload_start")) { model.start(api: env.spotify, audio: env.audio) }
        case .fetchingPlaylists:
            Text(L("spotify_preload_fetching_playlists"))
            ProgressView()
            cancelButton
        case let .counting(total):
            Text(String(format: L("spotify_preload_counting"), total))
            ProgressView()
            cancelButton
        case let .converting(current, total):
            Text(String(format: L("spotify_preload_converting"), current, total))
            ProgressView(value: total > 0 ? Double(current) / Double(total) : 0)
            cancelButton
        case .completed:
            Text(L("spotify_preload_completed"))
            Button(L("back_button_desc")) { dismiss() }
        case .cancelled:
            Text(L("spotify_preload_cancelled"))
            Button(L("back_button_desc")) { dismiss() }
        case let .error(message):
            Text(message).foregroundColor(.red).multilineTextAlignment(.center)
            Button(L("back_button_desc")) { dismiss() }
        }
    }

    private var cancelButton: some View {
        Button(L("cancel"), role: .cancel) { model.cancel() }
    }
}
