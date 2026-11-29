import Foundation

enum SourceSearch {
    static let catalogPrefix = "src:"
    static let providers: [AudioProviderId] = [.VK, .SOUNDCLOUD, .BANDCAMP, .AUDIUS, .SOULSEEK]

    enum Status {
        case ready, disabled, needsAccount, needsSetup
    }

    static func catalogId(of match: ProviderMatch) -> String {
        "\(catalogPrefix)\(match.provider.rawValue):\(match.trackId)"
    }

    static func track(of match: ProviderMatch) -> Track {
        let catalogId = catalogId(of: match)
        return Track(id: FallbackIds.of(catalogId), catalogId: catalogId,
                     title: match.title.isEmpty ? "—" : match.title,
                     artists: [Track.Artist(id: nil, name: match.artist)],
                     albumId: nil, albumName: nil, durationMs: match.durationMs ?? 0,
                     artworkUrl: match.thumbnailUrl)
    }

    static func isSourceTrack(_ mediaId: String?) -> Bool {
        guard let mediaId, let catalogId = FallbackIds.catalogId(of: mediaId) else { return false }
        return catalogId.hasPrefix(catalogPrefix)
    }

    static func provider(of mediaId: String?) -> AudioProviderId? {
        guard let mediaId, let catalogId = FallbackIds.catalogId(of: mediaId), catalogId.hasPrefix(catalogPrefix) else { return nil }
        let name = String(catalogId.dropFirst(catalogPrefix.count).prefix { $0 != ":" })
        return AudioProviderId(rawValue: name)
    }

    static func directMatch(_ query: AudioQuery) -> ProviderMatch? {
        guard let id = query.catalogId, id.hasPrefix(catalogPrefix) else { return nil }
        let rest = id.dropFirst(catalogPrefix.count)
        let parts = rest.split(separator: ":", maxSplits: 1).map(String.init)
        guard parts.count == 2, let provider = AudioProviderId(rawValue: parts[0]), !parts[1].isEmpty else { return nil }
        return ProviderMatch(provider: provider, trackId: parts[1], title: query.title,
                             artist: query.primaryArtist, durationMs: query.durationMs > 0 ? query.durationMs : nil,
                             confidence: AudioFallbackEngine.manualConfidence, thumbnailUrl: nil, qualityKbps: nil)
    }

    static func status(of id: AudioProviderId, engine: AudioFallbackEngine) -> Status {
        if !engine.isEnabled(id) { return .disabled }
        guard let provider = engine.provider(id), provider.isReady() else { return .needsAccount }
        return provider.isFreeSearchReady() ? .ready : .needsSetup
    }

    static func search(_ text: String, only: AudioProviderId?, engine: AudioFallbackEngine) async -> [ProviderMatch] {
        let query = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return [] }
        let providers = engine.active().filter { provider in
            Self.providers.contains(provider.id) && provider.isFreeSearchReady() && (only == nil ? provider.id != .SOULSEEK : provider.id == only)
        }
        guard !providers.isEmpty else {
            AudioDiagnostics.shared.log("SOURCE_SEARCH", "'\(query)': no usable source")
            return []
        }
        let limit = only == nil ? 25 : 300
        var found: [ProviderMatch] = []
        await withTaskGroup(of: (AudioProviderId, [ProviderMatch]).self) { group in
            for provider in providers {
                group.addTask {
                    let result = await withTaskGroup(of: [ProviderMatch]?.self) { inner in
                        inner.addTask {
                            do {
                                return try await provider.searchFree(query, limit: limit)
                            } catch {
                                AudioDiagnostics.shared.log("SOURCE_SEARCH", "\(provider.id.rawValue) '\(query)': \(error.localizedDescription)")
                                return []
                            }
                        }
                        inner.addTask {
                            try? await Task.sleep(nanoseconds: UInt64(provider.searchTimeout * 1_000_000_000))
                            return nil
                        }
                        let first = await inner.next() ?? nil
                        inner.cancelAll()
                        return first
                    }
                    if let result {
                        return (provider.id, result)
                    }
                    AudioDiagnostics.shared.log("SOURCE_SEARCH", "\(provider.id.rawValue) '\(query)': timed out")
                    return (provider.id, [])
                }
            }
            for await (_, matches) in group { found.append(contentsOf: matches) }
        }
        return SourceSearchRules.merge(found, query: query, only: only, order: engine.order)
    }

    static func remember(_ matches: [ProviderMatch], engine: AudioFallbackEngine) async {
        for match in matches {
            await engine.selectManually(track(of: match).audioQuery, match)
        }
    }
}
