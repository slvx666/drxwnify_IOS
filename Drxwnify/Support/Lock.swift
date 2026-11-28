import Foundation

extension NSLock {
    func withLockedValue<R>(_ body: () throws -> R) rethrows -> R {
        lock()
        defer { unlock() }
        return try body()
    }
}
