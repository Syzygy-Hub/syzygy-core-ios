import Testing
import Foundation
@testable import SyzygyCore

private struct TestEvent: Sendable { let value: Int }
private struct OtherEvent: Sendable { let name: String }
private struct HandlerError: Error {}

@Suite("Event Bus Tests")
struct EventBusTests {

    @Test func subscriberOnlyReceivesMatchingType() async {
        let bus = EventBus()
        let numbers = Box<[Int]>([])
        let names = Box<[String]>([])
        let first = bus.subscribe(to: TestEvent.self) { event in numbers.mutate { $0.append(event.value) } }
        let second = bus.subscribe(to: OtherEvent.self) { event in names.mutate { $0.append(event.name) } }
        bus.publish(TestEvent(value: 1))
        bus.publish(OtherEvent(name: "hello"))
        #expect(await eventually { numbers.value == [1] && names.value == ["hello"] })
        withExtendedLifetime((first, second)) {}
    }

    @Test func deliversInPublishOrder() async {
        let bus = EventBus()
        let received = Box<[Int]>([])
        let token = bus.subscribe(to: TestEvent.self) { event in received.mutate { $0.append(event.value) } }
        for value in 0..<2000 { bus.publish(TestEvent(value: value)) }
        #expect(await eventually { received.value.count == 2000 })
        #expect(received.value == Array(0..<2000))
        withExtendedLifetime(token) {}
    }

    @Test func nothingIsDeliveredAfterCancel() async {
        let bus = EventBus()
        let received = Box<[Int]>([])
        let release = Box(false)
        let barrier = Box<[Int]>([])
        let token = bus.subscribe(to: TestEvent.self) { event in
            received.mutate { $0.append(event.value) }
            _ = await eventually { release.value }
        }
        let other = bus.subscribe(to: TestEvent.self) { event in barrier.mutate { $0.append(event.value) } }
        bus.publish(TestEvent(value: 1))
        bus.publish(TestEvent(value: 2))
        #expect(await eventually { received.value == [1] })
        token.cancel()
        release.mutate { $0 = true }
        bus.publish(TestEvent(value: 3))
        #expect(await eventually { barrier.value == [1, 2, 3] })
        try? await Task.sleep(nanoseconds: 50_000_000)
        #expect(received.value == [1])
        #expect(token.isCancelled)
        withExtendedLifetime(other) {}
    }

    @Test func cancellingTwiceDoesNotRemoveAnotherSubscriber() async {
        let bus = EventBus()
        let kept = Box(0)
        let removed = bus.subscribe(to: TestEvent.self) { _ in }
        let token = bus.subscribe(to: TestEvent.self) { _ in kept.mutate { $0 += 1 } }
        removed.cancel()
        removed.cancel()
        bus.publish(TestEvent(value: 1))
        #expect(await eventually { kept.value == 1 })
        withExtendedLifetime(token) {}
    }

    @Test func slowSubscriberDoesNotCauseDropsForOthers() async {
        let bus = EventBus()
        let fast = Box(0)
        let slow = Box(0)
        let release = Box(false)
        let first = bus.subscribe(to: TestEvent.self) { _ in
            _ = await eventually { release.value }
            slow.mutate { $0 += 1 }
        }
        let second = bus.subscribe(to: TestEvent.self) { _ in fast.mutate { $0 += 1 } }
        for value in 0..<500 { bus.publish(TestEvent(value: value)) }
        #expect(await eventually { fast.value == 500 })
        release.mutate { $0 = true }
        #expect(await eventually { slow.value == 500 })
        withExtendedLifetime((first, second)) {}
    }

    @Test func handlerErrorIsReportedAndDeliveryContinues() async {
        let failed = Box<[Int]>([])
        let bus = EventBus { error, event in
            guard error is HandlerError, let event = event as? TestEvent else { return }
            failed.mutate { $0.append(event.value) }
        }
        let received = Box<[Int]>([])
        let token = bus.subscribe(to: TestEvent.self) { event in
            if event.value == 1 { throw HandlerError() }
            received.mutate { $0.append(event.value) }
        }
        bus.publish(TestEvent(value: 1))
        bus.publish(TestEvent(value: 2))
        #expect(await eventually { received.value == [2] })
        #expect(failed.value == [1])
        withExtendedLifetime(token) {}
    }

    @Test func concurrentPublishesAreAllReceived() async {
        let bus = EventBus()
        let received = Box<Set<Int>>([])
        let token = bus.subscribe(to: TestEvent.self) { event in
            received.mutate { $0.insert(event.value) }
        }
        await withTaskGroup(of: Void.self) { group in
            for index in 0..<100 { group.addTask { bus.publish(TestEvent(value: index)) } }
        }
        #expect(await eventually { received.value.count == 100 })
        withExtendedLifetime(token) {}
    }

    @Test func releasingTheTokenCancelsTheSubscription() async {
        let bus = EventBus()
        let received = Box<[Int]>([])
        var token: SubscriptionToken? = bus.subscribe(to: TestEvent.self) { event in
            received.mutate { $0.append(event.value) }
        }
        bus.publish(TestEvent(value: 1))
        #expect(await eventually { received.value == [1] })
        #expect(token != nil)
        token = nil
        bus.publish(TestEvent(value: 2))
        try? await Task.sleep(nanoseconds: 50_000_000)
        #expect(received.value == [1])
    }
}
