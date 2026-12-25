// MARK: - Navigation
// Route definitions, navigation stack model, and route guards.

import Foundation

/// A navigable route definition with a path and parameters.
public protocol Route: Sendable {
    /// The path segment identifying this route.
    var path: String { get }
    /// Parameters associated with this route.
    var parameters: [String: String] { get }
}

/// A guard that can allow or block navigation to a route.
public protocol RouteGuard: Sendable {
    /// Returns `true` if navigation to the route should be allowed.
    func canNavigate(to route: any Route) -> Bool
}

/// Manages a navigation stack and applies route guards before navigation.
///
/// `stack` and `guards` are protected by `lock`, which justifies `@unchecked Sendable`.
/// Guards run without the lock, so they may read or change the router. The stack can
/// therefore change between the guard check and the push or replace.
public final class Router: @unchecked Sendable {
    private let lock = NSLock()
    private var stack: [any Route] = []
    private var guards: [any RouteGuard] = []

    /// The currently active route (top of the stack), or `nil` if the stack is empty.
    public var currentRoute: (any Route)? {
        lock.lock(); defer { lock.unlock() }
        return stack.last
    }

    /// The number of routes on the navigation stack.
    public var stackDepth: Int {
        lock.lock(); defer { lock.unlock() }
        return stack.count
    }

    /// Creates an empty router.
    public init() {}

    /// Adds a route guard that is consulted before every navigation.
    /// - Parameter guard: The guard to add.
    public func addGuard(_ guard: any RouteGuard) {
        lock.lock(); defer { lock.unlock() }
        guards.append(`guard`)
    }

    /// Pushes a route onto the stack if all guards allow it.
    /// - Parameter route: The route to push.
    /// - Returns: `true` if the route was pushed, `false` if a guard blocked it.
    @discardableResult
    public func push(_ route: any Route) -> Bool {
        guard canPass(route) else { return false }
        lock.lock(); defer { lock.unlock() }
        stack.append(route)
        return true
    }

    /// Pops the top route from the stack.
    /// - Returns: The removed route, or `nil` if the stack was empty.
    @discardableResult
    public func pop() -> (any Route)? {
        lock.lock(); defer { lock.unlock() }
        return stack.isEmpty ? nil : stack.removeLast()
    }

    /// Pops all routes except the root.
    public func popToRoot() {
        lock.lock(); defer { lock.unlock() }
        guard stack.count > 1 else { return }
        stack = [stack[0]]
    }

    /// Replaces the top route with a new one if all guards allow it.
    /// On an empty stack the route is pushed.
    /// - Parameter route: The replacement route.
    /// - Returns: `true` if the replacement succeeded, `false` if a guard blocked it.
    @discardableResult
    public func replace(with route: any Route) -> Bool {
        guard canPass(route) else { return false }
        lock.lock(); defer { lock.unlock() }
        if !stack.isEmpty { stack.removeLast() }
        stack.append(route)
        return true
    }

    private func canPass(_ route: any Route) -> Bool {
        lock.lock()
        let current = guards
        lock.unlock()
        return current.allSatisfy { $0.canNavigate(to: route) }
    }
}
