// MARK: - DI resolution tracking
// One frame per instance being created; shared creations also record what they wait for.

import Foundation

/// An instance that is being created. All mutable state is guarded by `graphLock`.
final class ResolutionFrame: @unchecked Sendable {
    private static let graphLock = NSLock()

    let container: ObjectIdentifier
    let key: ObjectIdentifier
    /// Whether other resolution chains can wait for this creation (singleton or scoped).
    let isShared: Bool
    private var finished = false
    private var waitingOn: [ResolutionFrame] = []

    init(container: ObjectIdentifier, key: ObjectIdentifier, isShared: Bool) {
        self.container = container
        self.key = key
        self.isShared = isShared
    }

    var isFinished: Bool {
        Self.graphLock.lock()
        defer { Self.graphLock.unlock() }
        return finished
    }

    func finish() {
        Self.graphLock.lock()
        defer { Self.graphLock.unlock() }
        finished = true
        waitingOn = []
    }

    /// Records that `source` waits for `target`.
    /// - Returns: `false` if `target` already waits, directly or indirectly, for a frame in `chain`.
    static func addWait(
        from source: ResolutionFrame?,
        to target: ResolutionFrame,
        chain: [ResolutionFrame]
    ) -> Bool {
        graphLock.lock()
        defer { graphLock.unlock() }
        var pending = [target]
        var seen: Set<ObjectIdentifier> = []
        while let frame = pending.popLast() {
            guard seen.insert(ObjectIdentifier(frame)).inserted else { continue }
            if chain.contains(where: { $0 === frame }) { return false }
            pending.append(contentsOf: frame.waitingOn)
        }
        source?.waitingOn.append(target)
        return true
    }

    static func removeWait(from source: ResolutionFrame?, to target: ResolutionFrame) {
        graphLock.lock()
        defer { graphLock.unlock() }
        guard let index = source?.waitingOn.firstIndex(where: { $0 === target }) else { return }
        source?.waitingOn.remove(at: index)
    }
}
