import SwiftUI
import GRDB

/// Recognition screen powered by Shazam fingerprinting without ShazamKit.
struct RecognitionScreen: View {
    @EnvironmentObject private var env: AppEnvironment
    @EnvironmentObject private var player: PlayerController
    @ObservedObject private var service = MusicRecognitionService.shared
    @State private var showHistory = false
    @State private var pulseScale: CGFloat = 1.0

    var body: some View {
        ZStack {
            Color(UIColor.systemBackground).ignoresSafeArea()

            VStack(spacing: 24) {
                Spacer()

                switch service.status {
                case .ready:
                    readyView
                case .listening(let amp):
                    listeningView(amplitude: amp)
                case .processing:
                    processingView
                case .success(let result):
                    resultView(result)
                case .noMatch(let message):
                    noMatchView(message: message)
                case .error(let message):
                    errorView(message: message)
                }

                Spacer()
            }
            .padding(.horizontal, 24)
        }
        .navigationTitle(L("recognition_title"))
        .navigationBarTitleDisplayMode(.inline)
        .navigationBarItems(trailing: Button(action: { showHistory = true }) {
            Image(systemName: "clock.arrow.circlepath")
                .font(.system(size: 18, weight: .semibold))
        })
        .sheet(isPresented: $showHistory) {
            RecognitionHistorySheet()
                .environmentObject(env)
                .environmentObject(player)
        }
        .onAppear {
            if service.status == .ready {
                service.startRecognition(database: env.database)
            }
        }
        .onDisappear {
            service.reset()
        }
    }

    // MARK: - States

    private var readyView: some View {
        VStack(spacing: 20) {
            Button(action: { service.startRecognition(database: env.database) }) {
                ZStack {
                    Circle()
                        .fill(Color.accentColor.opacity(0.15))
                        .frame(width: 140, height: 140)
                    Circle()
                        .fill(Color.accentColor)
                        .frame(width: 100, height: 100)
                    Image(systemName: "waveform.circle.fill")
                        .font(.system(size: 54))
                        .foregroundColor(.white)
                }
            }
            .buttonStyle(PlainButtonStyle())

            Text(L("recognition_tap_to_listen"))
                .font(.headline)
                .foregroundColor(.secondary)
        }
    }

    private func listeningView(amplitude: Float) -> some View {
        VStack(spacing: 24) {
            Button(action: { service.reset() }) {
                ZStack {
                    Circle()
                        .fill(Color.accentColor.opacity(0.15))
                        .frame(width: 160 + CGFloat(amplitude) * 80, height: 160 + CGFloat(amplitude) * 80)
                        .animation(.easeInOut(duration: 0.15), value: amplitude)

                    Circle()
                        .fill(Color.accentColor.opacity(0.3))
                        .frame(width: 120 + CGFloat(amplitude) * 40, height: 120 + CGFloat(amplitude) * 40)
                        .animation(.easeInOut(duration: 0.15), value: amplitude)

                    Circle()
                        .fill(Color.accentColor)
                        .frame(width: 90, height: 90)

                    Image(systemName: "mic.fill")
                        .font(.system(size: 44))
                        .foregroundColor(.white)
                }
                .frame(height: 240)
            }
            .buttonStyle(PlainButtonStyle())

            Text(L("recognition_listening"))
                .font(.title3.weight(.semibold))

            Text(L("recognition_listening_hint"))
                .font(.subheadline)
                .foregroundColor(.secondary)
                .multilineTextAlignment(.center)

            Button(L("cancel"), role: .cancel) { service.reset() }
                .buttonStyle(.bordered)
        }
    }

    private var processingView: some View {
        VStack(spacing: 20) {
            ProgressView()
                .scaleEffect(1.6)
                .padding()

            Text(L("recognition_identifying"))
                .font(.title3.weight(.semibold))
        }
    }

