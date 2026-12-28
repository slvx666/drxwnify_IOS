import SwiftUI
import PhotosUI
import UIKit

/// Список треков своей библиотеки: «Понравившиеся», «Топ», все треки (LIB-003, LIB-019).
struct LocalTrackListScreen: View {
    enum Kind {
        case liked, top, songs, downloaded
    }

    let kind: Kind
    @EnvironmentObject private var env: AppEnvironment

    var body: some View {
        LocalTrackListContent(kind: kind, library: env.library)
    }
}

private struct LocalTrackListContent: View {
    let kind: LocalTrackListScreen.Kind
    @ObservedObject var library: LibraryStore
    @EnvironmentObject private var env: AppEnvironment
    @EnvironmentObject private var downloads: DownloadManager
    @State private var tracks: [Track] = []
    @State private var query = ""
    @State private var sort = SongSort.createDate
    @State private var descending = true

    private var title: String {
        switch kind {
        case .liked: return L("liked")
        case .top: return L("my_top")
        case .songs: return L("songs")
        case .downloaded: return L("downloaded_songs")
        }
    }

    private var shown: [Track] {
        let q = query.trimmingCharacters(in: .whitespaces).lowercased()
        if q.isEmpty { return tracks }
        return tracks.filter { $0.title.lowercased().contains(q) || $0.artistNames.lowercased().contains(q) }
    }

    var body: some View {
        SelectableTrackList {
            if kind == .songs { sortRow }
            if kind == .downloaded && !downloads.failures.isEmpty { FailedDownloadsSection() }
            Text(LPlural("n_song", shown.count)).font(.caption).foregroundColor(.secondary).listRowBackground(Color.clear)
            TrackPlayShuffleRow(tracks: shown, queueTitle: title)
            ForEach(Array(shown.enumerated()), id: \.offset) { i, t in
                TrackRow(track: t, context: shown, index: i, queueTitle: title)
            }
            Color.clear.frame(height: 1).listRowBackground(Color.clear).miniPlayerInset()
        }
        .listStyle(PlainListStyle())
        .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .automatic), prompt: L("search"))
        .autocapitalization(.none)
        .disableAutocorrection(true)
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.inline)
        .onAppear(perform: reload)
        .onChange(of: library.revision) { _ in reload() }
        .onChange(of: downloads.revision) { _ in if kind == .downloaded { reload() } }
        .onChange(of: sort) { _ in reload() }
        .onChange(of: descending) { _ in reload() }
    }

    private var sortRow: some View {
        HStack {
            Menu {
                ForEach(SongSort.allCases, id: \.self) { s in
                    Button(action: { sort = s }) { Text(sortTitle(s)) }
                }
            } label: {
                Label(sortTitle(sort), systemImage: "arrow.up.arrow.down").font(.subheadline)
            }
            Spacer()
            Button(action: { descending.toggle() }) {
                Image(systemName: descending ? "arrow.down" : "arrow.up")
            }
            .buttonStyle(BorderlessButtonStyle())
        }
        .listRowBackground(Color.clear)
    }

    private func sortTitle(_ s: SongSort) -> String {
        switch s {
        case .createDate: return L("sort_by_create_date")
        case .name: return L("sort_by_name")
        case .artist: return L("sort_by_artist")
        case .playTime: return L("sort_by_play_time")
        }
    }

    private func reload() {
        if kind == .downloaded {
            tracks = downloads.downloadedTracks()
            return
        }
        let lib = library, k = kind, s = sort, d = descending
        DispatchQueue.global(qos: .userInitiated).async {
            let list: [Track]
            switch k {
            case .liked: list = lib.likedSongs()
            case .top: list = lib.topSongs(limit: Int(UserDefaults(suiteName: "ds.settings")?.string(forKey: "topSize") ?? "50") ?? 50)
            case .songs: list = lib.songs(sort: s, descending: d)
            case .downloaded: list = []
            }
            DispatchQueue.main.async { tracks = list }
        }
    }
}

