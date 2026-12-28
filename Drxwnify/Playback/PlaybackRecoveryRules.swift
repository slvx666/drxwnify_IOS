import Foundation

enum PlaybackRecoveryRules {
    /// Task groups wait for all children on exit, even when a provider ignores cancellation.
    /// Consume only the first result and cancel the outstanding work on every exit path.
    static func withDeadline<T>(seconds: TimeInterval, operation: @escaping () async throws -> T) async throws -> T {
        try Task.checkCancellation()
        let events = AsyncStream<Result<T, Error>>(bufferingPolicy: .bufferingOldest(1)) { output in
            let request = Task {
                do { output.yield(.success(try await operation())) }
                catch { output.yield(.failure(error)) }
                output.finish()
            }
            let timer = Task {
                do { try await Task.sleep(nanoseconds: UInt64(seconds * 1_000_000_000)) }
                catch { return }
                output.yield(.failure(URLError(.timedOut)))
                output.finish()
            }
            output.onTermination = { _ in
                request.cancel()
                timer.cancel()
            }
        }
        for await event in events {
            try Task.checkCancellation()
            return try event.get()
        }
        throw CancellationError()
    }

    enum Action: Equatable { case waitForNetwork, retry, finish }

    static func action(offline: Bool, retried: Bool, elapsed: TimeInterval) -> Action {
        if offline { return .waitForNetwork }
        return !retried && elapsed < 30 ? .retry : .finish
    }

    static func shouldAdvance(requested: Bool, enabled: Bool, failures: Int, count: Int) -> Bool {
        requested && enabled && failures < count
    }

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
