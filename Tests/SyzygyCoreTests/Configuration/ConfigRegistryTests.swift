import Testing
import SyzygyFoundation
@testable import SyzygyCore

// NOTE: Environment switched from Core's former `.development` to Foundation's
// `.debug`. Foundation's SyzygyEnvironment cases are: .debug / .staging / .production.

@Suite("Configuration Tests")
struct ConfigRegistryTests {

    @Test func returnsDefaultValue() throws {
        let key = ConfigKey(name: "timeout", defaultValue: 30)
        let registry = ConfigRegistry(environment: .production)
        #expect(try registry.get(key) == 30)
    }

    @Test func globalValueOverridesDefault() throws {
        let key = ConfigKey(name: "timeout", defaultValue: 30)
        let registry = ConfigRegistry()
        registry.set(key, value: 60)
        #expect(try registry.get(key) == 60)
    }

    @Test func envValueOverridesGlobal() throws {
        let key = ConfigKey(name: "api_url", defaultValue: "default")
        let registry = ConfigRegistry(environment: .staging)
        registry.set(key, value: "global-url")
        registry.set(key, value: "staging-url", for: .staging)
        #expect(try registry.get(key) == "staging-url")
    }

    @Test func switchEnvironmentChangesResolution() throws {
        let key = ConfigKey(name: "debug", defaultValue: false)
        let registry = ConfigRegistry(environment: .production)
        registry.set(key, value: true, for: .debug)
        #expect(try registry.get(key) == false)
        registry.switchEnvironment(to: .debug)
        #expect(try registry.get(key) == true)
        #expect(registry.environment == .debug)
    }

    @Test func typeMismatchThrows() {
        let registry = ConfigRegistry()
        registry.set(ConfigKey(name: "timeout", defaultValue: "text"), value: "thirty")
        #expect(throws: ConfigError.typeMismatch(key: "timeout", expected: "Int", actual: "String")) {
            _ = try registry.get(ConfigKey(name: "timeout", defaultValue: 30))
        }
    }

    @Test func nilDefaultAcceptsAnyType() throws {
        let key = ConfigKey<(any Sendable)?>(name: "extra", defaultValue: nil)
        let registry = ConfigRegistry()
        #expect(try registry.get(key) == nil)
        registry.set(key, value: 5)
        #expect(try registry.get(key) as? Int == 5)
        registry.set(key, value: "five")
        #expect(try registry.get(key) as? String == "five")
    }

    @Test func optionalKeyAcceptsAValueAfterANilDefault() throws {
        let key = ConfigKey<String?>(name: "token", defaultValue: nil)
        let registry = ConfigRegistry()
        #expect(try registry.get(key) == nil)
        registry.set(key, value: "abc")
        #expect(try registry.get(key) == "abc")
    }

    @Test func defaultEnvironmentIsProduction() {
        #expect(ConfigRegistry().environment == .production)
    }
}
