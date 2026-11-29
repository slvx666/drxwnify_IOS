import Foundation
import MetricKit
import UIKit

private func drxExceptionHandler(_ exception: NSException) {
    let report = ([exception.name.rawValue, exception.reason ?? ""] + exception.callStackSymbols).joined(separator: "\n")
    AppLogs.shared.saveCrash(report)
}

private func drxSignalHandler(_ code: Int32) {
    AppLogs.shared.saveCrash("Signal \(code)\n" + Thread.callStackSymbols.joined(separator: "\n"))
    signal(code, SIG_DFL)
    raise(code)
}

final class AppLogs: NSObject, MXMetricManagerSubscriber {
    static let shared = AppLogs()

    private let lock = NSLock()
    private let file = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        .appendingPathComponent("crash_log.txt")
    private let marker = "##### crash "

    static func install() {
        NSSetUncaughtExceptionHandler(drxExceptionHandler)
        for code in [SIGABRT, SIGILL, SIGSEGV, SIGBUS, SIGFPE] {
            signal(code, drxSignalHandler)
        }
        MXMetricManager.shared.add(shared)
    }

    deinit { MXMetricManager.shared.remove(self) }

    func saveCrash(_ report: String) {
        lock.lock()
        defer { lock.unlock() }
        let old = (try? String(contentsOf: file, encoding: .utf8)) ?? ""
        let kept = old.components(separatedBy: marker).filter { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }.suffix(4)
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd HH:mm:ss"
        let next = marker + formatter.string(from: Date()) + "\n" + report.trimmingCharacters(in: .whitespacesAndNewlines) + "\n"
        let text = (kept.map { marker + $0.trimmingCharacters(in: .whitespacesAndNewlines) + "\n" } + [next]).joined(separator: "\n")
        try? text.write(to: file, atomically: true, encoding: .utf8)
    }

    func crashes() -> String {
        lock.lock()
        defer { lock.unlock() }
        return (try? String(contentsOf: file, encoding: .utf8)) ?? ""
    }

    func clear() {
        lock.lock()
        defer { lock.unlock() }
        try? FileManager.default.removeItem(at: file)
    }

    func report() -> String {
        let device = UIDevice.current
        let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "?"
        let build = Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "?"
        return "Drxwnify iOS \(version) (\(build))\n\(device.model), iOS \(device.systemVersion)\n\n"
            + "===== Crashes =====\n" + (crashes().isEmpty ? "(none saved)" : crashes())
            + "\n===== Audio and playback journal =====\n" + AudioDiagnostics.shared.exportText()
    }

    func exportFileURL() -> URL? {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd-HHmm"
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("drxwnify-log-\(formatter.string(from: Date())).txt")
        do {
            try report().write(to: url, atomically: true, encoding: .utf8)
            return url
        } catch {
            return nil
        }
    }

    func metricManager(_ manager: MXMetricManager, didReceive payloads: [MXDiagnosticPayload]) {
        for payload in payloads {
            if let data = try? JSONSerialization.data(withJSONObject: payload.jsonRepresentation(), options: [.prettyPrinted]),
               let text = String(data: data, encoding: .utf8) {
                saveCrash(text)
            }
        }
    }
}
