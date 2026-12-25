import Testing
import Foundation
@testable import SyzygyCore

private final class ManualScheduler: SchedulerProtocol, Sendable {
    final class Handle: CancellableTask, Sendable {
        let cancelled = Box(false)
        var isCancelled: Bool { cancelled.value }
        func cancel() { cancelled.mutate { $0 = true } }
    }

    let scheduled = Box<[(handle: Handle, action: @Sendable () -> Void)]>([])

    func schedule(after delay: Duration, action: @escaping @Sendable () -> Void) -> CancellableTask {
        let handle = Handle()
        scheduled.mutate { $0.append((handle, action)) }
        return handle
    }

    /// Runs every scheduled action, even cancelled ones, like a scheduler that lost the race.
    func fireAll() {
        for entry in scheduled.value { entry.action() }
    }
}

@Suite("Scheduling Tests")
struct SchedulerTests {

    @Test func defaultSchedulerExecutesAfterDelay() async {
        let executed = Box(false)
        DefaultScheduler().schedule(after: .milliseconds(10)) { executed.mutate { $0 = true } }
        #expect(await eventually { executed.value })
    }

    @Test func cancelPreventsExecution() async throws {
        let executed = Box(false)
        let task = DefaultScheduler().schedule(after: .milliseconds(100)) { executed.mutate { $0 = true } }
        task.cancel()
        #expect(task.isCancelled)
        try await Task.sleep(for: .milliseconds(250))
        #expect(!executed.value)
    }

    @Test func debouncerOnlyExecutesLastCall() {
        let scheduler = ManualScheduler()
        let debouncer = Debouncer(delay: .seconds(1), scheduler: scheduler)
        let values = Box<[Int]>([])
        for value in 1...3 { debouncer.call { values.mutate { $0.append(value) } } }
        scheduler.fireAll()
        #expect(values.value == [3])
    }

    @Test func debouncerCancelPreventsAction() {
        let scheduler = ManualScheduler()
        let debouncer = Debouncer(delay: .seconds(1), scheduler: scheduler)
        let executed = Box(false)
        debouncer.call { executed.mutate { $0 = true } }
        debouncer.cancel()
        debouncer.cancel()
        scheduler.fireAll()
        #expect(!executed.value)
        #expect(scheduler.scheduled.value.allSatisfy { $0.handle.isCancelled })
    }

    @Test func debouncerRunsAfterTheQuietPeriod() async {
        let debouncer = Debouncer(delay: .milliseconds(10))
        let executed = Box(false)
        debouncer.call { executed.mutate { $0 = true } }
        #expect(await eventually { executed.value })
    }

    @Test func throttlerDropsCallsWithinInterval() {
        let fakeNow = Box(ContinuousClock.now)
        let throttler = Throttler(interval: .seconds(10), clock: { fakeNow.value })
        let values = Box<[Int]>([])
        throttler.call { values.mutate { $0.append(1) } }
        #expect(values.value == [1])
        throttler.call { values.mutate { $0.append(2) } }
        fakeNow.mutate { $0 = $0.advanced(by: .seconds(9)) }
        throttler.call { values.mutate { $0.append(3) } }
        fakeNow.mutate { $0 = $0.advanced(by: .seconds(1)) }
        throttler.call { values.mutate { $0.append(4) } }
        #expect(values.value == [1, 4])
    }

    @Test(.timeLimit(.minutes(1))) func throttlerActionRunsOutsideTheLock() {
        let throttler = Throttler(interval: .seconds(10))
        let count = Box(0)
        throttler.call {
            throttler.call { count.mutate { $0 += 100 } }
            count.mutate { $0 += 1 }
        }
        #expect(count.value == 1)
    }
}
