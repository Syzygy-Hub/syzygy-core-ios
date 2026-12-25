import Testing
import Foundation
@testable import SyzygyCore

private final class Service: Sendable {}
private struct FirstModule { struct Item: Sendable { let origin = "first" } }
private struct SecondModule { struct Item: Sendable { let origin = "second" } }
private struct Owner: Sendable { let marker: String }
private struct FactoryError: Error {}

@Suite("DI Lifetime Tests")
struct ContainerLifetimeTests {

    @Test func scopedIsOnePerResolvingContainer() async throws {
        let parent = Container()
        await parent.register(Service.self, lifetime: .scoped) { _ in Service() }
        let first = await parent.createChildContainer()
        let second = await parent.createChildContainer()

        let inParent = try await parent.resolve(Service.self)
        let inFirst = try await first.resolve(Service.self)
        let inSecond = try await second.resolve(Service.self)

        #expect(inParent !== inFirst)
        #expect(inFirst !== inSecond)
        #expect(try await first.resolve(Service.self) === inFirst)
        #expect(try await parent.resolve(Service.self) === inParent)
    }

    @Test func singletonIsResolvedWithTheRegisteringContainer() async throws {
        let parent = Container()
        await parent.register(String.self) { _ in "parent" }
        await parent.register(Owner.self, lifetime: .singleton) { container in
            Owner(marker: try await container.resolve(String.self))
        }
        let child = await parent.createChildContainer()
        await child.register(String.self) { _ in "child" }

        #expect(try await child.resolve(Owner.self).marker == "parent")
    }

    @Test func transientIsNewEachTime() async throws {
        let container = Container()
        await container.register(Service.self) { _ in Service() }
        let first = try await container.resolve(Service.self)
        let second = try await container.resolve(Service.self)
        #expect(first !== second)
    }

    @Test func reregisteringReplacesAndDropsTheCachedInstance() async throws {
        let parent = Container()
        await parent.register(Int.self, lifetime: .singleton) { _ in 1 }
        await parent.register(String.self, lifetime: .scoped) { _ in "old" }
        let child = await parent.createChildContainer()
        #expect(try await child.resolve(Int.self) == 1)
        #expect(try await child.resolve(String.self) == "old")

        await parent.register(Int.self, lifetime: .singleton) { _ in 2 }
        await parent.register(String.self, lifetime: .scoped) { _ in "new" }

        #expect(try await child.resolve(Int.self) == 2)
        #expect(try await child.resolve(String.self) == "new")
    }

    @Test func disposeDropsInstancesAndRegistrations() async throws {
        let container = Container()
        await container.register(Service.self, lifetime: .singleton) { _ in Service() }
        weak var instance: Service?
        instance = try await container.resolve(Service.self)
        #expect(instance != nil)

        await container.dispose()

        await #expect(throws: ContainerError.notRegistered("Service")) {
            _ = try await container.resolve(Service.self)
        }
        #expect(instance == nil)
    }

    @Test func typesWithTheSameNameDoNotCollide() async throws {
        let container = Container()
        await container.register(FirstModule.Item.self) { _ in FirstModule.Item() }
        await container.register(SecondModule.Item.self) { _ in SecondModule.Item() }
        #expect(try await container.resolve(FirstModule.Item.self).origin == "first")
        #expect(try await container.resolve(SecondModule.Item.self).origin == "second")
    }

    @Test func factoryErrorDoesNotLeaveAHangingEntry() async throws {
        let container = Container()
        let attempts = Box(0)
        await container.register(Int.self, lifetime: .singleton) { _ in
            attempts.mutate { $0 += 1 }
            if attempts.value == 1 { throw FactoryError() }
            return attempts.value
        }
        await #expect(throws: FactoryError.self) { _ = try await container.resolve(Int.self) }
        #expect(try await container.resolve(Int.self) == 2)
    }
}
