import Foundation

public enum PreferenceChange: Equatable { case set, removed, migrated }

public final class PreferenceSubscription {
    private let lock = NSLock()
    private let unregister: () -> Void
    private var callback: ((PreferenceChange) -> Void)?

    init(callback: @escaping (PreferenceChange) -> Void, unregister: @escaping () -> Void) {
        self.callback = callback
        self.unregister = unregister
    }

    /// Drops queued callbacks. A callback that has started delivery may finish.
    public func cancel() {
        lock.lock()
        let previous = callback
        callback = nil
        lock.unlock()
        if previous != nil { unregister() }
    }

    func deliver(_ change: PreferenceChange) {
        lock.lock()
        let handler = callback
        lock.unlock()
        handler?(change)
    }

    deinit { cancel() }
}
