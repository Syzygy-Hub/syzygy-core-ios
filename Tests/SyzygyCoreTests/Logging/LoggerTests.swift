import Testing
import Foundation
import SyzygyFoundation
@testable import SyzygyCore

@Suite("Logging Tests")
struct LoggerTests {

    struct CapturedEntry: Sendable {
        let message: String
        let level: SyzygyCore.LogLevel
        let metadata: [String: String]
        let timestamp: SyzygyFoundation.SyzygyTimestamp?
        let error: (any Error)?
    }

    struct SpyMessage: Sendable {
        let text: String
        let level: SyzygyCore.LogLevel
        let metadata: [String: String]
    }

    final class SpyDestination: LogDestination, Sendable {
        private let captured = Box<[CapturedEntry]>([])
        var entries: [CapturedEntry] { captured.value }
        var messages: [SpyMessage] {
            entries.map { SpyMessage(text: $0.message, level: $0.level, metadata: $0.metadata) }
        }
        func write(
            message: String,
            level: SyzygyCore.LogLevel,
            metadata: [String: String],
            timestamp: SyzygyFoundation.SyzygyTimestamp?,
            error: (any Error)?
        ) {
            let entry = CapturedEntry(
                message: message,
                level: level,
                metadata: metadata,
                timestamp: timestamp,
                error: error
            )
            captured.mutate { $0.append(entry) }
        }
    }

    @Test func entriesCarryATimestamp() {
        let spy = SpyDestination()
        let logger = Logger()
        logger.addDestination(spy)
        let before = SyzygyFoundation.SyzygyTimestamp.now()
        logger.log(.info, "stamped")
        let timestamp = spy.entries.first?.timestamp
        #expect(timestamp.map { $0 >= before && $0 <= .now() } == true)
    }

    @Test func loggerRoutesToDestination() {
        let spy = SpyDestination()
        let logger = Logger()
        logger.addDestination(spy)
        logger.log(.info, "hello", metadata: ["key": "val"])
        #expect(spy.messages.count == 1)
        #expect(spy.messages[0].text == "hello")
        #expect(spy.messages[0].metadata == ["key": "val"])
    }

    @Test func minLevelFilters() {
        let spy = SpyDestination()
        let logger = Logger()
        logger.addDestination(spy, minLevel: .warning)
        logger.log(.debug, "should be filtered")
        logger.log(.warning, "should pass")
        logger.log(.critical, "also passes")
        #expect(spy.messages.count == 2)
    }

    @Test func multipleDestinations() {
        let spy1 = SpyDestination()
        let spy2 = SpyDestination()
        let logger = Logger()
        logger.addDestination(spy1, minLevel: .debug)
        logger.addDestination(spy2, minLevel: .error)
        logger.log(.info, "info msg")
        #expect(spy1.messages.count == 1)
        #expect(spy2.messages.isEmpty)
    }

    // MARK: - FIX 8: Foundation LogEntry bridge tests

    @Test func foundationDebugMapsToDebug() {
        let spy = SpyDestination()
        let logger = Logger()
        logger.addDestination(spy)
        let entry = SyzygyFoundation.LogEntry(level: .debug, message: "dbg", timestamp: .now())
        logger.log(entry)
        #expect(spy.entries.count == 1)
        #expect(spy.entries[0].level == SyzygyCore.LogLevel.debug)
    }

    @Test func foundationInfoMapsToInfo() {
        let spy = SpyDestination()
        let logger = Logger()
        logger.addDestination(spy)
        let entry = SyzygyFoundation.LogEntry(level: .info, message: "inf", timestamp: .now())
        logger.log(entry)
        #expect(spy.entries[0].level == SyzygyCore.LogLevel.info)
    }

    @Test func foundationWarningMapsToWarning() {
        let spy = SpyDestination()
        let logger = Logger()
        logger.addDestination(spy)
        let entry = SyzygyFoundation.LogEntry(level: .warning, message: "wrn", timestamp: .now())
        logger.log(entry)
        #expect(spy.entries[0].level == SyzygyCore.LogLevel.warning)
    }

    @Test func foundationErrorMapsToError() {
        let spy = SpyDestination()
        let logger = Logger()
        logger.addDestination(spy)
        let entry = SyzygyFoundation.LogEntry(level: .error, message: "err", timestamp: .now())
        logger.log(entry)
        #expect(spy.entries[0].level == SyzygyCore.LogLevel.error)
    }

    @Test func foundationCriticalMapsToCritical() {
        let spy = SpyDestination()
        let logger = Logger()
        logger.addDestination(spy)
        let entry = SyzygyFoundation.LogEntry(level: .critical, message: "crit", timestamp: .now())
        logger.log(entry)
        #expect(spy.entries[0].level == SyzygyCore.LogLevel.critical)
    }

    @Test func foundationMetadataIsForwarded() {
        let spy = SpyDestination()
        let logger = Logger()
        logger.addDestination(spy)
        let entry = SyzygyFoundation.LogEntry(
            level: .info,
            message: "meta-test",
            timestamp: .now(),
            metadata: ["key": "value"]
        )
        logger.log(entry)
        #expect(spy.entries[0].metadata == ["key": "value"])
    }

    @Test func foundationTimestampIsForwarded() {
        let spy = SpyDestination()
        let logger = Logger()
        logger.addDestination(spy)
        let ts = SyzygyFoundation.SyzygyTimestamp(millisecondsSinceEpoch: 1_000_000)
        let entry = SyzygyFoundation.LogEntry(level: .info, message: "ts-test", timestamp: ts)
        logger.log(entry)
        #expect(spy.entries[0].timestamp?.millisecondsSinceEpoch == 1_000_000)
    }

    // MARK: - Console and concurrency

    @Test func consoleFormatIncludesTimestampMetadataAndError() {
        struct SampleError: Error, CustomStringConvertible { var description: String { "sample-error" } }
        let line = ConsoleLogDestination.format(
            message: "failed",
            level: .error,
            metadata: ["key": "value"],
            timestamp: SyzygyFoundation.SyzygyTimestamp(millisecondsSinceEpoch: 9_999_999),
            error: SampleError()
        )
        #expect(line.hasSuffix("ts=9999999 failed [\"key\": \"value\"] error=sample-error"))
        #expect(line.hasPrefix("[\(SyzygyCore.LogLevel.error)]"))
    }

    @Test func testConcurrentLogCallsFromMultipleTasks() async {
        let logger = Logger()
        let spy = SpyDestination()
        logger.addDestination(spy)
        await withTaskGroup(of: Void.self) { group in
            for attempt in 0..<10 {
                group.addTask {
                    logger.log(.debug, "message \(attempt)")
                }
            }
        }
        #expect(spy.messages.count == 10)
    }
}