/// Свой плейлист (LIB-016): переименование, удаление, ручной порядок, удаление треков свайпом.
struct LocalPlaylistScreen: View {
    let playlist: LocalPlaylist
    @EnvironmentObject private var env: AppEnvironment

    var body: some View {
        LocalPlaylistContent(playlist: playlist, library: env.library)
    }
}

private struct LocalPlaylistContent: View {
    let playlist: LocalPlaylist
    @ObservedObject var library: LibraryStore
    @Environment(\.presentationMode) private var presentation
    @State private var entries: [PlaylistEntry] = []
    @State private var name = ""
    @State private var editing = false
    @State private var renaming = false
    @State private var confirmDelete = false
    @State private var query = ""
    @State private var pickingCover = false
    @State private var thumbnailUrl: String?

    private var shown: [PlaylistEntry] {
        let q = query.trimmingCharacters(in: .whitespaces).lowercased()
        if q.isEmpty { return entries }
        return entries.filter { $0.track.title.lowercased().contains(q) || $0.track.artistNames.lowercased().contains(q) }
    }

    var body: some View {
        SelectableTrackList(editing: $editing) {
            VStack(spacing: 10) {
                PlaylistCover(playlist: LocalPlaylist(id: playlist.id, name: name, songCount: entries.count,
                                                      thumbnails: Array(entries.compactMap { $0.track.artworkUrl }.prefix(4)),
                                                      thumbnailUrl: thumbnailUrl, isEditable: playlist.isEditable), size: UIMetrics.scaled(170))
                if renaming {
                    TextField(L("playlist_name"), text: $name, onCommit: commitRename)
                        .multilineTextAlignment(.center)
                        .font(.title3.weight(.bold))
                } else {
                    Text(name).font(.title3.weight(.bold)).multilineTextAlignment(.center)
                }
                Text(LPlural("n_song", entries.count)).font(.caption).foregroundColor(.secondary)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 10)
            .listRowBackground(Color.clear)

            TrackPlayShuffleRow(tracks: shown.map { $0.track }, queueTitle: name)
            ForEach(shown) { entry in
                TrackRow(track: entry.track, context: shown.map { $0.track },
                         index: shown.firstIndex(of: entry) ?? 0, queueTitle: name,
                         removeTitle: playlist.isEditable ? L("remove_from_playlist") : nil,
                         onRemove: { library.remove(entry: entry.id, from: playlist.id) })
            }
            .onDelete { offsets in
                for i in offsets where shown.indices.contains(i) { library.remove(entry: shown[i].id, from: playlist.id) }
            }
            .onMove { source, destination in
                var list = entries
                list.move(fromOffsets: source, toOffset: destination)
                entries = list
                library.reorder(playlist.id, order: list.map { $0.id })
            }
            .deleteDisabled(!playlist.isEditable)
            .moveDisabled(!editing || !query.isEmpty)
            Color.clear.frame(height: 1).listRowBackground(Color.clear).miniPlayerInset()
        }
        .listStyle(PlainListStyle())
        .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .automatic), prompt: L("search"))
        .autocapitalization(.none)
        .disableAutocorrection(true)
        .navigationTitle(name)
        .navigationBarTitleDisplayMode(.inline)
        .navigationBarItems(trailing: Menu {
            if playlist.isEditable {
                Button(action: { editing.toggle() }) {
                    Label(L(editing ? "ios_done" : "sort_by_custom"), systemImage: editing ? "checkmark" : "arrow.up.arrow.down")
                }
                Button(action: { renaming = true }) { Label(L("edit_playlist"), systemImage: "pencil") }
                Button(action: { pickingCover = true }) { Label(L("edit_playlist_cover"), systemImage: "photo") }
                if thumbnailUrl != nil {
                    Button(role: .destructive, action: removeCover) { Label(L("delete"), systemImage: "photo") }
                }
            }
            Button(action: { confirmDelete = true }) { Label(L("delete"), systemImage: "trash") }
        } label: {
            Image(systemName: "ellipsis.circle").frame(width: 36, height: 36)
        })
        .confirmationDialog(L("delete_playlist_confirm", name), isPresented: $confirmDelete, titleVisibility: .visible) {
            Button(L("delete"), role: .destructive) {
                library.deletePlaylist(playlist.id)
                presentation.wrappedValue.dismiss()
            }
            Button(L("cancel"), role: .cancel) {}
        }
        .sheet(isPresented: $pickingCover) {
            PlaylistCoverPicker { image in
                guard let data = image.jpegData(compressionQuality: 0.9) else { return }
                let directory = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
                    .appendingPathComponent("playlist_covers", isDirectory: true)
                try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
                let url = directory.appendingPathComponent(playlist.id + ".jpg")
                guard (try? data.write(to: url, options: .atomic)) != nil else { return }
                thumbnailUrl = url.absoluteString + "?v=\(Int(Date().timeIntervalSince1970))"
                library.setPlaylistThumbnail(playlist.id, url: thumbnailUrl)
            }
        }
        .onAppear {
            if name.isEmpty { name = playlist.name }
            thumbnailUrl = playlist.thumbnailUrl
            reload()
        }
        .onChange(of: library.revision) { _ in reload() }
    }

    private func removeCover() {
        thumbnailUrl = nil
        library.setPlaylistThumbnail(playlist.id, url: nil)
    }

    private func commitRename() {
        renaming = false
        let n = name.trimmingCharacters(in: .whitespaces)
        if n.isEmpty { name = playlist.name } else { library.renamePlaylist(playlist.id, name: n) }
    }

    private func reload() {
        let lib = library, id = playlist.id
        DispatchQueue.global(qos: .userInitiated).async {
            let list = lib.playlistEntries(id)
            DispatchQueue.main.async { entries = list }
        }
    }
}

