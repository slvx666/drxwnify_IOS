import Foundation

enum LyricsMatch {
    static func squash(_ text: String) -> String {
        String(text.lowercased().filter { $0.isLetter || $0.isNumber })
    }

    static func similarity(_ lhs: String, _ rhs: String) -> Double {
        let a = Array(lhs), b = Array(rhs)
        if a.isEmpty || b.isEmpty { return 0 }
        if a == b { return 1 }
        var previous = Array(0...b.count)
        for (i, ca) in a.enumerated() {
            var current = [i + 1] + Array(repeating: 0, count: b.count)
            for (j, cb) in b.enumerated() {
                current[j + 1] = min(min(previous[j + 1] + 1, current[j] + 1), previous[j] + (ca == cb ? 0 : 1))
            }
            previous = current
        }
        return 1 - Double(previous[b.count]) / Double(max(a.count, b.count))
    }

    static func isSameSong(candidateTitle: String, candidateArtist: String, title: String, artists: [String]) -> Bool {
        let wantedTitle = squash(LyricsProviders.cleanTitle(title))
        let gotTitle = squash(LyricsProviders.cleanTitle(candidateTitle))
        guard !wantedTitle.isEmpty, !gotTitle.isEmpty else { return false }
        let titleOK = wantedTitle == gotTitle || (similarity(wantedTitle, gotTitle) >= 0.85 &&
            min(wantedTitle.count, gotTitle.count) * 10 >= max(wantedTitle.count, gotTitle.count) * 8)
        guard titleOK else { return false }
        let gotArtist = squash(candidateArtist)
        guard !gotArtist.isEmpty else { return false }
        return artists.map(squash).filter { !$0.isEmpty }.contains {
            $0 == gotArtist || gotArtist.contains($0) || $0.contains(gotArtist) || similarity($0, gotArtist) >= 0.8
        }
    }
}
