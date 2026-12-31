import Foundation

/// Polls until `condition` is true or the timeout passes, and returns its last value.
@available(iOS 13.0, macOS 10.15, tvOS 13.0, watchOS 6.0, *)
func eventually(timeout: TimeInterval = 60, _ condition: @Sendable () -> Bool) async -> Bool {
    let deadline = Date().addingTimeInterval(timeout)
    while !condition() {
        if Date() > deadline { return false }
        try? await Task.sleep(nanoseconds: 1_000_000)
    }
    return true
}
