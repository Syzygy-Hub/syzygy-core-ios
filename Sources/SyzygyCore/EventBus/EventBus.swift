// MARK: - Event Bus
// Typed publish/subscribe channels with ordered, asynchronous, per-subscriber delivery.

import Foundation

/// A typed event bus for decoupled pub/sub communication.
///
/// Subscribers only receive events matching their registered type. Each subscriber has its
/// own unbounded queue: it receives events one at a time in publish order, and a slow
/// subscriber neither delays others nor causes events to be dropped.
@available(iOS 13.0, macOS 10.15, tvOS 13.0, watchOS 6.0, *)
public final class EventBus: @unchecked Sendable {
    private struct Subscriber {
        let id: UUID
        let send: @Sendable (any Sendable) -> Void
        let finish: @Sendable () -> Void
    }

    private let lock = NSLock()
    private var subscribers: [ObjectIdentifier: [Subscriber]] = [:]
    private let onHandlerError: (@Sendable (any Error, any Sendable) -> Void)?

    /// Creates a new event bus.
    /// - Parameter onHandlerError: Called with the error and the event when a handler throws.
    public init(onHandlerError: (@Sendable (any Error, any Sendable) -> Void)? = nil) {
        self.onHandlerError = onHandlerError
    }

    deinit {
        for subscriber in subscribers.values.joined() {
            subscriber.finish()
        }
    }

    /// Publishes an event to all subscribers registered for its type.
    /// - Parameter event: The event to publish.
    public func publish<E: Sendable>(_ event: E) {
        // Yielding under the lock gives every subscriber the same order; it runs no handler code.
        lock.lock()
        defer { lock.unlock() }
        for subscriber in subscribers[ObjectIdentifier(E.self)] ?? [] {
            subscriber.send(event)
        }
    }

    /// Subscribes to events of the specified type.
    /// - Parameters:
    ///   - type: The event type to subscribe to.
    ///   - handler: A closure invoked for each event. A thrown error is passed to
    ///     `onHandlerError` and delivery continues.
    /// - Returns: A `SubscriptionToken` that cancels the subscription on `cancel()` or `deinit`,
    ///   so keep a reference to it for as long as events are wanted.
    public func subscribe<E: Sendable>(
        to type: E.Type,
        handler: @escaping @Sendable (E) async throws -> Void
    ) -> SubscriptionToken {
        let key = ObjectIdentifier(type)
        let id = UUID()
        let (stream, continuation) = AsyncStream.makeStream(of: E.self)
        let token = SubscriptionToken { [weak self] in
            continuation.finish()
            self?.remove(id, for: key)
        }
        let subscriber = Subscriber(
            id: id,
            send: { event in
                if let typed = event as? E { continuation.yield(typed) }
            },
            finish: { continuation.finish() }
        )
        lock.lock()
        subscribers[key, default: []].append(subscriber)
        lock.unlock()

        let cancellation = token.cancellation
        let errorHandler = onHandlerError
        Task {
            for await event in stream {
                if cancellation.isCancelled { break }
                do {
                    try await handler(event)
                } catch {
                    errorHandler?(error, event)
                }
            }
        }
        return token
    }

    private func remove(_ id: UUID, for key: ObjectIdentifier) {
        lock.lock()
        defer { lock.unlock() }
        subscribers[key]?.removeAll { $0.id == id }
    }
}
