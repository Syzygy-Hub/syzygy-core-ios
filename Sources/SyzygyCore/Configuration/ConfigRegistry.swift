// MARK: - Configuration
// In-memory config registry, environment-based switching, and typed config access.

import Foundation
import SyzygyFoundation

// SyzygyEnvironment is provided by SyzygyFoundation:
//   public enum SyzygyEnvironment: String, Equatable, Codable, Sendable {
//       case debug        // replaces Core's former .development
//       case staging
//       case production
//   }

/// A typed configuration key with a name and default value.
public struct ConfigKey<Value: Sendable>: Sendable {
    /// The key name.
    public let name: String
    /// The default value used when no value has been set.
    public let defaultValue: Value

    /// Creates a configuration key.
    public init(name: String, defaultValue: Value) {
        self.name = name
        self.defaultValue = defaultValue
    }
}

/// Errors thrown when reading configuration.
public enum ConfigError: Error, Sendable, Equatable {
    /// The stored value cannot be read as the key's type.
    case typeMismatch(key: String, expected: String, actual: String)
}

extension ConfigError: SyzygyError {
    /// `type_mismatch`.
    public var code: SyzygyErrorCode { "type_mismatch" }

    /// What went wrong, naming the key and both types.
    public var message: String {
        switch self {
        case let .typeMismatch(key, expected, actual):
            return "Key \(key) holds \(actual), not \(expected)."
        }
    }

    /// Always `.error`.
    public var severity: SyzygyErrorSeverity { .error }
    /// Always `nil`.
    public var underlyingError: (any Error)? { nil }
    /// `nil`, so that `localizedDescription` reads as it did in 3.5.0.
    public var errorDescription: String? { nil }
}

/// In-memory configuration registry with typed access and environment-specific overlays.
public final class ConfigRegistry: @unchecked Sendable {
    private let lock = NSLock()
    private var _environment: SyzygyEnvironment
    private var globalValues: [String: Any] = [:]
    private var envValues: [SyzygyEnvironment: [String: Any]] = [:]

    /// The current environment.
    public var environment: SyzygyEnvironment {
        lock.lock()
        defer { lock.unlock() }
        return _environment
    }

    /// Creates a config registry for the given environment.
    /// - Parameter environment: The initial environment (default: `.production`).
    public init(environment: SyzygyEnvironment = .production) {
        self._environment = environment
    }

    /// Returns the value for a key: environment-specific value > global value > default.
    ///
    /// - Parameter key: The configuration key to look up.
    /// - Returns: The resolved value.
    /// - Throws: `ConfigError.typeMismatch` if the stored value is not a `Value`.
    public func get<Value>(_ key: ConfigKey<Value>) throws -> Value {
        lock.lock()
        let stored = envValues[_environment]?[key.name] ?? globalValues[key.name]
        lock.unlock()
        guard let stored else { return key.defaultValue }
        guard let value = stored as? Value else {
            throw ConfigError.typeMismatch(
                key: key.name,
                expected: String(describing: Value.self),
                actual: String(describing: type(of: stored))
            )
        }
        return value
    }

    /// Sets a global value for a key (applies to all environments unless overridden).
    /// - Parameters:
    ///   - key: The configuration key.
    ///   - value: The value to set.
    public func set<V>(_ key: ConfigKey<V>, value: V) {
        lock.lock()
        globalValues[key.name] = value
        lock.unlock()
    }

    /// Sets a value for a key that applies only in the specified environment.
    /// - Parameters:
    ///   - key: The configuration key.
    ///   - value: The value to set.
    ///   - environment: The environment this value applies to.
    public func set<V>(_ key: ConfigKey<V>, value: V, for environment: SyzygyEnvironment) {
        lock.lock()
        envValues[environment, default: [:]][key.name] = value
        lock.unlock()
    }

    /// Switches the active environment.
    /// - Parameter env: The environment to switch to.
    public func switchEnvironment(to env: SyzygyEnvironment) {
        lock.lock()
        _environment = env
        lock.unlock()
    }
}
