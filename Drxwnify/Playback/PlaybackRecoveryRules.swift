import Foundation

enum PlaybackRecoveryRules {
    static func isAudioPlaylist(_ data: Data) -> Bool {
        guard let text = String(data: data, encoding: .utf8) else { return false }
        let lines = text.split(whereSeparator: { $0.isNewline })
        guard lines.first == "#EXTM3U" else { return false }
        return lines.contains { $0.hasPrefix("#EXTINF:") || $0.hasPrefix("#EXT-X-STREAM-INF:") }
            && lines.contains { !$0.hasPrefix("#") && !$0.trimmingCharacters(in: .whitespaces).isEmpty }
    }

    static func isNetworkError(_ error: Error) -> Bool {
        guard let error = error as? URLError else { return false }
        switch error.code {
        case .notConnectedToInternet, .networkConnectionLost, .timedOut, .cannotFindHost,
             .cannotConnectToHost, .dnsLookupFailed, .internationalRoamingOff, .callIsActive,
             .dataNotAllowed, .resourceUnavailable:
            return true
        default:
            return false
        }
    }

    static func shouldResumeAfterNetworkRestore(wantsPlay: Bool) -> Bool { wantsPlay }
}
