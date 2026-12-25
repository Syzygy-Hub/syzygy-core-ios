// MARK: - Subscription token

import Foundation

/// The cancelled state of a subscription, shared with the delivery loop so that the loop
/// does not retain the token.
final class CancellationFlag: @unchecked Sendable {
    private let lock = NSLock()
    private var cancelled = false

    var isCancelled: Bool {
        lock.lock()
        defer { lock.unlock() }
        return cancelled
    }

    /// Marks as cancelled. Returns `true` only for the first call.
    func cancel() -> Bool {
        lock.lock()
        defer { lock.unlock() }
        if cancelled { return false }
        cancelled = true
        return true
    }
}

/// Token returned from a subscription; cancel to unsubscribe.
/// The subscription is automatically cancelled when the token is deallocated.
///
/// No delivery starts after `cancel()`; a handler that is already running is not interrupted.
public final class SubscriptionToken: Sendable {
    let cancellation = CancellationFlag()
    private let onCancel: @Sendable () -> Void

    /// Whether this subscription has been cancelled.
    public var isCancelled: Bool { cancellation.isCancelled }

    init(onCancel: @escaping @Sendable () -> Void) {
        self.onCancel = onCancel
    }

    /// Cancels the subscription. Calling it again does nothing.
    public func cancel() {
        guard cancellation.cancel() else { return }
        onCancel()
    }

    deinit {
        cancel()
    }
}