private struct PlaylistCoverPicker: UIViewControllerRepresentable {
    let onPick: (UIImage) -> Void
    @Environment(\.presentationMode) private var presentation

    func makeUIViewController(context: Context) -> PHPickerViewController {
        var configuration = PHPickerConfiguration()
        configuration.filter = .images
        configuration.selectionLimit = 1
        let picker = PHPickerViewController(configuration: configuration)
        picker.delegate = context.coordinator
        return picker
    }

    func updateUIViewController(_ uiViewController: PHPickerViewController, context: Context) {}
    func makeCoordinator() -> Coordinator { Coordinator(self) }

    final class Coordinator: NSObject, PHPickerViewControllerDelegate {
        let parent: PlaylistCoverPicker
        init(_ parent: PlaylistCoverPicker) { self.parent = parent }

        func picker(_ picker: PHPickerViewController, didFinishPicking results: [PHPickerResult]) {
            parent.presentation.wrappedValue.dismiss()
            guard let provider = results.first?.itemProvider, provider.canLoadObject(ofClass: UIImage.self) else { return }
            provider.loadObject(ofClass: UIImage.self) { object, _ in
                guard let image = object as? UIImage else { return }
                DispatchQueue.main.async { self.parent.onPick(image) }
            }
        }
    }
}

/// История прослушиваний по дням (сегодня, вчера, на этой неделе…).
struct HistoryScreen: View {
    @EnvironmentObject private var env: AppEnvironment

    var body: some View {
        HistoryContent(library: env.library)
    }
}

private struct HistoryContent: View {
    @ObservedObject var library: LibraryStore
    @State private var entries: [HistoryEntry] = []
    @State private var query = ""

    /// Поиск по названию и исполнителям, как в Android.
    private var shown: [HistoryEntry] {
        let q = query.trimmingCharacters(in: .whitespaces).lowercased()
        if q.isEmpty { return entries }
        return entries.filter { $0.track.title.lowercased().contains(q) || $0.track.artistNames.lowercased().contains(q) }
    }

    private var groups: [(String, [HistoryEntry])] {
        let cal = Calendar.current
        let today = cal.startOfDay(for: Date())
        var order: [String] = []
        var map: [String: [HistoryEntry]] = [:]
        let formatter = DateFormatter()
        formatter.dateStyle = .medium
        for e in shown {
            let day = cal.startOfDay(for: e.date)
            let diff = cal.dateComponents([.day], from: day, to: today).day ?? 0
            let key: String
            if diff <= 0 { key = L("today") }
            else if diff == 1 { key = L("yesterday") }
            else if diff < 7 { key = L("this_week") }
            else if diff < 14 { key = L("last_week") }
            else { key = formatter.string(from: day) }
            if map[key] == nil { order.append(key) }
            map[key, default: []].append(e)
        }
        return order.map { ($0, map[$0] ?? []) }
    }

