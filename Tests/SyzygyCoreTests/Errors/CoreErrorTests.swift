import Testing
import Foundation
import SyzygyFoundation
@testable import SyzygyCore

private func check(_ error: any Error, code: String, message: String) {
    let syzygy = error as? any SyzygyError
    #expect(syzygy?.code.rawValue == code)
    #expect(syzygy?.message == message)
    #expect(syzygy?.severity == .error)
    #expect(syzygy?.isRetryable == false)
    #expect(syzygy?.underlyingError == nil)
    // As in 3.5.0: the system's default description, not `message`.
    #expect(error.localizedDescription.contains("SyzygyCore."))
}

private struct Missing: Sendable {}
private struct Loop: Sendable {}

@Suite("Error Tests")
struct CoreErrorTests {

    @Test func unregisteredType() async {
        let error = await #expect(throws: ContainerError.self) {
            _ = try await Container().resolve(Missing.self)
        }
        #expect(error == .notRegistered("Missing"))
        if let error { check(error, code: "not_registered", message: "Nothing is registered for Missing.") }
    }

    @Test func circularDependency() async {
        let container = Container()
        await container.register(Loop.self) { try await $0.resolve(Loop.self) }
        let error = await #expect(throws: ContainerError.self) {
            _ = try await container.resolve(Loop.self)
        }
        #expect(error == .circularDependency("Loop"))
        if let error {
            check(error, code: "circular_dependency", message: "Circular dependency while resolving Loop.")
        }
    }

    @Test func resolveAfterDisposeIsStillNotRegistered() async {
        let container = Container()
        await container.register(Missing.self) { _ in Missing() }
        await container.dispose()
        await #expect(throws: ContainerError.notRegistered("Missing")) {
            _ = try await container.resolve(Missing.self)
        }
    }

    @Test func configurationTypeMismatch() {
        let config = ConfigRegistry()
        config.set(ConfigKey(name: "limit", defaultValue: "ten"), value: "ten")
        let error = #expect(throws: ConfigError.self) {
            try config.get(ConfigKey(name: "limit", defaultValue: 10))
        }
        #expect(error == .typeMismatch(key: "limit", expected: "Int", actual: "String"))
        if let error { check(error, code: "type_mismatch", message: "Key limit holds String, not Int.") }
    }

    @Test func featureFlagTypeMismatch() {
        let flags = InMemoryFeatureFlagProvider()
        flags.setValue("yes", for: FeatureFlag(key: "beta", defaultValue: ""))
        let error = #expect(throws: FeatureFlagError.self) {
            try flags.value(for: FeatureFlag(key: "beta", defaultValue: false))
        }
        #expect(error == .typeMismatch(key: "beta", expected: "Bool", actual: "String"))
        if let error { check(error, code: "type_mismatch", message: "Flag beta holds String, not Bool.") }
    }
}
