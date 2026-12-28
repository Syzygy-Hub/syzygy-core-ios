// MARK: - DI Container
// Thread-safe dependency injection container with singleton, transient, and scoped lifetimes.

import Foundation
import SyzygyFoundation

/// Lifetime scope for a registered dependency.
public enum Lifetime: Sendable {
    /// One instance, created with and cached by the container that registered it.
    case singleton
    /// A new instance is created on every resolution.
    case transient
    /// One instance per container that resolves it: a parent and each child get their own.
    case scoped
}

/// Errors thrown during dependency resolution.
public enum ContainerError: Error, Sendable, Equatable {
    /// No factory registered for the requested type.
    case notRegistered(String)
    /// A circular dependency was detected during resolution.
    case circularDependency(String)
}

extension ContainerError: SyzygyError {
    /// `not_registered` or `circular_dependency`.
    public var code: SyzygyErrorCode {
        switch self {
        case .notRegistered: return "not_registered"
        case .circularDependency: return "circular_dependency"
        }
    }

    /// What went wrong, naming the type.
    public var message: String {
        switch self {
        case .notRegistered(let type): return "Nothing is registered for \(type)."
        case .circularDependency(let type): return "Circular dependency while resolving \(type)."
        }
    }

    /// Always `.error`.
    public var severity: SyzygyErrorSeverity { .error }
    /// Always `nil`.
    public var underlyingError: (any Error)? { nil }
    /// `nil`, so that `localizedDescription` reads as it did in 3.5.0.
    public var errorDescription: String? { nil }
}

