import SwiftUI

struct ArtistDiscographyScreen: View {
    enum ReleaseFilter: String, CaseIterable {
        case all, albums, singles, compilations
        var title: String {
            switch self {
            case .all: return L("disc_all")
            case .albums: return L("albums")
            case .singles: return L("singles_and_eps")
            case .compilations: return L("ios_compilations")
            }
        }
    }
    enum ReleaseSort: String, CaseIterable {
        case newest, oldest, name
        var title: String {
            switch self {
            case .newest: return L("disc_sort_newest")
            case .oldest: return L("disc_sort_oldest")
            case .name: return L("disc_sort_name")
            }
        }
    }

    let artistId: String
    let name: String
    @EnvironmentObject private var env: AppEnvironment
    @State private var releases: [SpotifyAlbum]?
    @State private var error: String?
    @State private var filter = ReleaseFilter.all
    @State private var sort = ReleaseSort.newest

    private var shown: [SpotifyAlbum] {
        let filtered = (releases ?? []).filter { album in
            switch filter {
            case .all: return true
            case .albums: return album.albumType?.lowercased() == "album"
            case .singles: return ["single", "ep"].contains(album.albumType?.lowercased() ?? "")
            case .compilations: return album.albumType?.lowercased() == "compilation"
            }
        }
        switch sort {
        case .newest: return filtered.sorted { ($0.releaseDate ?? "") > ($1.releaseDate ?? "") }
        case .oldest: return filtered.sorted { ($0.releaseDate ?? "9999") < ($1.releaseDate ?? "9999") }
        case .name: return filtered.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
        }
    }

    var body: some View {
        SelectableTrackList {
            ForEach(shown, id: \.id) { album in
                ArtistReleaseSection(album: album, artistId: artistId)
            }
            if shown.isEmpty, releases != nil {
                Text(L("disc_nothing")).foregroundColor(.secondary)
            }
            LoadStatusRow(isLoading: releases == nil && error == nil, error: error, retry: load)
            Color.clear.frame(height: 1).listRowBackground(Color.clear).miniPlayerInset()
        }
        .listStyle(PlainListStyle())
        .navigationTitle(name)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItemGroup(placement: .navigationBarTrailing) {
                Menu {
                    Picker(L("disc_all"), selection: $filter) {
                        ForEach(ReleaseFilter.allCases, id: \.self) { Text($0.title).tag($0) }
                    }
                } label: { Image(systemName: "line.3.horizontal.decrease.circle") }
                Menu {
                    Picker(L("disc_sort_newest"), selection: $sort) {
                        ForEach(ReleaseSort.allCases, id: \.self) { Text($0.title).tag($0) }
                    }
                } label: { Image(systemName: "arrow.up.arrow.down") }
            }
        }
        .onAppear(perform: load)
    }

    private func load() {
        guard releases == nil else { return }
        error = nil
        Task {
            do {
                let page = try await env.spotify.artistDiscography(artistId)
                let all = page.albums + page.singles + page.compilations
                var seen = Set<String>()
                let unique = all.filter { seen.insert($0.id).inserted }
                await MainActor.run { releases = unique }
            } catch {
                await MainActor.run { self.error = error.localizedDescription }
            }
        }
    }
}

private struct ArtistReleaseSection: View {
    let album: SpotifyAlbum
    let artistId: String
    @EnvironmentObject private var env: AppEnvironment
    @State private var tracks: [SpotifyTrack]?

    private var shownTracks: [SpotifyTrack] { tracks ?? [] }

    var body: some View {
        Section {
            if let tracks = tracks {
                ForEach(Array(tracks.enumerated()), id: \.offset) { index, track in
                    SpotifyTrackRow(track: track, context: tracks, index: index, queueTitle: album.name,
                                    origin: .album)
                }
            } else {
                ProgressView().frame(maxWidth: .infinity, alignment: .center)
            }
        } header: {
            VStack(alignment: .leading, spacing: 10) {
                HStack(alignment: .top, spacing: 12) {
                    NavigationLink(destination: SpotifyAlbumScreen(albumId: album.id, name: album.name)) {
                        HStack(spacing: 12) {
                            ArtworkView(url: album.images.best(minWidth: 250), size: 76, cornerRadius: 7)
                            VStack(alignment: .leading, spacing: 4) {
                                Text(album.name).font(.headline).foregroundColor(.primary).multilineTextAlignment(.leading)
                                Text([album.releaseDate?.prefix(4).description, shownTracks.isEmpty ? nil : LPlural("n_song", shownTracks.count)].compactMap { $0 }.joined(separator: " • "))
                                    .font(.caption).foregroundColor(.secondary)
                            }
                        }
                    }
                    Spacer()
                    CollectionMenuButton(tracks: shownTracks.map { Track($0) }, title: album.name, origin: .album)
                }
                if !shownTracks.isEmpty {
                    PlayShuffleRow(tracks: shownTracks, queueTitle: album.name, queueOrigin: .album)
                }
            }
            .padding(.vertical, 8)
        }
        .task(id: album.id) {
            if let existing = album.tracks?.items, !existing.isEmpty {
                tracks = existing
                return
            }
            tracks = (try? await env.spotify.album(album.id))?.tracks.items ?? []
        }
    }
}
