import Foundation

private func sortingTrack(_ id: String, _ name: String, _ artist: String, _ duration: Int) -> SpotifyTrack {
    var track = SpotifyTrack()
    track.id = id
    track.name = name
    track.artists = [SpotifySimpleArtist(id: nil, name: artist, uri: nil)]
    track.durationMs = duration
    return track
}

func testSpotifyTrackSorting() {
    section("Сортировка плейлистов Spotify")

    let tracks = [
        sortingTrack("1", "beta", "Zoe", 200_000),
        sortingTrack("2", "Alpha", "alice", 100_000),
        sortingTrack("3", "alpha", "Bob", 300_000),
    ]
    let original = SpotifyTrackSort.sorted(tracks, by: .original, descending: false) { $0 }
    expect(original.map { $0.id } == ["1", "2", "3"], "исходный порядок сохраняется")
    let reversed = SpotifyTrackSort.sorted(tracks, by: .original, descending: true) { $0 }
    expect(reversed.map { $0.id } == ["3", "2", "1"], "исходный порядок можно обратить")
    let names = SpotifyTrackSort.sorted(tracks, by: .name, descending: false) { $0 }
    expect(names.map { $0.id } == ["2", "3", "1"], "названия без учёта регистра, равные стабильны")
    let artists = SpotifyTrackSort.sorted(tracks, by: .artist, descending: false) { $0 }
    expect(artists.map { $0.id } == ["2", "3", "1"], "артист сортируется по первому исполнителю")
    let durations = SpotifyTrackSort.sorted(tracks, by: .duration, descending: true) { $0 }
    expect(durations.map { $0.id } == ["3", "1", "2"], "длительность по убыванию")

    let items = tracks.map { SpotifyPlaylistTrack(addedAt: nil, track: $0, uid: "uid-" + $0.id) }
    let sortedItems = SpotifyTrackSort.sorted(items, by: .name, descending: true) { $0.track }
    expect(sortedItems.map { $0.uid ?? "" } == ["uid-1", "uid-3", "uid-2"], "метаданные строк плейлиста не теряются")
}
