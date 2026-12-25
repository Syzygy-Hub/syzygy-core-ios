import Testing
import Foundation
@testable import SyzygyCore

private final class Service: Sendable {}
private struct Left: Sendable {}
private struct Right: Sendable {}

@available(iOS 13.0, macOS 10.15, tvOS 13.0, watchOS 6.0, *)
private func pause() async throws {
    try await Task.sleep(nanoseconds: 20_000_000)
}

@available(iOS 13.0, macOS 10.15, tvOS 13.0, watchOS 6.0, *)
private func failsWithContainerError<T: Sendable>(_ type: T.Type, in container: Container) async -> Bool {
    do {
        _ = try await container.resolve(type)
        return false
    } catch {
        return error is ContainerError
    }
}

@Suite("DI Concurrency Tests")
struct ContainerConcurrencyTests {

    @Test(arguments: [Lifetime.singleton, Lifetime.scoped])
    func concurrentResolvesShareOneCreation(lifetime: Lifetime) async throws {
        let container = Container()
        let creations = Box(0)
        await container.register(Service.self, lifetime: lifetime) { _ in
            creations.mutate { $0 += 1 }
            try await pause()
            return Service()
        }
        let instances = try await withThrowingTaskGroup(of: Service.self) { group in
            for _ in 0..<50 { group.addTask { try await container.resolve(Service.self) } }
            var all: [Service] = []
            for try await instance in group { all.append(instance) }
            return all
        }
        #expect(creations.value == 1)
        #expect(Set(instances.map(ObjectIdentifier.init)).count == 1)
    }

    @Test func dependencySharedByParallelBranchesIsNotACycle() async throws {
        let container = Container()
        await container.register(Int.self, lifetime: .singleton) { _ in
            try await pause()
            return 1
        }
        await container.register(String.self) { context in
            async let first = context.resolve(Int.self)
            async let second = context.resolve(Int.self)
            return "\(try await first)\(try await second)"
        }
        #expect(try await container.resolve(String.self) == "11")
    }

    @Test(.timeLimit(.minutes(1)), arguments: [Lifetime.singleton, Lifetime.scoped, Lifetime.transient])
    func realCycleErrors(lifetime: Lifetime) async {
        let container = Container()
        await container.register(Left.self, lifetime: lifetime) { context in
            _ = try await context.resolve(Right.self)
            return Left()
        }
        await container.register(Right.self, lifetime: lifetime) { context in
            _ = try await context.resolve(Left.self)
            return Right()
        }
        await #expect(throws: ContainerError.circularDependency("Left")) {
            _ = try await container.resolve(Left.self)
        }
    }

    @Test(.timeLimit(.minutes(1))) func cycleEnteredFromBothEndsAtOnceErrorsInsteadOfHanging() async {
        for _ in 0..<10 {
            let container = Container()
            await container.register(Left.self, lifetime: .singleton) { context in
                try await pause()
                _ = try await context.resolve(Right.self)
                return Left()
            }
            await container.register(Right.self, lifetime: .singleton) { context in
                try await pause()
                _ = try await context.resolve(Left.self)
                return Right()
            }
            async let left = failsWithContainerError(Left.self, in: container)
            async let right = failsWithContainerError(Right.self, in: container)
            let failed = await (left, right)
            #expect(failed == (true, true))
        }
    }

    @Test func cancelledCreatorDoesNotPoisonWaiters() async throws {
        let container = Container()
        let started = Box(false)
        let release = Box(false)
        await container.register(Int.self, lifetime: .singleton) { _ in
            started.mutate { $0 = true }
            _ = await eventually { release.value }
            try Task.checkCancellation()
            return 7
        }
        let creator = Task { try await container.resolve(Int.self) }
        #expect(await eventually { started.value })
        let waiter = Task { try await container.resolve(Int.self) }
        creator.cancel()
        release.mutate { $0 = true }
        #expect(try await waiter.value == 7)
        #expect(try await container.resolve(Int.self) == 7)
    }

    @Test func reregisteringDuringCreationDoesNotCacheTheOldInstance() async throws {
        let container = Container()
        let started = Box(false)
        let release = Box(false)
        await container.register(Int.self, lifetime: .singleton) { _ in
            started.mutate { $0 = true }
            _ = await eventually { release.value }
            return 1
        }
        let old = Task { try await container.resolve(Int.self) }
        #expect(await eventually { started.value })
        await container.register(Int.self, lifetime: .singleton) { _ in 2 }
        release.mutate { $0 = true }
        #expect(try await old.value == 1)
        #expect(try await container.resolve(Int.self) == 2)
    }

    @Test func workStartedByAFactoryMayResolveItsTypeLater() async throws {
        let container = Container()
        let created = Box(false)
        let later = Box<Int?>(nil)
        await container.register(Int.self, lifetime: .singleton) { context in
            _ = Task {
                _ = await eventually { created.value }
                let value = try await context.resolve(Int.self)
                later.mutate { $0 = value }
            }
            return 5
        }
        _ = try await container.resolve(Int.self)
        created.mutate { $0 = true }
        #expect(await eventually { later.value == 5 })
    }
}
