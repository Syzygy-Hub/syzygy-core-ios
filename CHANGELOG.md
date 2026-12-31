# Changelog

All notable changes to this project will be documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/),
and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [Unreleased]

## [3.5.7] - 2026-12-31

### Added
- `ContainerError`, `ConfigError` and `FeatureFlagError` conform to Foundation's `SyzygyError`
- `Logger(timeProvider:)`, `DefaultScheduler(timeProvider:)`, `Debouncer(delay:timeProvider:)` and `Throttler(interval:timeProvider:)`
- `Logger` is a Foundation `TimestampingLogger`, so `debug`, `info` and the other shorthands use its clock

### Changed
- Requires Foundation 3.5.7.

## [3.5.0] - 2026-12-25

### Added
- `SyzygyCoreVersion.current`
- `Container.dispose()`, `StateStore.dispose()`, `Debouncer.cancel()`
- `EventBus(onHandlerError:)`; handlers may be `async` and may throw
- `DeepLinkParser(ignoredHosts:)`
- `AppLifecycleTracker(initialState:)`
- `ConfigError` and `FeatureFlagError`

### Changed
- Requires Foundation 3.5.0
- Deep links: a custom-scheme authority is the first path segment, `http`/`https` hosts are dropped, and each segment is percent-decoded
- `ConfigRegistry.get(_:)` and `FeatureFlagProvider.value(for:)` throw on a type mismatch
- A scoped type registered in a parent now gets one instance per child container
- A singleton's factory receives the container that registered it
- `EventBus` delivers each subscriber's events one at a time, in publish order
- `AppLifecycleTracker` starts `.active` (not `.inactive`) and ignores transitions to the current state
- `AppLifecycleTracker.fromNotificationCenter(_:)` is `@MainActor`, reads the initial state from `UIApplication`, and is unavailable in app extensions
- `EmailValidator` rejects whitespace and addresses over 254 code points, also without `strict`
- `RegexValidator` must match the whole value; an invalid pattern gives an invalid result
- `MinLengthValidator` and `MaxLengthValidator` count Unicode code points
- Validators conform to Foundation's `ValidationRule`
- `Logger` stamps entries that have no timestamp

### Fixed
- Concurrent resolves of a singleton failed with a false `circularDependency`
- Types with the same name in different modules or scopes shared one registration
- A `RouteGuard` that read the router deadlocked
- A `StateStore` observer could end on a stale state
- The event bus could deliver out of order, or after `cancel()`
- A lifecycle observer was notified when the state had not changed
- Diagnostics were written with `print` outside the console destination

### Migration from 3.0.0
- Add `try` to `ConfigRegistry.get(_:)` and `FeatureFlagProvider.value(for:)`; mark custom providers' `value(for:)` as `throws` if they can fail
- Replace `FieldValidator` with `ValidationRule` (from `SyzygyFoundation`). `validate(_:)` no longer accepts other types, so the "Type mismatch" result is gone
- `RegexValidator` patterns that relied on a partial match need `.*` around them
- Call `fromNotificationCenter()` on the main actor (`await` it from other contexts)
- Deep links: patterns for `http`/`https` URLs must no longer include the host; for custom schemes include it or pass it in `ignoredHosts`
- A scoped instance is no longer shared between a parent and its children; use `.singleton` for that

---

## [3.0.0] - 2026-10-05

### Changed
- CI migrated from inline workflow to Syzygy-Hub reusable workflow (`ios-ci.yml`)
- Foundation dependency constraint updated to `>=3.0.0`

### Fixed
- Logger verbose TODO comments re-tagged to `TODO(Foundation-future)`
- DeepLinkParser scheme URL handling fixed
- SIGSEGV toolchain fix applied to test target

---

## [1.2.0] - 2026-09-18

### Changed
- `LogLevel` now re-exported from Foundation — local duplicate removed
- `CoreLogLevel` renamed from `_CoreLogLevel` (underscore prefix removed per SwiftLint type_name rule)
- `Container`: extracted helpers to reduce cyclomatic complexity
- Multiple files: line_length fixes, trailing_comma fix, identifier_name fixes (`i` → `attempt`, `index`)
- Foundation dependency updated to 1.2.0

## [1.1.0] - 2026-09-11

### Fixed

- FIX 2: StateStore.observe() TOCTOU race — continuation is now registered inside the lock before the current state is yielded, preventing missed dispatches concurrent with a new observe() call
- FIX 3: Router thread safety — added NSLock protection to all mutations of stack and guards arrays; removed @unchecked Sendable; added Sendable constraint to RouteGuard protocol
- FIX 7: LogDestination.write() extended to carry timestamp and Error — new signature write(level:message:metadata:timestamp:error:) with defaults nil; ConsoleLogDestination outputs timestamp and error; Logger bridge forwards entry.timestamp and entry.error
- FIX 8: Added test coverage for log(LogEntry) Foundation path — all 5 LogLevel mappings, metadata forwarding, timestamp forwarding
- FIX 9: Injected clock into Throttler — new clock parameter enables deterministic testing; added post-cooldown execution test
- FIX 13: DeepLinkParser strips query strings and fragments before pattern matching
- FIX 15: RegexValidator now calls preconditionFailure on invalid pattern instead of silently returning invalid
- FIX 16: Scoped DI lifetime isolation documented in Container.swift; added tests for independent child scopes and parent-scope caching
- FIX 19: ValidationPipeline.collectAll tests fixed — replaced mutually-exclusive constraints with valid MinLength+MaxLength combinations covering 0, 1, and 2 errors
- FIX 20: EmailValidator doc comment added stating heuristic limitations
- FIX 21: Box<T> test helper deduplicated into Tests/SyzygyCoreTests/TestSupport/Box.swift
- FIX 22: Silent as? casts in InMemoryFeatureFlagProvider and ConfigRegistry replaced with guard-let + diagnostic message on type mismatch

## [1.0.0] - 2026-09-05

### Added

- DI container with singleton, transient, and scoped lifetimes
- Reactive state stores with reducers and selectors
- Typed event bus with scoped subscriptions and async dispatch
- Logger with log levels, formatters, and pluggable destinations
- Feature flag provider with evaluation rules, local overrides, and A/B variants
- Navigation router with deep link parsing and route guards
- Composable validation pipeline with built-in rules
- Configuration registry with environment-based switching
- App lifecycle tracker with lifecycle-aware scoping
- Scheduling utilities — debounce, throttle, delayed execution, cancellable timers

[Unreleased]: https://github.com/Syzygy-Hub/syzygy-core-ios/compare/3.5.7...HEAD
[3.5.7]: https://github.com/Syzygy-Hub/syzygy-core-ios/compare/3.5.0...3.5.7
[3.5.0]: https://github.com/Syzygy-Hub/syzygy-core-ios/compare/3.0.0...3.5.0
[3.0.0]: https://github.com/Syzygy-Hub/syzygy-core-ios/compare/1.2.0...3.0.0
[1.2.0]: https://github.com/Syzygy-Hub/syzygy-core-ios/compare/1.1.0...1.2.0
[1.1.0]: https://github.com/Syzygy-Hub/syzygy-core-ios/compare/1.0.0...1.1.0
[1.0.0]: https://github.com/Syzygy-Hub/syzygy-core-ios/releases/tag/1.0.0
