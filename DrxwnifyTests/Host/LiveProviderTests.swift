import Foundation

/// Живая проверка источников (сеть): запускается только с переменной LIVE=1.
/// Ищет известный трек и проверяет, что источник отдаёт поток, который отвечает на запрос.
func testProvidersLive() async {
    guard ProcessInfo.processInfo.environment["LIVE"] == "1" else { return }
    section("Источники вживую")
    let q = AudioQuery(catalogId: nil, title: "Get Lucky (feat. Pharrell Williams and Nile Rodgers)", artists: ["Daft Punk", "Pharrell Williams", "Nile Rodgers"],
                       album: "Random Access Memories", durationMs: 369_000, isrc: "USQX91300108")

    do {
        let catalog = YtmCatalog()
        let songs = try await catalog.search("Daft Punk", filter: .songs)
        expect(!songs.tracks.isEmpty, "YouTube Music: живой фильтр песен возвращает треки")
        let all = try await catalog.search("Daft Punk")
        expect(!all.tracks.isEmpty, "YouTube Music: живой общий поиск возвращает треки")
    } catch {
        expect(false, "YouTube Music: живой каталог: \(error.localizedDescription)")
    }

    func check(_ p: AudioProvider, _ label: String) async {
        do {
            guard let m = try await p.search(q) else {
                print("  ..   \(label): не нашёл или нет потока (не ошибка: зависит от сети и каталога)")
                return
            }
            print("  ..   \(label): \(m.artist) — \(m.title), conf \(String(format: "%.2f", m.confidence))")
            guard let s = try await p.stream(q, match: m) else {
                expect(false, "\(label): поток")
                return
            }
            var headers = s.headers
            headers["Range"] = "bytes=0-2047"
            let r = try await HTTP.get(s.url, headers: headers, timeout: 15)
            expect(r.status == 206 || r.status == 200, "\(label): поток отвечает (HTTP \(r.status), \(r.data.count) байт, \(s.mimeType), \(s.bitrate / 1000) kbps)")
        } catch {
            expect(false, "\(label): \(error.localizedDescription)")
        }
    }

    for p in [YouTubeProvider(), BandcampProvider(), AudiusProvider()] as [AudioProvider] {
        await check(p, p.id.rawValue)
    }
    for backend in QobuzProvider.Backend.allCases {
        let settings = TypedStore(suiteName: "drx.hosttests.live.qobuz." + backend.rawValue)
        settings.set(PK.enableQobuz, true)
        settings.set(PK.qobuzAudioQuality, "LOSSLESS")
        settings.set(PK.qobuzBackend, backend.rawValue)
        await check(QobuzProvider(settings: settings), "QOBUZ/" + backend.rawValue)
    }

    let sponsor = await SponsorBlockManager.shared.fetchSegments(videoId: "GhtgegX7xac", categories: Set(["intro"]))
    expect(sponsor.contains { $0.category == "intro" && $0.startSeconds == 0 && $0.endSeconds > 6 }, "SponsorBlock: реальный intro-сегмент получен")
    if let segment = sponsor.first {
        expect(SponsorBlockManager.shared.segmentToSkip(at: 1, in: [segment]) == segment, "SponsorBlock: реальный сегмент выбран для пропуска")
    }
}
