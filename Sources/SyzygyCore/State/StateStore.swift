// MARK: - State Management
// Reactive state stores with reducers, selectors, and AsyncStream-based observation.

import Foundation

/// Reduces the current state with an action to produce a new state.
public protocol StateReducer<State, Action> {
    associatedtype State
    associatedtype Action
    /// Produces a new state by applying the action to the current state.
    func reduce(state: State, action: Action) -> State
}

/// A reactive store that holds immutable state, dispatches actions through a reducer,
/// and provides observation via `AsyncStream`.
///
/// The reducer runs while the store's lock is held, so it must be a pure function that does
/// not call back into the store.
@available(iOS 13.0, macOS 10.15, tvOS 13.0, watchOS 6.0, *)
public final class StateStore<State: Sendable, Action: Sendable>: @unchecked Sendable {
    private let lock = NSLock()
    private var _state: State
    private let reducer: @Sendable (State, Action) -> State
    private var continuations: [UUID: AsyncStream<State>.Continuation] = [:]
    private var isDisposed = false

    /// The current state snapshot.
    public var currentState: State {
        lock.lock()
        defer { lock.unlock() }
        return _state
    }

    /// Creates a store with an initial state and a reducer function.
    /// - Parameters:
    ///   - initial: The initial state value.
    ///   - reducer: A pure function that produces new state from state + action.
    public init(initial: State, reducer: @Sendable @escaping (State, Action) -> State) {
        self._state = initial
        self.reducer = reducer
    }

    /// Creates a store using a `StateReducer` conformance.
    /// - Parameters:
    ///   - initial: The initial state value.
    ///   - reducer: A `StateReducer` instance.
    public convenience init<R: StateReducer>(initial: State, reducer: R)
    where R.State == State, R.Action == Action, R: Sendable {
        self.init(initial: initial) { state, action in
            reducer.reduce(state: state, action: action)
        }
    }

    /// Dispatches an action through the reducer, updating the state and notifying observers.
    /// Does nothing after `dispose()`.
    /// - Parameter action: The action to dispatch.
    public func dispatch(_ action: Action) {
        lock.lock()
        defer { lock.unlock() }
        guard !isDisposed else { return }
        _state = reducer(_state, action)
        // Yielding under the lock keeps observers in order, so they end on the latest state.
        for continuation in continuations.values {
            continuation.yield(_state)
        }
    }

    /// Returns an `AsyncStream` that emits the current state immediately, then every subsequent
    /// state change, in order. On a disposed store it emits the current state and finishes.
    /// - Returns: An `AsyncStream` of state values.
    public func observe() -> AsyncStream<State> {
        let id = UUID()
        return AsyncStream { continuation in
            continuation.onTermination = { @Sendable _ in
                self.lock.lock()
                self.continuations.removeValue(forKey: id)
                self.lock.unlock()
            }
            self.lock.lock()
            continuation.yield(self._state)
            let disposed = self.isDisposed
            if !disposed { self.continuations[id] = continuation }
            self.lock.unlock()
            if disposed { continuation.finish() }
        }
    }

    /// Finishes all observer streams and ignores further actions. `currentState` stays readable.
    public func dispose() {
        lock.lock()
        isDisposed = true
        let active = continuations
        continuations = [:]
        lock.unlock()
        // `finish()` runs `onTermination`, which takes the lock, so it is called outside it.
        for continuation in active.values {
            continuation.finish()
        }
    }

    /// Returns an `AsyncStream` that emits derived values from state, de-duplicating consecutive equal values.
    /// - Parameter selector: A function that extracts a derived value from the state.
    /// - Returns: An `AsyncStream` of the selected values, only emitting when the value changes.
    public func select<T: Equatable & Sendable>(_ selector: @Sendable @escaping (State) -> T) -> AsyncStream<T> {
        let source = observe()
        return AsyncStream { continuation in
            let task = Task {
                var last: T?
                for await state in source {
                    let value = selector(state)
                    if value != last {
                        last = value
                        continuation.yield(value)
                    }
                }
                continuation.finish()
            }
            continuation.onTermination = { @Sendable _ in
                task.cancel()
            }
        }
    }
}
