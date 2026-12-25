import Testing
import Foundation
@testable import SyzygyCore

#if canImport(UIKit)
import UIKit
#endif

@Suite("App Lifecycle Tests")
struct AppLifecycleTests {

    final class SpyObserver: AppLifecycleObserver {
        var states: [AppLifecycleState] = []
        func lifecycleDidChange(to state: AppLifecycleState) {
            states.append(state)
        }
    }

    @Test func initialStateIsActiveUnlessGiven() {
        #expect(AppLifecycleTracker().currentState == .active)
        #expect(AppLifecycleTracker(initialState: .background).currentState == .background)
    }

    @Test func settingTheSameStateDoesNotNotify() {
        let tracker = AppLifecycleTracker()
        let spy = SpyObserver()
        tracker.addObserver(spy)
        tracker.transition(to: .active)
        #expect(spy.states.isEmpty)
        #expect(tracker.lastTransitionAt == nil)
        tracker.transition(to: .background)
        tracker.transition(to: .background)
        #expect(spy.states == [.background])
    }

    @Test func transitionNotifiesObserver() {
        let tracker = AppLifecycleTracker()
        let spy = SpyObserver()
        tracker.addObserver(spy)
        tracker.transition(to: .inactive)
        tracker.transition(to: .background)
        #expect(spy.states == [.inactive, .background])
        #expect(tracker.currentState == .background)
    }

    @Test func removeObserverStopsNotifications() {
        let tracker = AppLifecycleTracker()
        let spy = SpyObserver()
        tracker.addObserver(spy)
        tracker.transition(to: .inactive)
        tracker.removeObserver(spy)
        tracker.transition(to: .terminated)
        #expect(spy.states == [.inactive])
    }

    @Test func weakObserverCleanup() {
        let tracker = AppLifecycleTracker()
        do {
            let spy = SpyObserver()
            tracker.addObserver(spy)
            tracker.transition(to: .inactive)
            #expect(spy.states == [.inactive])
        }
        // spy is deallocated; transition should not crash
        tracker.transition(to: .background)
        #expect(tracker.currentState == .background)
    }

    // MARK: - FIX 10: iOS lifecycle timestamps

    @Test func lastTransitionAtIsNilBeforeAnyTransition() {
        let tracker = AppLifecycleTracker()
        #expect(tracker.lastTransitionAt == nil)
    }

    @Test func lastTransitionAtIsSetAfterTransition() {
        let tracker = AppLifecycleTracker()
        tracker.transition(to: .background)
        #expect(tracker.lastTransitionAt != nil)
    }

    // MARK: - ITEM 4: fromNotificationCenter factory

#if canImport(UIKit) && !os(watchOS)
    @MainActor @Test func fromNotificationCenterSeedsAndWiresNotifications() {
        let center = NotificationCenter()
        let tracker = AppLifecycleTracker.fromNotificationCenter(center)
        center.post(name: UIApplication.didEnterBackgroundNotification, object: nil)
        #expect(tracker.currentState == .background)
        center.post(name: UIApplication.didBecomeActiveNotification, object: nil)
        #expect(tracker.currentState == .active)
    }

    @MainActor @Test func mapsTheApplicationState() {
        #expect(AppLifecycleTracker.lifecycleState(for: .active) == .active)
        #expect(AppLifecycleTracker.lifecycleState(for: .inactive) == .inactive)
        #expect(AppLifecycleTracker.lifecycleState(for: .background) == .background)
    }
#endif
}