    @State private var searching = false
    @EnvironmentObject private var player: PlayerController

    var body: some View {
        List {
            // Android: фишка источника истории; на iOS есть только локальная.
            Text(L("ios_history_local"))
                .font(.subheadline.weight(.medium))
                .padding(.horizontal, 14).frame(height: 32)
                .background(Capsule().fill(Color.secondary.opacity(0.22)))
                .listRowBackground(Color.clear)
                .listRowSeparatorHiddenCompat()
            ForEach(groups, id: \.0) { title, items in
                // Заголовок дня крупно цветом акцента, как на Android, — строкой списка, а не серой плашкой раздела.
                Text(title).font(.title2.weight(.bold)).foregroundColor(.accentColor)
                    .padding(.top, 6)
                    .listRowBackground(Color.clear)
                    .listRowSeparatorHiddenCompat()
                ForEach(items) { e in
                    TrackRow(track: e.track, context: items.map { $0.track }, index: items.firstIndex(of: e) ?? 0, queueTitle: L("history"),
                             removeTitle: L("remove_from_history"), onRemove: { library.removeHistory(e.id) })
                        .listRowSeparatorHiddenCompat()
                }
                .onDelete { offsets in
                    for i in offsets where items.indices.contains(i) { library.removeHistory(items[i].id) }
                }
            }
            if entries.isEmpty {
                Text(L("ios_history_empty")).foregroundColor(.secondary).listRowBackground(Color.clear)
            } else if shown.isEmpty {
                Text(L("no_results_found")).foregroundColor(.secondary).listRowBackground(Color.clear)
            }
            Color.clear.frame(height: 60).listRowBackground(Color.clear).listRowSeparatorHiddenCompat().miniPlayerInset()
        }
        .listStyle(PlainListStyle())
        .adaptiveSearchable(text: $query, isPresented: $searching, prompt: L("search"))
        .autocapitalization(.none)
        .disableAutocorrection(true)
        .navigationTitle(L("history"))
        .navigationBarTitleDisplayMode(.inline)
        .navigationBarItems(trailing: HStack(spacing: 10) {
            if !shown.isEmpty {
                Button(action: { player.play(shown.map { $0.track }, title: L("history"), shuffled: true) }) {
                    Image(systemName: "shuffle").barHit()
                }
            }
            Button(action: {
                withAnimation(.easeOut(duration: 0.2)) { searching.toggle() }
                if !searching { query = "" }
            }) {
                Image(systemName: searching ? "xmark" : "magnifyingglass").barHit()
            }
            .accessibilityLabel(L("search"))
        })
        .onAppear(perform: reload)
        .onChange(of: library.revision) { _ in reload() }
    }

    /// «Перемешать» плавающей кнопкой справа внизу (Android FAB).
    @ViewBuilder private var shuffleButton: some View {
        if !shown.isEmpty {
            Button(action: { player.play(shown.map { $0.track }, title: L("history"), shuffled: true) }) {
                Image(systemName: "shuffle").font(.system(size: 20, weight: .semibold))
                    .foregroundColor(Color(.systemBackground))
                    .frame(width: 56, height: 56)
                    .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(Color.accentColor))
                    .shadow(color: .black.opacity(0.3), radius: 6, y: 3)
            }
            .accessibilityLabel(L("shuffle"))
            .padding(.trailing, 16)
            // Над мини-плеером (панель вкладок здесь спрятана).
            .padding(.bottom, MiniPlayerView.classicHeight + 20)
        }
    }

    private func reload() {
        let lib = library
        DispatchQueue.global(qos: .userInitiated).async {
            let list = lib.history()
            DispatchQueue.main.async { entries = list }
        }
    }
}

