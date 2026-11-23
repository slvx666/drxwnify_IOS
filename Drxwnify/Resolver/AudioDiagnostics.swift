import Foundation
import Network
import UIKit

/// Журнал поиска и воспроизведения аудио — перенос `resolver/AudioDiagnostics.kt` (Android 2.0.1 / 2.2.0).
/// Записывает события резолвера, ошибки и состояние сети/VPN в кольцевой буфер и экспортирует `.txt` файл.
final class AudioDiagnostics: ObservableObject {
    static let shared = AudioDiagnostics()

    struct Entry: Identifiable {
        let id = UUID()
        let timestamp: Date
        let tag: String
        let message: String
    }

    @Published private(set) var entries: [Entry] = []

    private let lock = NSLock()
    private let maxEntries = 400
    private let monitor = NWPathMonitor()
    private let monitorQueue = DispatchQueue(label: "com.drxwnify.netdiag")
    private var netSummary = "unknown"

    private init() {
        monitor.pathUpdateHandler = { [weak self] path in
            guard let self = self else { return }
            var parts: [String] = [path.status == .satisfied ? "ONLINE" : "OFFLINE"]
            if path.usesInterfaceType(.wifi) { parts.append("Wi-Fi") }
            if path.usesInterfaceType(.cellular) { parts.append("Cellular") }
            if path.usesInterfaceType(.wiredEthernet) { parts.append("Ethernet") }
            if Self.isVpnActive() { parts.append("VPN=ON") } else { parts.append("VPN=OFF") }
            self.lock.lock()
            self.netSummary = parts.joined(separator: ", ")
            self.lock.unlock()
        }
        monitor.start(queue: monitorQueue)
    }

    func log(_ tag: String, _ message: String) {
        let entry = Entry(timestamp: Date(), tag: tag, message: message)
        DispatchQueue.main.async {
            self.entries.append(entry)
            if self.entries.count > self.maxEntries {
                self.entries.removeFirst(self.entries.count - self.maxEntries)
            }
        }
    }

    func clear() {
        DispatchQueue.main.async {
            self.entries.removeAll()
        }
    }

    func exportText() -> String {
        let df = DateFormatter()
        df.dateFormat = "HH:mm:ss.SSS"
        lock.lock()
        let net = netSummary
        lock.unlock()

        let appVer = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "?"
        let build = Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "?"
        let osVer = UIDevice.current.systemVersion
        let model = UIDevice.current.model

        var lines: [String] = [
            "=== Drxwnify iOS Audio Search Log ===",
            "App: \(appVer) (\(build)) | iOS \(osVer) (\(model))",
            "Network: \(net)",
            "YouTube lastBlock: \(YouTubeProvider.lastBlock ?? "none")",
            "Entries: \(entries.count)",
            "=====================================",
        ]
        for e in entries {
            lines.append("[\(df.string(from: e.timestamp))] [\(e.tag)] \(e.message)")
        }
        return lines.joined(separator: "\n") + "\n"
    }

    func exportFileURL() -> URL? {
        let text = exportText()
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("drxwnify-audio-log.txt")
        do {
            try text.write(to: url, atomically: true, encoding: .utf8)
            return url
        } catch {
            return nil
        }
    }

    func isVpnActive() -> Bool { Self.isVpnActive() }

    static var isCellular: Bool {
        shared.lock.lock()
        defer { shared.lock.unlock() }
        return shared.netSummary.contains("Cellular") && !shared.netSummary.contains("Wi-Fi")
    }

    var networkStatus: String {
        lock.lock()
        defer { lock.unlock() }
        if netSummary.contains("Cellular") && !netSummary.contains("Wi-Fi") { return "cellular" }
        if netSummary.contains("Wi-Fi") { return "wifi" }
        return "other"
    }

    static func isVpnActive() -> Bool {
        guard let cfDict = CFNetworkCopySystemProxySettings()?.takeRetainedValue() as? [String: Any],
              let scoped = cfDict["__SCOPED__"] as? [String: Any] else {
            return false
        }
        let vpnPrefixes = ["tap", "tun", "ppp", "ipsec", "utun"]
        for key in scoped.keys {
            let low = key.lowercased()
            if vpnPrefixes.contains(where: { low.hasPrefix($0) }) { return true }
        }
        return false
    }
}
