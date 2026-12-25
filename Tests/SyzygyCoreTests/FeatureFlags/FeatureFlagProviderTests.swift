import Testing
@testable import SyzygyCore

@Suite("Feature Flags Tests")
struct FeatureFlagProviderTests {

    @Test func defaultValueReturned() throws {
        let flag = FeatureFlag(key: "dark_mode", defaultValue: false, description: "Dark mode toggle")
        let provider = InMemoryFeatureFlagProvider()
        #expect(try provider.value(for: flag) == false)
    }

    @Test func setValueOverridesDefault() throws {
        let flag = FeatureFlag(key: "limit", defaultValue: 10)
        let provider = InMemoryFeatureFlagProvider()
        provider.setValue(25, for: flag)
        #expect(try provider.value(for: flag) == 25)
    }

    @Test func overrideTakesPrecedence() throws {
        let flag = FeatureFlag(key: "enabled", defaultValue: false)
        let provider = InMemoryFeatureFlagProvider()
        provider.setValue(false, for: flag)
        provider.setOverride(true, for: flag)
        #expect(try provider.value(for: flag) == true)
    }

    @Test func clearOverrideFallsBackToBaseValue() throws {
        let flag = FeatureFlag(key: "count", defaultValue: 0)
        let provider = InMemoryFeatureFlagProvider()
        provider.setValue(5, for: flag)
        provider.setOverride(99, for: flag)
        #expect(try provider.value(for: flag) == 99)
        provider.clearOverride(for: flag)
        #expect(try provider.value(for: flag) == 5)
    }

    @Test func protocolConformance() throws {
        let flag = FeatureFlag(key: "x", defaultValue: "default")
        let provider: any FeatureFlagProvider = InMemoryFeatureFlagProvider()
        #expect(try provider.value(for: flag) == "default")
    }

    @Test func typeMismatchThrows() {
        let provider = InMemoryFeatureFlagProvider()
        provider.setOverride("yes", for: FeatureFlag(key: "enabled", defaultValue: ""))
        #expect(throws: FeatureFlagError.typeMismatch(key: "enabled", expected: "Bool", actual: "String")) {
            _ = try provider.value(for: FeatureFlag(key: "enabled", defaultValue: false))
        }
    }

    @Test func nilDefaultAcceptsAnyType() throws {
        let flag = FeatureFlag<(any Sendable)?>(key: "variant", defaultValue: nil)
        let provider = InMemoryFeatureFlagProvider()
        #expect(try provider.value(for: flag) == nil)
        provider.setValue("b", for: flag)
        #expect(try provider.value(for: flag) as? String == "b")
    }
}
