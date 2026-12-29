import Testing
import SyzygyFoundation
@testable import SyzygyCore

private struct TimestampSpy: LogDestination {
    let stamps = Box<[Int64]>([])

    func write(
        message: String,
        level: SyzygyCore.LogLevel,
        metadata: [String: String],
        timestamp: SyzygyTimestamp?,
        error: (any Error)?
    ) {
        stamps.mutate { $0.append(timestamp?.millisecondsSinceEpoch ?? -1) }
    }
}

@Suite("Clock Tests")
struct ClockTests {

    @Test func loggerStampsFromItsClock() {
        let clock = ManualTimeProvider()
        let spy = TimestampSpy()
        let logger = Logger(timeProvider: clock)
        logger.addDestination(spy)
        logger.log(.info, "first")
        clock.advance(by: 5)
        logger.log(.info, "second")
        logger.log(.info, "given", timestamp: SyzygyTimestamp(millisecondsSinceEpoch: 7))
        #expect(spy.stamps.value == [1_000_000, 1_000_005, 7])
    }

    @Test func schedulerRunsWhenItsClockReachesTheDelay() async throws {
        let clock = ManualTimeProvider()
        let executed = Box(false)
        DefaultScheduler(timeProvider: clock).schedule(after: .seconds(3600)) { executed.mutate { $0 = true } }
        clock.advance(by: 3_599_999)
        try await Task.sleep(for: .milliseconds(100))
        #expect(!executed.value)
        clock.advance(by: 1)
        #expect(await eventually { executed.value })
    }

    @Test func cancelledSchedulerTaskNeverRuns() async throws {
        let clock = ManualTimeProvider()
        let executed = Box(false)
        let task = DefaultScheduler(timeProvider: clock).schedule(after: .seconds(1)) {
            executed.mutate { $0 = true }
        }
        task.cancel()
        clock.advance(by: 2000)
        try await Task.sleep(for: .milliseconds(100))
        #expect(!executed.value)
    }

    @Test func throttlerMeasuresOnItsClock() {
        let clock = ManualTimeProvider()
        let throttler = Throttler(interval: .seconds(10), timeProvider: clock)
        let values = Box<[Int]>([])
        throttler.call { values.mutate { $0.append(1) } }
        clock.advance(by: 9999)
        throttler.call { values.mutate { $0.append(2) } }
        clock.advance(by: 1)
        throttler.call { values.mutate { $0.append(3) } }
        #expect(values.value == [1, 3])
    }

    @Test func debouncerFollowsItsClock() async throws {
        let clock = ManualTimeProvider()
        let executed = Box(false)
        let debouncer = Debouncer(delay: .seconds(3600), timeProvider: clock)
        debouncer.call { executed.mutate { $0 = true } }
        clock.advance(by: 3_599_999)
        try await Task.sleep(for: .milliseconds(100))
        #expect(!executed.value)
        clock.advance(by: 1)
        #expect(await eventually { executed.value })
    }

    @Test func throttlerRunsWhenItsClockMovedBack() {
        let clock = ManualTimeProvider()
        let throttler = Throttler(interval: .seconds(10), timeProvider: clock)
        let values = Box<[Int]>([])
        throttler.call { values.mutate { $0.append(1) } }
        clock.advance(by: -60_000)
        throttler.call { values.mutate { $0.append(2) } }
        clock.advance(by: 1)
        throttler.call { values.mutate { $0.append(3) } }
        #expect(values.value == [1, 2])
    }

    @Test func shorthandsStampFromTheLoggersClock() {
        let clock = ManualTimeProvider()
        let spy = TimestampSpy()
        let logger = Logger(timeProvider: clock)
        logger.addDestination(spy)
        logger.info("direct")
        let erased: any LoggerProtocol = logger
        erased.debug("a")
        erased.info("b", metadata: ["k": "v"])
        erased.warning("c")
        erased.error("d")
        erased.critical("e")
        #expect(spy.stamps.value == Array(repeating: 1_000_000, count: 6))
    }
}
