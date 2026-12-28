import Foundation
import Combine

/// Explicit hearts are independent from the result (or failure) of a VK network request.
final class VkLibraryChoices: ObservableObject {
    static let exclusionsFile = "vk_library_exclusions"
    private let prefs: Prefs
    private let exclusions: TypedStore
    private let copies: TypedStore
    private let owners: TypedStore
    private let lock = NSRecursiveLock()
    private var index = VkLibraryIndex(scope: "", values: [:])
    private var generation = 0
    private var subscription: AnyCancellable?
    let objectWillChange = ObservableObjectPublisher()

    init(_ prefs: Prefs) {
        self.prefs = prefs
        exclusions = prefs.shared(Self.exclusionsFile)
        copies = prefs.shared("vk_saved_tracks")
        owners = prefs.shared("like_owners")
        // Migrate the iOS-only dictionary once. Android copies from a backup take precedence.
        if let legacy = UserDefaults.standard.dictionary(forKey: "vk_saved_tracks") as? [String: String] {
            var values = copies.allValues()
            for (raw, copy) in legacy where values[raw] == nil { values[raw] = .string(copy) }
            copies.replaceAll(values)
            UserDefaults.standard.removeObject(forKey: "vk_saved_tracks")
        }
        reload()
        subscription = prefs.settings.changes.sink { [weak self] key in
            if key == PK.vkAccessToken.name || key == PK.vkUserId.name {
                self?.reload(force: key == PK.vkAccessToken.name)
            }
        }
    }

    var snapshot: VkLibraryIndex {
        lock.lock(); defer { lock.unlock() }
        return index
    }

    var session: Int {
        lock.lock(); defer { lock.unlock() }
        return generation
    }

    func reload(force: Bool = true) {
        lock.lock(); defer { lock.unlock() }
        let linked = !(prefs.settings.get(PK.vkAccessToken) ?? "").isEmpty
        let scope = VkLibraryIndex.scope(user: prefs.settings.get(PK.vkUserId), linked: linked)
        guard force || scope != index.scope else { return }
        generation &+= 1
        index = VkLibraryIndex(scope: scope, values: exclusions.allValues())
        if let user = index.user, owners.string(VkLibraryIndex.legacyOwner) == nil {
            owners.setString("VK@" + user, for: VkLibraryIndex.legacyOwner)
        }
        notify()
    }

    /// Keep a late add or remove from overwriting the imported preferences.
    func replacingLibrary<T>(_ body: () throws -> T) rethrows -> T {
        lock.lock()
        defer { reload(); lock.unlock() }
        generation &+= 1
        return try body()
    }

    func backupValues() -> [String: [String: PrefValue]] {
        lock.lock(); defer { lock.unlock() }
        var values = exclusions.allValues()
        values["version"] = .int(1)
        return [Self.exclusionsFile: values, "vk_saved_tracks": copies.allValues(), "like_owners": owners.allValues()]
    }

    private func notify() {
        DispatchQueue.main.async { [weak self] in
            self?.objectWillChange.send()
            NotificationCenter.default.post(name: .vkLibraryChanged, object: nil)
        }
    }

    private func publish(_ next: VkLibraryIndex) {
        guard next != index, !next.scope.isEmpty else { return }
        exclusions.replaceAll(next.writing(to: exclusions.allValues()))
        index = next
        notify()
    }

    func restore(_ key: String) {
        lock.lock(); defer { lock.unlock() }
        var next = index
        next.restore(key, saved: copies.allValues())
        publish(next)
    }

    func heart(_ track: Track, liked: Bool, main: CatalogSource?) {
        lock.lock(); defer { lock.unlock() }
        let id = track.catalogId ?? track.id
        let base = VkLibraryIndex.base(id: id)
        let prior = owners.string(track.id)
        let tag = index.user.map { "VK@" + $0 } ?? "VK@unknown"
        if !index.scope.isEmpty, let base {
            if liked {
                restore(index.scope + base)
            } else if prior == nil || prior == tag ||
                        (prior == "VK" && (owners.string(VkLibraryIndex.legacyOwner) ?? tag) == tag) {
                var next = index
                next.exclude(id, title: track.title, saved: copies.allValues())
                publish(next)
            }
        }
        if liked {
            let source = base != nil ? (index.scope.isEmpty ? "LOCAL" : "VK") : main?.rawValue ?? "LOCAL"
            if source == "VK" && index.user == nil && (prior == "VK" || prior?.hasPrefix("VK@") == true) { return }
            owners.setString(source == "VK" ? tag : source, for: track.id)
        } else {
            owners.remove(track.id)
        }
    }

    /// Snapshot once for a whole list. Do not iterate UserDefaults for every row.
    func visibleLikes(_ tracks: [Track]) -> [Track] {
        let view = snapshot
        let all = owners.allValues()
        let main = MainAccount.shared.main
        let linked = Set(MainAccount.shared.linked)
        let tag = view.user.map { "VK@" + $0 } ?? "VK@unknown"
        let legacy = all[VkLibraryIndex.legacyOwner].flatMap(String.fromPref) ?? tag
        return tracks.filter { track in
            let id = track.catalogId ?? track.id
            if view.contains(id) { return false }
            if case .string(let value) = all[track.id] {
                if value == "LOCAL" { return true }
                let owner = value == "VK" ? legacy : value
                if owner.hasPrefix("VK@") { return owner == tag && main == .VK }
                return owner == main?.rawValue
            }
            if VkLibraryIndex.base(id: id) != nil && linked.contains(.VK) { return main == .VK && legacy == tag }
            guard let source = track.catalogId.map(CatalogSource.of), linked.contains(source), track.catalogId?.hasPrefix("src:") != true else { return true }
            return source == main
        }
    }

    func savedCopy(_ raw: String) -> String? {
        lock.lock(); defer { lock.unlock() }
        return index.ownedCopy(raw, in: copies.allValues())
    }

    func recordCopy(_ raw: String, copy: String, session: Int) {
        lock.lock(); defer { lock.unlock() }
        guard session == generation, let user = index.user, let base = VkLibraryIndex.base(raw: copy),
              base.hasPrefix(user + "_"), VkLibraryIndex.base(raw: raw) != nil else { return }
        copies.setString(base, for: raw)
        let id = "src:VK:" + raw
        if index.contains(id) {
            var next = index
            next.exclude(id, title: "", saved: copies.allValues())
            publish(next)
        }
    }

    func forgetCopy(_ raw: String, copy: String, session: Int) {
        lock.lock(); defer { lock.unlock() }
        guard session == generation, let base = VkLibraryIndex.base(raw: raw) else { return }
        for (key, value) in copies.allValues() {
            if case .string(let saved) = value, VkLibraryIndex.base(raw: saved) == copy,
               VkLibraryIndex.base(raw: key) == base { copies.remove(key) }
        }
    }
}

extension Notification.Name {
    static let vkLibraryChanged = Notification.Name("drx.vkLibraryChanged")
}
