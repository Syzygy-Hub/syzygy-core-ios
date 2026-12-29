[![iOS](https://img.shields.io/badge/iOS-Swift-7F77DD?style=flat)](https://developer.apple.com/ios/) [![Swift](https://img.shields.io/badge/Swift-6.0-1D9E75?logo=swift&logoColor=white&style=flat)](https://swift.org) [![CI](https://img.shields.io/github/actions/workflow/status/Syzygy-Hub/syzygy-core-ios/ci.yml?label=ci&style=flat)](https://github.com/Syzygy-Hub/syzygy-core-ios/actions/workflows/ci.yml) [![Version](https://img.shields.io/badge/version-3.5.7-D85A30?style=flat)](https://github.com/Syzygy-Hub/syzygy-core-ios/releases) [![License](https://img.shields.io/badge/License-MIT-green?style=flat)](LICENSE)

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="https://raw.githubusercontent.com/Syzygy-Hub/.github/main/brand/assets/banners/syzygy-banner-dark-1200.png">
  <img src="https://raw.githubusercontent.com/Syzygy-Hub/.github/main/brand/assets/banners/syzygy-banner-light-1200.png" alt="Syzygy" width="600">
</picture>

# syzygy-core-ios

Core infrastructure modules for the Syzygy iOS ecosystem — dependency injection, state management, event bus, logging, feature flags, navigation, validation, configuration, app lifecycle, and scheduling.

## About

syzygy-core-ios is the infrastructure layer for Syzygy iOS apps: dependency injection, state, events, logging, feature flags, navigation, validation, configuration, lifecycle tracking and scheduling. It builds on Foundation's contracts and depends on no other Syzygy layer. Use the modules you need; each one is plain in-memory code that you can construct and test on its own.

### Ecosystem

Part of the Syzygy cross-platform mobile ecosystem. See the [ecosystem architecture](https://github.com/Syzygy-Hub/.github/blob/main/engineering/architecture/syzygy-ecosystem.md).

## Platforms

| Platform | Min Version | Package Manager | Status |
|---|---|---|---|
| iOS | 17.0+ (macOS 14.0+) | SPM | ✅ Supported |

## Requirements

- iOS 17.0+ / macOS 14.0+
- Swift 6.0+
- Xcode 16.0+

### Dependencies

| Package | Version | Purpose |
|---|---|---|
| [syzygy-foundation-ios](https://github.com/Syzygy-Hub/syzygy-foundation-ios) | 3.5.0+ | Foundation contracts, primitives, and shared types |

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

## Architecture

**Module structure:**

- `SyzygyCore` — one library target; a folder per module

**Depends on:** syzygy-foundation-ios

**Used by:** apps, such as syzygy-base-ios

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

### Errors

`ContainerError`, `ConfigError` and `FeatureFlagError` are Foundation `SyzygyError`s, with a `code` (`type_mismatch`, `not_registered` or `circular_dependency`), `message` and `severity`.

### Clock

`Logger(timeProvider:)`, `DefaultScheduler(timeProvider:)`, `Debouncer(delay:timeProvider:)` and
`Throttler(interval:timeProvider:)` take a Foundation `TimeProvider`, for tests and demos; without one they use the
system clock. With your clock, moving it forward runs what is due within about 10 ms; a `Throttler` also runs when the
clock has moved back. `Logger`'s `debug`, `info` and other shorthands stamp entries from its clock.

### After dispose

Use after `dispose()` is as in 3.5.0: a disposed `Container` has no registrations of its own, so `resolve` throws
`ContainerError.notRegistered` unless a parent has the type; a disposed `StateStore` ignores actions, keeps
`currentState` readable, and `observe()` emits it and finishes.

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

## Platform Notes

- `Container`, `EventBus`, `StateStore`, `Router`, `Logger`, `ConfigRegistry`, `InMemoryFeatureFlagProvider`,
`AppLifecycleTracker`, `Debouncer`, and `Throttler` may be used from any thread or task. `DeepLinkParser` is a value type: register its patterns before sharing it.
- The scheduling and event APIs work with Swift concurrency; `StateStore.observe()` returns an `AsyncStream`
- `AppLifecycleTracker.fromNotificationCenter()` is available where UIKit is (see Logging and lifecycle)

## Contributing

Contributions are welcome. Please follow the [Syzygy engineering standards](https://github.com/Syzygy-Hub/.github/tree/main/engineering/standards) when submitting pull requests.

## Releases

Releases follow a tag-based flow:

1. Create a `release/X.X.X` branch
2. Bump the version in `syzygy.yml` and the README badge (SPM takes the version from the tag), and update `CHANGELOG.md`
3. Open a PR to `main` and wait for CI to pass
4. Merge the PR
5. Push the tag: `git tag X.X.X` and `git push origin X.X.X`
6. CI validates the tag and creates the GitHub Release.

See the [Syzygy Release Standard](https://github.com/Syzygy-Hub/.github/blob/main/engineering/standards/release-standard.md).

## License

MIT, [Ayush Kumar Sethi](https://github.com/aks5686). See [LICENSE](LICENSE).