    private func resultView(_ result: RecognitionResult) -> some View {
        ScrollView {
            VStack(spacing: 18) {
                ArtworkView(url: result.coverArtHqUrl ?? result.coverArtUrl, size: 200, cornerRadius: 16)
                    .shadow(color: Color.black.opacity(0.2), radius: 10, y: 5)

                VStack(spacing: 6) {
                    Text(result.title)
                        .font(.title2.weight(.bold))
                        .multilineTextAlignment(.center)
                    Text(result.artist)
                        .font(.headline)
                        .foregroundColor(.secondary)
                        .multilineTextAlignment(.center)
                    if let album = result.album, !album.isEmpty {
                        Text(album)
                            .font(.subheadline)
                            .foregroundColor(.secondary)
                    }
                    if let genre = result.genre, !genre.isEmpty {
                        Text(genre)
                            .font(.caption.weight(.medium))
                            .padding(.horizontal, 10).padding(.vertical, 4)
                            .background(Capsule().fill(Color.secondary.opacity(0.2)))
                    }
                }

                HStack(spacing: 16) {
                    Button(action: { playResult(result) }) {
                        Label(L("play"), systemImage: "play.fill")
                            .font(.headline)
                            .padding(.horizontal, 24)
                            .padding(.vertical, 12)
                            .background(Capsule().fill(Color.accentColor))
                            .foregroundColor(.white)
                    }

                    Button(action: { service.reset(); service.startRecognition(database: env.database) }) {
                        Label(L("re_listen"), systemImage: "mic.fill")
                            .font(.headline)
                            .padding(.horizontal, 16)
                            .padding(.vertical, 12)
                            .background(Capsule().fill(Color.secondary.opacity(0.2)))
                    }

                    Button(action: { service.reset() }) {
                        Image(systemName: "xmark")
                            .font(.headline)
                            .padding(12)
                            .background(Circle().fill(Color.secondary.opacity(0.2)))
                    }
                    .accessibility(label: Text(L("close")))
                }
                .padding(.top, 10)
            }
            .padding(.vertical, 20)
        }
    }

    private func noMatchView(message: String) -> some View {
        VStack(spacing: 16) {
            Image(systemName: "waveform.slash")
                .font(.system(size: 64))
                .foregroundColor(.secondary)

            Text(L("recognition_no_match"))
                .font(.title3.weight(.bold))

            Text(L("recognition_no_match_hint"))
                .font(.subheadline)
                .foregroundColor(.secondary)
                .multilineTextAlignment(.center)

            Button(action: { service.reset(); service.startRecognition(database: env.database) }) {
                Text(L("retry"))
                    .font(.headline)
                    .padding(.horizontal, 28)
                    .padding(.vertical, 12)
                    .background(Capsule().fill(Color.accentColor))
                    .foregroundColor(.white)
            }
            .padding(.top, 8)
        }
    }

    private func errorView(message: String) -> some View {
        VStack(spacing: 16) {
            Image(systemName: "exclamationmark.triangle")
                .font(.system(size: 54))
                .foregroundColor(.orange)

            Text(message)
                .font(.headline)
                .foregroundColor(.secondary)
                .multilineTextAlignment(.center)

            Button(action: { service.reset(); service.startRecognition(database: env.database) }) {
                Text(L("retry"))
                    .font(.headline)
                    .padding(.horizontal, 28)
                    .padding(.vertical, 12)
                    .background(Capsule().fill(Color.accentColor))
                    .foregroundColor(.white)
            }
        }
    }

    private func playResult(_ result: RecognitionResult) {
        let track = Track(
            id: result.trackId,
            catalogId: nil,
            title: result.title,
            artists: [Track.Artist(id: nil, name: result.artist)],
            albumId: nil,
            albumName: result.album,
            durationMs: 0,
            artworkUrl: result.coverArtHqUrl ?? result.coverArtUrl,
            isrc: result.isrc
        )
        player.play([track], startIndex: 0, title: "Recognition")
    }
}

// MARK: - Recognition History Sheet

struct RecognitionHistoryItem: Identifiable {
    let id: Int64
    let trackId: String
    let title: String
    let artist: String
    let album: String?
    let coverArtUrl: String?
    let recognizedAt: Date
}

struct RecognitionHistorySheet: View {
    private enum Confirmation {
        case clear
        case delete(RecognitionHistoryItem)
    }

    @EnvironmentObject private var env: AppEnvironment
    @EnvironmentObject private var player: PlayerController
    @Environment(\.presentationMode) private var presentation
    @State private var items: [RecognitionHistoryItem] = []
    @State private var confirmation: Confirmation?