struct LocalAlbumScreen: View {
    let album: LocalAlbum
    @EnvironmentObject private var env: AppEnvironment
    @State private var tracks: [Track] = []

    private var detail: String {
        let count = tracks.isEmpty ? album.songCount : tracks.count
        return [album.year.map(String.init), count > 0 ? LPlural("n_song", count) : nil]
            .compactMap { $0 }.joined(separator: " · ")
    }

    var body: some View {
        SelectableTrackList {
            SpotifyHeader(imageUrl: album.thumbnailUrl, title: album.title,
                          subtitle: album.artistNames.isEmpty ? nil : album.artistNames, detail: detail)
            TrackPlayShuffleRow(tracks: tracks, queueTitle: album.title)
            ForEach(Array(tracks.enumerated()), id: \.offset) { i, track in
                TrackRow(track: track, context: tracks, index: i, queueTitle: album.title)
            }
            Color.clear.frame(height: 1).listRowBackground(Color.clear).miniPlayerInset()
        }
        .listStyle(PlainListStyle())
        .navigationTitle("")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear(perform: reload)
        .onChange(of: env.library.revision) { _ in reload() }
    }

    private func reload() {
        let library = env.library, id = album.id
        DispatchQueue.global(qos: .userInitiated).async {
            let list = library.albumSongs(id)
            DispatchQueue.main.async { tracks = list }
        }
    }
}

/// Локальный артист: его треки из своей библиотеки и переход на страницу каталога, если она известна.
struct LocalArtistScreen: View {
    let artist: LocalArtist
    @EnvironmentObject private var env: AppEnvironment
    @State private var tracks: [Track] = []

    var body: some View {
        SelectableTrackList {
            SpotifyHeader(imageUrl: artist.thumbnailUrl, title: artist.name, detail: LPlural("n_song", tracks.count), circle: true)
            if let id = artist.spotifyId ?? (artist.id.hasPrefix("LA") || artist.id.hasPrefix("UC") ? nil : artist.id) {
                NavigationLink(destination: SpotifyArtistScreen(artistId: id, name: artist.name)) {
                    Label(L("view_artist"), systemImage: "person")
                }
            }
            TrackPlayShuffleRow(tracks: tracks, queueTitle: artist.name)
            ForEach(Array(tracks.enumerated()), id: \.offset) { i, t in
                TrackRow(track: t, context: tracks, index: i, queueTitle: artist.name)
            }
            Color.clear.frame(height: 1).listRowBackground(Color.clear).miniPlayerInset()
        }
        .listStyle(PlainListStyle())
        .navigationTitle(artist.name)
        .navigationBarTitleDisplayMode(.inline)
        .onAppear { tracks = env.library.artistSongs(artist.id) }
    }
}

/// «Почему не скачались» (DL-008): треки и причина у каждой, «Повторить все» и «Очистить».
struct FailedDownloadsSection: View {
    @EnvironmentObject private var downloads: DownloadManager
    @State private var expanded = true

    var body: some View {
        DisclosureGroup(isExpanded: $expanded) {
            ForEach(downloads.failures) { f in
                HStack(alignment: .top, spacing: 10) {
                    ArtworkView(url: f.track.artworkUrl, size: 40)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(f.track.title).lineLimit(1)
                        Text(f.track.artistNames).font(.caption).foregroundColor(.secondary).lineLimit(1)
                        Text(f.reason).font(.caption).foregroundColor(.orange)
                    }
                }
            }
            HStack {
                Button(L("ios_retry_all")) { downloads.retryFailed() }.buttonStyle(BorderlessButtonStyle())
                Spacer()
                Button(L("ios_clear")) { downloads.clearFailures() }.buttonStyle(BorderlessButtonStyle()).foregroundColor(.secondary)
            }
        } label: {
            Label(L("download_issues_why", downloads.failures.count), systemImage: "exclamationmark.triangle")
                .foregroundColor(.orange)
        }
    }
}

