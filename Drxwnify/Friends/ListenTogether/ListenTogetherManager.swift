import Foundation
import Combine

/// Bridges ListenTogetherClient with PlayerController to synchronize audio playback across rooms.
final class ListenTogetherManager: ObservableObject {
    static let shared = ListenTogetherManager()

    let client = ListenTogetherClient.shared
    private weak var player: PlayerController?
    private var bag = Set<AnyCancellable>()
    private var isApplyingRemote = false
    private var lastEmittedTrackId: String? = nil

    init() {
        client.onPlaybackAction = { [weak self] action in
            self?.handleRemoteAction(action)
        }
        client.onSyncState = { [weak self] sync in
            self?.handleRemoteSyncState(sync)
        }
    }

    func attach(player: PlayerController) {
        self.player = player
        setupHostObservers()
    }

    private func setupHostObservers() {
        guard let p = player else { return }

        // Observe track changes for host
        Publishers.CombineLatest(p.$currentIndex, p.$queue)
            .map { idx, q -> Track? in
                guard let i = idx, q.indices.contains(i) else { return nil }
                return q[i]
            }
            .removeDuplicates()
            .sink { [weak self] track in
                guard let self = self, self.client.role == .host, !self.isApplyingRemote else { return }
                guard let t = track else { return }
                if self.lastEmittedTrackId != t.id {
                    self.lastEmittedTrackId = t.id
                    let ti = TrackInfo(
                        id: t.id,
                        title: t.title,
                        artist: t.artistNames,
                        album: t.albumName,
                        duration: Int64(t.durationMs),
                        thumbnail: t.artworkUrl
                    )
                    self.client.sendPlaybackAction(
                        action: PlaybackActions.CHANGE_TRACK,
                        trackId: t.id,
                        position: 0,
                        trackInfo: ti
                    )
                }
            }
            .store(in: &bag)

        // Observe playing state
        p.$isPlaying
            .removeDuplicates()
            .sink { [weak self] playing in
                guard let self = self, self.client.role == .host, !self.isApplyingRemote else { return }
                guard let p = self.player else { return }
                let action = playing ? PlaybackActions.PLAY : PlaybackActions.PAUSE
                self.client.sendPlaybackAction(
                    action: action,
                    trackId: p.current?.id,
                    position: Int64(p.position * 1000)
                )
            }
            .store(in: &bag)
    }

    private func handleRemoteAction(_ p: PlaybackActionPayload) {
        guard client.role == .guest, let player = player else { return }
        isApplyingRemote = true
        defer {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) {
                self.isApplyingRemote = false
            }
        }

        switch p.action {
        case PlaybackActions.PLAY:
            if let pos = p.position {
                player.seek(to: Double(pos) / 1000.0)
            }
            player.resume()

        case PlaybackActions.PAUSE:
            player.pause()
            if let pos = p.position {
                player.seek(to: Double(pos) / 1000.0)
            }

        case PlaybackActions.SEEK:
            if let pos = p.position {
                player.seek(to: Double(pos) / 1000.0)
            }

        case PlaybackActions.CHANGE_TRACK:
            if let ti = p.trackInfo {
                lastEmittedTrackId = ti.id
                let track = Track(
                    id: ti.id,
                    catalogId: ti.id.hasPrefix("mfb:") ? nil : ti.id,
                    title: ti.title,
                    artists: [Track.Artist(id: nil, name: ti.artist)],
                    albumId: nil,
                    albumName: ti.album,
                    durationMs: Int(ti.duration),
                    artworkUrl: ti.thumbnail
                )
                player.play([track], startIndex: 0, title: "Listen Together")
                if let pos = p.position, pos > 0 {
                    player.seek(to: Double(pos) / 1000.0)
                }
            }

        default:
            break
        }
    }

    private func handleRemoteSyncState(_ s: SyncStatePayload) {
        guard client.role == .guest, let player = player else { return }
        isApplyingRemote = true
        defer {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) {
                self.isApplyingRemote = false
            }
        }

        if let ct = s.currentTrack {
            if player.current?.id != ct.id {
                lastEmittedTrackId = ct.id
                let track = Track(
                    id: ct.id,
                    catalogId: ct.id.hasPrefix("mfb:") ? nil : ct.id,
                    title: ct.title,
                    artists: [Track.Artist(id: nil, name: ct.artist)],
                    albumId: nil,
                    albumName: ct.album,
                    durationMs: Int(ct.duration),
                    artworkUrl: ct.thumbnail
                )
                player.play([track], startIndex: 0, title: "Listen Together")
            }
        }
        player.seek(to: Double(s.position) / 1000.0)
        if s.isPlaying {
            player.resume()
        } else {
            player.pause()
        }
    }
}