    var body: some View {
        NavigationView {
            List {
                if items.isEmpty {
                    Text(L("recognition_history_empty"))
                        .foregroundColor(.secondary)
                        .frame(maxWidth: .infinity, alignment: .center)
                        .listRowBackground(Color.clear)
                } else {
                    ForEach(items) { item in
                        Button(action: { playItem(item) }) {
                            HStack(spacing: 12) {
                                ArtworkView(url: item.coverArtUrl, size: 48, cornerRadius: 6)
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(item.title)
                                        .font(.subheadline.weight(.semibold))
                                        .lineLimit(1)
                                    Text(item.artist)
                                        .font(.caption)
                                        .foregroundColor(.secondary)
                                        .lineLimit(1)
                                }
                                Spacer()
                                Text(item.recognizedAt, style: .date)
                                    .font(.caption2)
                                    .foregroundColor(.secondary)
                            }
                        }
                        .buttonStyle(PlainButtonStyle())
                    }
                    .onDelete(perform: requestDelete)
                }
            }
            .listStyle(PlainListStyle())
            .navigationTitle(L("recognition_history_title"))
            .navigationBarTitleDisplayMode(.inline)
            .navigationBarItems(
                leading: Button(L("close")) { presentation.wrappedValue.dismiss() },
                trailing: items.isEmpty ? nil : Button(L("clear_all")) { confirmation = .clear }
            )
            .onAppear { loadHistory() }
            .confirmationDialog(
                confirmationTitle,
                isPresented: Binding(get: { confirmation != nil }, set: { if !$0 { confirmation = nil } }),
                titleVisibility: .visible
            ) {
                if let confirmation = confirmation {
                    switch confirmation {
                    case .clear:
                        Button(L("clear"), role: .destructive) {
                            clearHistory()
                            self.confirmation = nil
                        }
                    case .delete(let item):
                        Button(L("ios_delete"), role: .destructive) {
                            delete(item)
                            self.confirmation = nil
                        }
                    }
                }
                Button(L("cancel"), role: .cancel) { confirmation = nil }
            }
        }
    }

    private func loadHistory() {
        Task {
            let fetched = (try? await env.database.pool.read { db -> [RecognitionHistoryItem] in
                guard try db.tableExists("recognition_history") else { return [] }
                let rows = try Row.fetchAll(db, sql: "SELECT id, trackId, title, artist, album, coverArtUrl, recognizedAt FROM recognition_history ORDER BY recognizedAt DESC LIMIT 100")
                return rows.map { r in
                    let ts = (r["recognizedAt"] as? Int64) ?? 0
                    return RecognitionHistoryItem(
                        id: r["id"],
                        trackId: r["trackId"],
                        title: r["title"],
                        artist: r["artist"],
                        album: r["album"],
                        coverArtUrl: r["coverArtUrl"],
                        recognizedAt: Date(timeIntervalSince1970: Double(ts) / 1000.0)
                    )
                }
            }) ?? []

            await MainActor.run {
                self.items = fetched
            }
        }
    }

    private var confirmationTitle: String {
        switch confirmation {
        case .clear:
            return L("clear_recognition_history")
        case .delete:
            return L("delete_from_history")
        case nil:
            return ""
        }
    }

    private func requestDelete(at offsets: IndexSet) {
        if let index = offsets.first { confirmation = .delete(items[index]) }
    }

    private func delete(_ item: RecognitionHistoryItem) {
        items.removeAll { $0.id == item.id }
        Task {
            try? await env.database.pool.write { db in
                try db.execute(sql: "DELETE FROM recognition_history WHERE id = ?", arguments: [item.id])
            }
        }
    }

    private func clearHistory() {
        items.removeAll()
        Task {
            try? await env.database.pool.write { db in
                try db.execute(sql: "DELETE FROM recognition_history")
            }
        }
    }

    private func playItem(_ item: RecognitionHistoryItem) {
        let track = Track(
            id: item.trackId,
            catalogId: nil,
            title: item.title,
            artists: [Track.Artist(id: nil, name: item.artist)],
            albumId: nil,
            albumName: item.album,
            durationMs: 0,
            artworkUrl: item.coverArtUrl
        )
        player.play([track], startIndex: 0, title: "Recognition")
        presentation.wrappedValue.dismiss()
    }
}