/// Экран «Файлы на телефоне» (Android LocalFilesScreen): аудиофайлы устройства, поиск, сортировка, импорт через DocumentPicker.
struct LocalFilesScreen: View {
    @EnvironmentObject private var env: AppEnvironment
    @State private var tracks: [Track] = []
    @State private var query = ""
    @State private var sort = SongSort.createDate
    @State private var descending = true
    @State private var showingPicker = false
    @State private var importing = false

    private var shown: [Track] {
        let q = query.trimmingCharacters(in: .whitespaces).lowercased()
        if q.isEmpty { return tracks }
        return tracks.filter { $0.title.lowercased().contains(q) || $0.artistNames.lowercased().contains(q) }
    }

    var body: some View {
        SelectableTrackList {
            sortRow
            HStack {
                Text(LPlural("n_song", shown.count)).font(.caption).foregroundColor(.secondary)
                Spacer()
                Button(action: { showingPicker = true }) {
                    Label(L("scan_local_files"), systemImage: "plus.circle.fill")
                        .font(.subheadline.weight(.semibold))
                }
                .buttonStyle(BorderlessButtonStyle())
            }
            .listRowBackground(Color.clear)

            if importing {
                HStack(spacing: 8) {
                    ProgressView()
                    Text(L("scanning_local_files")).font(.subheadline).foregroundColor(.secondary)
                }
                .listRowBackground(Color.clear)
            }

            if shown.isEmpty && !importing {
                VStack(spacing: 14) {
                    Image(systemName: "music.note")
                        .font(.system(size: 42))
                        .foregroundColor(.secondary)
                    Text(L("local_files_empty"))
                        .font(.body)
                        .foregroundColor(.secondary)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 20)
                    Button(action: { showingPicker = true }) {
                        Text(L("scan_local_files"))
                            .font(.body.weight(.semibold))
                            .padding(.horizontal, 24)
                            .padding(.vertical, 12)
                            .adaptiveGlassCapsule(tint: Color.accentColor)
                            .foregroundColor(Color(.systemBackground))
                    }
                    .buttonStyle(PlainButtonStyle())
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 36)
                .listRowBackground(Color.clear)
            } else {
                TrackPlayShuffleRow(tracks: shown, queueTitle: L("local_files"))
                ForEach(Array(shown.enumerated()), id: \.offset) { i, t in
                    TrackRow(track: t, context: shown, index: i, queueTitle: L("local_files"))
                }
            }
            Color.clear.frame(height: 1).listRowBackground(Color.clear).miniPlayerInset()
        }
        .listStyle(PlainListStyle())
        .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .automatic), prompt: L("search"))
        .autocapitalization(.none)
        .disableAutocorrection(true)
        .navigationTitle(L("local_files"))
        .navigationBarTitleDisplayMode(.inline)
        .sheet(isPresented: $showingPicker) {
            AudioDocumentPicker { urls in
                importing = true
                Task {
                    _ = await LocalAudioImporter.importFiles(urls, database: env.database, library: env.library)
                    await MainActor.run {
                        importing = false
                        reload()
                    }
                }
            }
        }
        .onAppear(perform: reload)
        .onChange(of: env.library.revision) { _ in reload() }
        .onChange(of: sort) { _ in reload() }
        .onChange(of: descending) { _ in reload() }
    }

    private var sortRow: some View {
        HStack {
            Menu {
                ForEach(SongSort.allCases, id: \.self) { s in
                    Button(action: { sort = s }) { Text(sortTitle(s)) }
                }
            } label: {
                Label(sortTitle(sort), systemImage: "arrow.up.arrow.down").font(.subheadline)
            }
            Spacer()
            Button(action: { descending.toggle() }) {
                Image(systemName: descending ? "arrow.down" : "arrow.up")
            }
            .buttonStyle(BorderlessButtonStyle())
        }
        .listRowBackground(Color.clear)
    }

    private func sortTitle(_ s: SongSort) -> String {
        switch s {
        case .createDate: return L("sort_by_create_date")
        case .name: return L("sort_by_name")
        case .artist: return L("sort_by_artist")
        case .playTime: return L("sort_by_play_time")
        }
    }

    private func reload() {
        let lib = env.library, s = sort, d = descending
        DispatchQueue.global(qos: .userInitiated).async {
            let list = lib.localSongs(sort: s, descending: d)
            DispatchQueue.main.async { tracks = list }
        }
    }
}

