import Foundation

/// Предзагрузка аудиопотоков для первых результатов поиска (Android SearchPrefetch.kt).
/// Ищет источник и ссылку заранее, чтобы при нажатии трек начал играть мгновенно.
final class SearchPrefetch {
    static let shared = SearchPrefetch()

    private var prefetchTask: Task<Void, Never>?

    func start(tracks: [SpotifyTrack], engine: AudioFallbackEngine) {
        prefetchTask?.cancel()
        let targets = Array(tracks.filter { !$0.id.isEmpty }.prefix(2))
        guard !targets.isEmpty else { return }

        prefetchTask = Task {
            try? await Task.sleep(nanoseconds: 700_000_000) // 700ms debounce
            if Task.isCancelled { return }

            for track in targets {
                if Task.isCancelled { return }
                let query = AudioQuery(
                    catalogId: track.id,
                    title: track.name,
                    artists: track.artists.map { $0.name },
                    album: track.album?.name,
                    durationMs: track.durationMs,
                    isrc: nil
                )
                _ = try? await engine.resolve(query)
            }
        }
    }

    func cancel() {
        prefetchTask?.cancel()
        prefetchTask = nil
    }
}
