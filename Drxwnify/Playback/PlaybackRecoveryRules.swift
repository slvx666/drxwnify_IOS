import Foundation

enum PlaybackRecoveryRules {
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