/// Экран «Кэшированные» (Android CachePlaylistScreen): треки из кэша, поиск, сортировка, очистка кэша аудио.
struct CachePlaylistScreen: View {
    @EnvironmentObject private var env: AppEnvironment
    @EnvironmentObject private var downloads: DownloadManager
    @State private var tracks: [Track] = []
    @State private var query = ""
    @State private var sort = SongSort.createDate
    @State private var descending = true

    private var shown: [Track] {
        let q = query.trimmingCharacters(in: .whitespaces).lowercased()
        if q.isEmpty { return tracks }
        return tracks.filter { $0.title.lowercased().contains(q) || $0.artistNames.lowercased().contains(q) }
    }

    var body: some View {
        SelectableTrackList {
            sortRow
            HStack {
                Text(LPlural("n_song", shown.count)).font(.caption).foregroundColor(.secondary)
                Spacer()
                Button(action: clearCache) {
                    Text(L("clear_song_cache"))
                        .font(.caption.weight(.semibold))
                        .foregroundColor(.red)
                }
                .buttonStyle(BorderlessButtonStyle())
            }
            .listRowBackground(Color.clear)

            if !shown.isEmpty {
                TrackPlayShuffleRow(tracks: shown, queueTitle: L("cached_playlist"))
                ForEach(Array(shown.enumerated()), id: \.offset) { i, t in
                    TrackRow(track: t, context: shown, index: i, queueTitle: L("cached_playlist"))
                }
            } else {
                Text(L("ios_history_empty"))
                    .foregroundColor(.secondary)
                    .frame(maxWidth: .infinity, alignment: .center)
                    .padding(.vertical, 32)
                    .listRowBackground(Color.clear)
            }
            Color.clear.frame(height: 1).listRowBackground(Color.clear).miniPlayerInset()
        }
        .listStyle(PlainListStyle())
        .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .automatic), prompt: L("search"))
        .autocapitalization(.none)
        .disableAutocorrection(true)
        .navigationTitle(L("cached_playlist"))
        .navigationBarTitleDisplayMode(.inline)
        .onAppear(perform: reload)
        .onChange(of: env.library.revision) { _ in reload() }
        .onChange(of: downloads.revision) { _ in reload() }
        .onChange(of: sort) { _ in reload() }
        .onChange(of: descending) { _ in reload() }
    }

    private var sortRow: some View {
        HStack {
            Menu {
                ForEach(SongSort.allCases, id: \.self) { s in
                    Button(action: { sort = s }) { Text(sortTitle(s)) }
                }
            } label: {
                Label(sortTitle(sort), systemImage: "arrow.up.arrow.down").font(.subheadline)
            }
            Spacer()
            Button(action: { descending.toggle() }) {
                Image(systemName: descending ? "arrow.down" : "arrow.up")
            }
            .buttonStyle(BorderlessButtonStyle())
        }
        .listRowBackground(Color.clear)
    }

    private func sortTitle(_ s: SongSort) -> String {
        switch s {
        case .createDate: return L("sort_by_create_date")
        case .name: return L("sort_by_name")
        case .artist: return L("sort_by_artist")
        case .playTime: return L("sort_by_play_time")
        }
    }

    private func clearCache() {
        let fm = FileManager.default
        let caches = fm.urls(for: .cachesDirectory, in: .userDomainMask)[0]
        try? fm.removeItem(at: caches.appendingPathComponent("hls_stream"))
        try? fm.removeItem(at: caches.appendingPathComponent("soulseek"))
        try? fm.removeItem(at: caches.appendingPathComponent("qobuz"))
        reload()
    }

    private func reload() {
        let lib = env.library, s = sort, d = descending
        DispatchQueue.global(qos: .userInitiated).async {
            let list = lib.cachedSongs(sort: s, descending: d)
            DispatchQueue.main.async { tracks = list }
        }
    }
}
