import Foundation

enum SpotifyTrackSort: String, CaseIterable {
    case original = "ORIGINAL"
    case name = "NAME"
    case artist = "ARTIST"
    case duration = "DURATION"

    var title: String {
        switch self {
        case .original: return L("sort_by_original")
        case .name: return L("sort_by_name")
        case .artist: return L("sort_by_artist")
        case .duration: return L("sort_by_duration")
        }
    }

    static func sorted<T>(_ items: [T], by sort: SpotifyTrackSort, descending: Bool, track: (T) -> SpotifyTrack) -> [T] {
        let ordered = items.enumerated().sorted { a, b in
            let left = track(a.element)
            let right = track(b.element)
            switch sort {
            case .original:
                break
            case .name:
                let l = left.name.lowercased()
                let r = right.name.lowercased()
                if l != r { return l < r }
            case .artist:
                let l = left.artists.first?.name.lowercased() ?? ""
                let r = right.artists.first?.name.lowercased() ?? ""
                if l != r { return l < r }
            case .duration:
                if left.durationMs != right.durationMs { return left.durationMs < right.durationMs }
            }
            return a.offset < b.offset
        }.map { $0.element }
        return descending ? Array(ordered.reversed()) : ordered
    }
}