/// A dependency injection container, isolated as an actor.
///
/// - Concurrent resolutions of a singleton or scoped type share one creation.
/// - Circular dependencies are detected per resolution chain, using a task-local value.
///   Work started with `Task.detached` inside a factory starts a new chain.
/// - Cancelling a caller does not cancel a shared creation that other callers are waiting for.
@available(iOS 13.0, macOS 10.15, tvOS 13.0, watchOS 6.0, *)
public actor Container {
    private struct Registration: Sendable {
        let id = UUID()
        let lifetime: Lifetime
        let factory: @Sendable (Container) async throws -> any Sendable
    }

    private struct Instance {
        let registrationID: UUID
        let value: any Sendable
    }

    private struct Flight {
        let registrationID: UUID
        let frame: ResolutionFrame
        let task: Task<any Sendable, any Error>
    }

    /// The creations that the current task is nested inside.
    @TaskLocal private static var chain: [ResolutionFrame] = []

    private var registrations: [ObjectIdentifier: Registration] = [:]
    private var instances: [ObjectIdentifier: Instance] = [:]
    private var flights: [ObjectIdentifier: Flight] = [:]
    private let parent: Container?

    /// Creates a new container, optionally inheriting registrations from a parent.
    /// - Parameter parent: An optional parent container for hierarchical resolution.
    public init(parent: Container? = nil) {
        self.parent = parent
    }

    /// Registers a factory for the given type with the specified lifetime.
    /// Registering a type again replaces the factory and drops the cached instance.
    /// - Parameters:
    ///   - type: The type to register.
    ///   - lifetime: The lifetime scope for instances (default: `.transient`).
    ///   - factory: A closure that produces an instance. It receives the container to resolve
    ///     nested dependencies from: the registering container for singletons, otherwise
    ///     the resolving container.
    public func register<T: Sendable>(
        _ type: T.Type,
        lifetime: Lifetime = .transient,
        factory: @Sendable @escaping (Container) async throws -> T
    ) {
        let key = ObjectIdentifier(type)
        registrations[key] = Registration(lifetime: lifetime) { try await factory($0) }
        instances[key] = nil
        flights[key] = nil
    }

    /// Resolves an instance of the requested type.
    /// - Parameter type: The type to resolve.
    /// - Returns: An instance of the requested type.
    /// - Throws: `ContainerError.notRegistered` if no factory is found,
    ///           `ContainerError.circularDependency` if a cycle is detected,
    ///           or any error thrown by the factory.
    public func resolve<T: Sendable>(_ type: T.Type) async throws -> T {
        let key = ObjectIdentifier(type)
        let name = String(describing: type)
        guard let (owner, registration) = await lookup(key) else {
            throw ContainerError.notRegistered(name)
        }

        let value: any Sendable
        switch registration.lifetime {
        case .singleton:
            value = try await owner.shared(key, name: name, registration: registration)
        case .scoped:
            value = try await shared(key, name: name, registration: registration)
        case .transient:
            value = try await transient(key, name: name, registration: registration)
        }
        guard let typed = value as? T else {
            throw ContainerError.notRegistered(name)
        }
        return typed
    }

    /// Creates a child container that inherits this container's registrations via parent lookup.
    /// The child has its own scoped instances.
    /// - Returns: A new child `Container`.
    public func createChildContainer() -> Container {
        Container(parent: self)
    }

    /// Removes all registrations and cached instances of this container.
    ///
    /// Afterwards `resolve` throws `ContainerError.notRegistered` for types that neither this
    /// container nor a parent has registered.
    public func resetRegistrations() {
        registrations = [:]
        instances = [:]
        flights = [:]
    }

    /// Releases this container's instances and registrations. Parents are not affected.
    public func dispose() {
        resetRegistrations()
    }

    // MARK: - Private resolution helpers

    private func lookup(_ key: ObjectIdentifier) async -> (Container, Registration)? {
        if let registration = registrations[key] { return (self, registration) }
        return await parent?.lookup(key)
    }

    /// The active frames of the current chain; throws if `key` is already being created here.
    private func activeChain(_ key: ObjectIdentifier, name: String) throws -> [ResolutionFrame] {
        let active = Self.chain.filter { !$0.isFinished }
        let id = ObjectIdentifier(self)
        guard !active.contains(where: { $0.container == id && $0.key == key }) else {
            throw ContainerError.circularDependency(name)
        }
        return active
    }

    private func transient(
        _ key: ObjectIdentifier,
        name: String,
        registration: Registration
    ) async throws -> any Sendable {
        let chain = try activeChain(key, name: name)
        let frame = ResolutionFrame(container: ObjectIdentifier(self), key: key, isShared: false)
        defer { frame.finish() }
        return try await Self.run(registration.factory, in: self, chain: chain + [frame])
    }

    /// Returns the cached instance of a singleton or scoped type, creating it at most once.
    private func shared(
        _ key: ObjectIdentifier,
        name: String,
        registration inherited: Registration
    ) async throws -> any Sendable {
        let registration = registrations[key] ?? inherited
        if let instance = instances[key], instance.registrationID == registration.id {
            return instance.value
        }

        let chain = try activeChain(key, name: name)
        let flight: Flight
        if let existing = flights[key], existing.registrationID == registration.id {
            flight = existing
        } else {
            flight = startFlight(key, registration: registration, chain: chain)
        }

        // Waiting for a creation that is itself waiting for this chain would never end.
        let source = chain.last(where: \.isShared)
        guard ResolutionFrame.addWait(from: source, to: flight.frame, chain: chain) else {
            throw ContainerError.circularDependency(name)
        }
        defer { ResolutionFrame.removeWait(from: source, to: flight.frame) }
        return try await flight.task.value
    }

    /// Starts a creation that is unstructured, so that a cancelled caller cannot cancel it
    /// for the others.
    private func startFlight(
        _ key: ObjectIdentifier,
        registration: Registration,
        chain: [ResolutionFrame]
    ) -> Flight {
        let frame = ResolutionFrame(container: ObjectIdentifier(self), key: key, isShared: true)
        let factory = registration.factory
        let task = Task { () async throws -> any Sendable in
            do {
                let value = try await Self.run(factory, in: self, chain: chain + [frame])
                self.complete(key, frame: frame, value: value)
                return value
            } catch {
                self.complete(key, frame: frame, value: nil)
                throw error
            }
        }
        let flight = Flight(registrationID: registration.id, frame: frame, task: task)
        flights[key] = flight
        return flight
    }

    private func complete(_ key: ObjectIdentifier, frame: ResolutionFrame, value: (any Sendable)?) {
        frame.finish()
        // Re-registering or resetting removes the flight; its result is then not cached.
        guard let flight = flights[key], flight.frame === frame else { return }
        flights[key] = nil
        if let value {
            instances[key] = Instance(registrationID: flight.registrationID, value: value)
        }
    }

    private static func run(
        _ factory: @Sendable (Container) async throws -> any Sendable,
        in container: Container,
        chain: [ResolutionFrame]
    ) async throws -> any Sendable {
        try await $chain.withValue(chain) {
            try await factory(container)
        }
    }
}
