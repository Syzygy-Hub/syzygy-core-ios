// MARK: - Scheduling
// Debounce, throttle, delayed execution, and cancellable tasks.

import Foundation
import SyzygyFoundation

/// A cancellable handle for a scheduled operation.
public protocol CancellableTask: Sendable {
    /// Cancels the scheduled operation.
    func cancel()
    /// Whether the task has been cancelled.
    var isCancelled: Bool { get }
}

/// A scheduler that can delay execution of actions.
public protocol SchedulerProtocol: Sendable {
    /// Schedules an action to run after a delay.
    /// - Parameters:
    ///   - delay: The duration to wait before executing.
    ///   - action: The action to execute.
    /// - Returns: A handle that can cancel the scheduled action.
    @discardableResult
    func schedule(after delay: Duration, action: @escaping @Sendable () -> Void) -> CancellableTask
}

/// Default scheduler using Swift concurrency `Task.sleep`.
@available(iOS 13.0, macOS 10.15, tvOS 13.0, watchOS 6.0, *)
public final class DefaultScheduler: SchedulerProtocol, Sendable {
    /// How often an injected clock is read while waiting.
    private static let clockCheckInterval = Duration.milliseconds(10)

    private let timeProvider: (any TimeProvider)?

    /// Creates a default scheduler that waits on the system clock.
    public init() {
        self.timeProvider = nil
    }

    /// Creates a scheduler that times delays by the given clock.
    ///
    /// An action runs once the clock has moved `delay` past the time it was scheduled, so a
    /// clock that stands still never runs it. The clock is read every 10 milliseconds or sooner.
    /// - Parameter timeProvider: The clock to read.
    public init(timeProvider: any TimeProvider) {
        self.timeProvider = timeProvider
    }

    /// Schedules an action after the specified delay.
    @discardableResult
    public func schedule(after delay: Duration, action: @escaping @Sendable () -> Void) -> CancellableTask {
        let handle = TaskHandle()
        let timeProvider = timeProvider
        // Read here, not in the task, so that the delay starts now.
        let start = timeProvider?.now()
        let task = Task {
            if let timeProvider, let start {
                try await Self.wait(delay, from: start, on: timeProvider)
            } else {
                try await Task.sleep(for: delay)
            }
            guard !Task.isCancelled else { return }
            action()
        }
        handle.setTask(task)
        return handle
    }

    private static func wait(
        _ delay: Duration,
        from start: SyzygyTimestamp,
        on timeProvider: any TimeProvider
    ) async throws {
        while true {
            let elapsed = timeProvider.now().millisecondsSinceEpoch - start.millisecondsSinceEpoch
            let remaining = delay - .milliseconds(elapsed)
            guard remaining > .zero else { return }
            try await Task.sleep(for: min(remaining, clockCheckInterval))
        }
    }
}

/// A cancellable wrapper around a Swift `Task`.
@available(iOS 13.0, macOS 10.15, tvOS 13.0, watchOS 6.0, *)
public final class TaskHandle: CancellableTask, @unchecked Sendable {
    private let lock = NSLock()
    private var task: Task<Void, any Error>?
    private var _isCancelled = false

    /// Whether this task has been cancelled.
    public var isCancelled: Bool {
        lock.lock()
        defer { lock.unlock() }
        return _isCancelled
    }

    init() {}

    func setTask(_ task: Task<Void, any Error>) {
        lock.lock()
        self.task = task
        if _isCancelled { task.cancel() }
        lock.unlock()
    }

    /// Cancels the underlying task.
    public func cancel() {
        lock.lock()
        _isCancelled = true
        let pendingTask = task
        lock.unlock()
        pendingTask?.cancel()
    }
}

/// Debounces rapid calls, executing only after a quiet period.
public final class Debouncer: @unchecked Sendable {
    private let delay: Duration
    private let scheduler: any SchedulerProtocol
    private let lock = NSLock()
    private var pending: CancellableTask?
    private var generation: UInt64 = 0

    /// Creates a debouncer.
    /// - Parameters:
    ///   - delay: The quiet period duration before executing.
    ///   - scheduler: The scheduler to use (default: `DefaultScheduler`).
    public init(delay: Duration, scheduler: any SchedulerProtocol = DefaultScheduler()) {
        self.delay = delay
        self.scheduler = scheduler
    }

    /// Creates a debouncer whose quiet period is measured on the given clock.
    ///
    /// The action runs once the clock has moved `delay` past the last call, so a clock that stands
    /// still never runs it.
    /// - Parameters:
    ///   - delay: The quiet period duration before executing.
    ///   - timeProvider: The clock to read.
    public convenience init(delay: Duration, timeProvider: any TimeProvider) {
        self.init(delay: delay, scheduler: DefaultScheduler(timeProvider: timeProvider))
    }

    /// Schedules the action, cancelling any previously pending action.
    /// - Parameter action: The action to debounce.
    public func call(_ action: @escaping @Sendable () -> Void) {
        let (current, previous) = advance()
        previous?.cancel()
        // The scheduler is called without the lock, so it may run the action immediately.
        let task = scheduler.schedule(after: delay) { [self] in
            guard isCurrent(current) else { return }
            action()
        }
        lock.lock()
        let isLatest = generation == current
        if isLatest { pending = task }
        lock.unlock()
        if !isLatest { task.cancel() }
    }

    /// Cancels the pending action, if any.
    public func cancel() {
        advance().previous?.cancel()
    }

    private func advance() -> (current: UInt64, previous: CancellableTask?) {
        lock.lock()
        defer { lock.unlock() }
        generation += 1
        let previous = pending
        pending = nil
        return (generation, previous)
    }

    private func isCurrent(_ value: UInt64) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        return generation == value
    }
}

/// Throttles rapid calls, allowing execution at most once per interval.
///
/// The first call runs immediately on the caller's thread. Calls within the interval are
/// dropped: they are never queued or run later. A clock that has moved back since the last run
/// lets the next call run.
public final class Throttler: @unchecked Sendable {
    private let interval: Duration
    private let clock: @Sendable () -> ContinuousClock.Instant
    private let lock = NSLock()
    private var lastExecution: ContinuousClock.Instant?

    /// Creates a throttler.
    /// - Parameters:
    ///   - interval: The minimum interval between executions.
    ///   - clock: A closure returning the current instant. Defaults to `ContinuousClock.now`.
    ///            Inject a fake clock in tests to control time deterministically.
    public init(
        interval: Duration,
        clock: @Sendable @escaping () -> ContinuousClock.Instant = { ContinuousClock.now }
    ) {
        self.interval = interval
        self.clock = clock
    }

    /// Creates a throttler that measures the interval on the given clock.
    /// - Parameters:
    ///   - interval: The minimum interval between executions.
    ///   - timeProvider: The clock to read.
    public convenience init(interval: Duration, timeProvider: any TimeProvider) {
        let origin = ContinuousClock.now
        self.init(interval: interval) {
            origin.advanced(by: .milliseconds(timeProvider.now().millisecondsSinceEpoch))
        }
    }

    /// Executes the action only if enough time has passed since the last execution.
    /// - Parameter action: The action to throttle.
    public func call(_ action: @escaping @Sendable () -> Void) {
        let now = clock()
        lock.lock()
        if let last = lastExecution, now >= last, now - last < interval {
            lock.unlock()
            return
        }
        lastExecution = now
        lock.unlock()
        action()
    }
}
