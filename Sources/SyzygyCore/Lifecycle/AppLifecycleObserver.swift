// MARK: - App Lifecycle
// Foreground/background state tracking, lifecycle observers, lifecycle-aware scoping.

import Foundation
import SyzygyFoundation

#if canImport(UIKit) && !os(watchOS)
import UIKit
#endif

/// Application lifecycle state.
public enum AppLifecycleState: Sendable, Equatable {
    case active
    case inactive
    case background
    case terminated
}

/// Observes app lifecycle transitions.
public protocol AppLifecycleObserver: AnyObject {
    /// Called when the lifecycle state changes.
    func lifecycleDidChange(to state: AppLifecycleState)
}

/// Tracks the app's current lifecycle state and notifies registered observers.
public final class AppLifecycleTracker: @unchecked Sendable {
    private let lock = NSLock()
    private var _state: AppLifecycleState
    private var _lastTransitionAt: SyzygyTimestamp?
    private var observers: [ObjectIdentifier: WeakObserver] = [:]
    private var _notificationTokens: [Any] = []

    /// The timestamp of the last lifecycle transition, or `nil` if no transition has occurred.
    public var lastTransitionAt: SyzygyTimestamp? {
        lock.lock()
        defer { lock.unlock() }
        return _lastTransitionAt
    }

    private struct WeakObserver {
        weak var value: (any AppLifecycleObserver)?
    }

    /// The current lifecycle state.
    public var currentState: AppLifecycleState {
        lock.lock()
        defer { lock.unlock() }
        return _state
    }

    /// Creates a lifecycle tracker.
    /// - Parameter initialState: The app's state now, if known (default: `.active`).
    public init(initialState: AppLifecycleState = .active) {
        self._state = initialState
    }

#if canImport(UIKit) && !os(watchOS)
    /// Creates an `AppLifecycleTracker` wired to `UIApplication` notifications.
    /// The initial state is read from `UIApplication`, so this runs on the main actor and is
    /// not available in app extensions.
    ///
    /// Observation tokens are kept alive on the returned tracker for its lifetime.
    /// - Parameter notificationCenter: The notification center to observe (default: `.default`).
    /// - Returns: A configured `AppLifecycleTracker`.
    @available(iOSApplicationExtension, unavailable)
    @available(tvOSApplicationExtension, unavailable)
    @MainActor
    public static func fromNotificationCenter(
        _ notificationCenter: NotificationCenter = .default
    ) -> AppLifecycleTracker {
        let tracker = AppLifecycleTracker(
            initialState: lifecycleState(for: UIApplication.shared.applicationState)
        )
        let pairs: [(Notification.Name, AppLifecycleState)] = [
            (UIApplication.didBecomeActiveNotification, .active),
            (UIApplication.willResignActiveNotification, .inactive),
            (UIApplication.didEnterBackgroundNotification, .background),
            (UIApplication.willEnterForegroundNotification, .inactive),
            (UIApplication.willTerminateNotification, .terminated)
        ]
        let tokens: [Any] = pairs.map { (name, state) in
            notificationCenter.addObserver(forName: name, object: nil, queue: nil) { [weak tracker] _ in
                tracker?.transition(to: state)
            }
        }
        tracker.lock.lock()
        tracker._notificationTokens = tokens
        tracker.lock.unlock()
        return tracker
    }

    static func lifecycleState(for state: UIApplication.State) -> AppLifecycleState {
        switch state {
        case .inactive: return .inactive
        case .background: return .background
        default: return .active
        }
    }
#endif

    /// Adds an observer (held weakly) that will be notified of state changes.
    /// - Parameter observer: The observer to add.
    public func addObserver(_ observer: any AppLifecycleObserver) {
        let id = ObjectIdentifier(observer)
        lock.lock()
        observers[id] = WeakObserver(value: observer)
        lock.unlock()
    }

    /// Removes an observer.
    /// - Parameter observer: The observer to remove.
    public func removeObserver(_ observer: any AppLifecycleObserver) {
        let id = ObjectIdentifier(observer)
        lock.lock()
        observers.removeValue(forKey: id)
        lock.unlock()
    }

    /// Transitions to a new state and notifies all observers.
    /// Does nothing if the tracker is already in that state.
    /// - Parameter state: The new lifecycle state.
    public func transition(to state: AppLifecycleState) {
        lock.lock()
        guard state != _state else {
            lock.unlock()
            return
        }
        _state = state
        _lastTransitionAt = SyzygyTimestamp.now()
        // Clean up nil references and collect live observers
        var liveObservers: [any AppLifecycleObserver] = []
        observers = observers.filter { _, weak in weak.value != nil }
        for (_, weak) in observers {
            if let observer = weak.value {
                liveObservers.append(observer)
            }
        }
        lock.unlock()
        for observer in liveObservers {
            observer.lifecycleDidChange(to: state)
        }
    }
}
