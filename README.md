[![iOS](https://img.shields.io/badge/iOS-Swift-7F77DD?style=flat)](https://developer.apple.com/ios/) [![Swift](https://img.shields.io/badge/Swift-6.0-1D9E75?logo=swift&logoColor=white&style=flat)](https://swift.org) [![CI](https://img.shields.io/github/actions/workflow/status/Syzygy-Hub/syzygy-core-ios/ci.yml?label=ci&style=flat)](https://github.com/Syzygy-Hub/syzygy-core-ios/actions/workflows/ci.yml) [![Version](https://img.shields.io/badge/version-3.5.7-D85A30?style=flat)](https://github.com/Syzygy-Hub/syzygy-core-ios/releases) [![License](https://img.shields.io/badge/License-MIT-green?style=flat)](LICENSE)

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="https://raw.githubusercontent.com/Syzygy-Hub/.github/main/brand/assets/banners/syzygy-banner-dark-1200.png">
  <img src="https://raw.githubusercontent.com/Syzygy-Hub/.github/main/brand/assets/banners/syzygy-banner-light-1200.png" alt="Syzygy" width="600">
</picture>

# syzygy-core-ios

Core infrastructure modules for the Syzygy iOS ecosystem — dependency injection, state management, event bus, logging, feature flags, navigation, validation, configuration, app lifecycle, and scheduling.

---

## Modules

| Module | Description |
|---|---|
| **DI** | Actor-based dependency injection container with singleton, transient, and scoped lifetimes, child containers, and cycle detection |
| **State** | State stores with reducers, selectors, and `AsyncStream` observation |
| **EventBus** | Typed publish/subscribe with ordered, asynchronous delivery and cancellable subscriptions |
| **Logging** | Levelled, timestamped logging routed to pluggable destinations |
| **FeatureFlags** | Typed flags with in-memory base values and overrides |
| **Navigation** | Navigation stack with route guards, and deep link URL parsing |
| **Validation** | Built-in string rules and a validation pipeline on Foundation's `ValidationRule` |
| **Configuration** | In-memory config registry with per-environment values and typed access |
| **Lifecycle** | App lifecycle state tracking and observers |
| **Scheduling** | Delayed execution, debounce, and throttle |

`Container`, `EventBus`, `StateStore`, `Router`, `Logger`, `ConfigRegistry`, `InMemoryFeatureFlagProvider`,
`AppLifecycleTracker`, `Debouncer`, and `Throttler` may be used from any thread or task.
`DeepLinkParser` is a value type: register its patterns before sharing it.

`ContainerError`, `ConfigError` and `FeatureFlagError` are Foundation `SyzygyError`s, with a `code`, `message` and `severity`.

`Logger(timeProvider:)`, `DefaultScheduler(timeProvider:)` and `Throttler(interval:timeProvider:)` take a Foundation
`TimeProvider`, for tests and demos; without one they use the system clock.

---

## Installation

Add the dependency in your `Package.swift`:

```swift
dependencies: [
    .package(url: "https://github.com/Syzygy-Hub/syzygy-core-ios", from: "3.5.7")
]
```

Then add `SyzygyCore` to your target's dependencies:

```swift
.target(
    name: "YourTarget",
    dependencies: [
        .product(name: "SyzygyCore", package: "syzygy-core-ios")
    ]
)
```

---

## Usage

### Dependency injection

```swift
import SyzygyCore

struct Greeter: Sendable {
    let greeting: String
}

func makeGreeter() async throws -> Greeter {
    let container = Container()
    await container.register(String.self) { _ in "Hello" }
    await container.register(Greeter.self, lifetime: .singleton) { container in
        Greeter(greeting: try await container.resolve(String.self))
    }
    return try await container.resolve(Greeter.self)
}
```

### State

```swift
import SyzygyCore

func countUp() async -> [Int] {
    let store = StateStore<Int, Int>(initial: 0) { state, amount in state + amount }
    let states = store.observe()
    store.dispatch(1)
    store.dispatch(2)
    store.dispose() // finishes the stream

    var seen: [Int] = []
    for await state in states { seen.append(state) }
    return seen // [0, 1, 3]
}
```

### Event bus

```swift
import SyzygyCore

struct UserSignedIn: Sendable {
    let id: String
}

final class SessionMonitor: Sendable {
    let bus = EventBus(onHandlerError: { error, event in
        // Report the error.
    })

    /// Keep the token: releasing it cancels the subscription.
    func start() -> SubscriptionToken {
        bus.subscribe(to: UserSignedIn.self) { event in
            // Handle the event.
        }
    }

    func signIn() {
        bus.publish(UserSignedIn(id: "42"))
    }
}
```

### Navigation and deep links

```swift
import SyzygyCore

struct UserRoute: Route {
    let parameters: [String: String]
    var path: String { "/user" }
}

struct SignedInGuard: RouteGuard {
    let isSignedIn: Bool
    func canNavigate(to route: any Route) -> Bool { isSignedIn }
}

func open(_ url: String) -> Bool {
    var parser = DeepLinkParser(ignoredHosts: ["app"])
    parser.register(pattern: "/user/:id") { UserRoute(parameters: $0) }

    let router = Router()
    router.addGuard(SignedInGuard(isSignedIn: true))

    // "myapp://app/user/42", "myapp://user/42" and "https://example.com/user/42" all match.
    guard let route = parser.parse(url) else { return false }
    return router.push(route)
}
```

### Validation

`EmailValidator(strict: true)` also limits the local part to 64 code points and rejects misplaced dots.

```swift
import SyzygyCore
import SyzygyFoundation

func validateUsername(_ name: String) -> ValidationResult {
    let pipeline = ValidationPipeline<String>(
        validators: [
            RequiredValidator(),
            MinLengthValidator(3),
            MaxLengthValidator(20),
            RegexValidator(pattern: "[a-z0-9_]+") // must match the whole value
        ],
        mode: .collectAll
    )
    return pipeline.validate(name)
}
```

### Configuration and feature flags

Reading a value stored under the same name with another type throws.

```swift
import SyzygyCore

func readSettings() throws -> (timeout: Int, newCheckout: Bool) {
    let timeout = ConfigKey(name: "timeout", defaultValue: 30)
    let config = ConfigRegistry() // .production
    config.set(timeout, value: 10, for: .staging)

    let newCheckout = FeatureFlag(key: "new_checkout", defaultValue: false)
    let flags = InMemoryFeatureFlagProvider()
    flags.setOverride(true, for: newCheckout)

    return (try config.get(timeout), try flags.value(for: newCheckout))
}
```

### Logging and lifecycle

```swift
import SyzygyCore

final class BackgroundLogger: AppLifecycleObserver {
    let logger = Logger()

    init() {
        logger.addDestination(ConsoleLogDestination(), minLevel: .info)
    }

    func lifecycleDidChange(to state: AppLifecycleState) {
        logger.log(.info, "Lifecycle changed", metadata: ["state": "\(state)"])
    }
}

#if canImport(UIKit)
@MainActor
func makeTracker(observer: BackgroundLogger) -> AppLifecycleTracker {
    let tracker = AppLifecycleTracker.fromNotificationCenter()
    tracker.addObserver(observer) // held weakly
    return tracker
}
#endif
```

### Scheduling

```swift
import SyzygyCore

final class SearchField: Sendable {
    private let debouncer = Debouncer(delay: .milliseconds(300))
    private let throttler = Throttler(interval: .seconds(1))

    func textChanged(search: @escaping @Sendable () -> Void) {
        debouncer.call(search) // runs once typing pauses
    }

    func buttonTapped(submit: @escaping @Sendable () -> Void) {
        throttler.call(submit) // runs now; taps in the next second are dropped
    }

    func close() {
        debouncer.cancel()
    }
}
```

---

## Requirements

- iOS 17.0+ / macOS 14.0+
- Swift 6.0+
- Xcode 16.0+

---

## Dependencies

| Package | Version | Purpose |
|---|---|---|
| [syzygy-foundation-ios](https://github.com/Syzygy-Hub/syzygy-foundation-ios) | 3.5.0+ | Foundation contracts, primitives, and shared types |

---

## Ecosystem

This repo is part of the **Syzygy** cross-platform mobile ecosystem. See the [ecosystem architecture](https://github.com/Syzygy-Hub/.github/blob/main/engineering/architecture/syzygy-ecosystem.md) for how the layers fit together.

---

## License

MIT. Copyright (c) 2026 [Ayush Kumar Sethi](https://github.com/aks5686). See [LICENSE](LICENSE).
