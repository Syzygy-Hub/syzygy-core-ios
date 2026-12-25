// MARK: - Validation
// Composable validators on Foundation's `ValidationRule`, rule chaining, form-level validation pipeline, built-in rules.

import Foundation
import SyzygyFoundation

// ValidationResult is provided by SyzygyFoundation:
//   public enum ValidationResult: Equatable, Sendable {
//       case valid
//       case invalid(messages: [String])
//   }

/// Validation mode controlling how a pipeline reports errors.
public enum ValidationMode: Sendable {
    /// Stop at the first failure.
    case shortCircuit
    /// Collect all failures.
    case collectAll
}

/// Validates that a string is non-empty after trimming whitespace and newlines.
public struct RequiredValidator: ValidationRule {
    private let message: String
    /// Creates a required validator with a custom message.
    public init(message: String = "Value is required") { self.message = message }
    public func validate(_ value: String) -> ValidationResult {
        value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            ? .invalid(messages: [message])
            : .valid
    }
}

/// Validates that a string has at least a number of Unicode code points.
public struct MinLengthValidator: ValidationRule {
    private let min: Int
    private let message: String
    /// Creates a min-length validator.
    public init(_ min: Int, message: String? = nil) {
        self.min = min
        self.message = message ?? "Must be at least \(min) characters"
    }
    public func validate(_ value: String) -> ValidationResult {
        value.unicodeScalars.count >= min ? .valid : .invalid(messages: [message])
    }
}

/// Validates that a string has at most a number of Unicode code points.
public struct MaxLengthValidator: ValidationRule {
    private let max: Int
    private let message: String
    /// Creates a max-length validator.
    public init(_ max: Int, message: String? = nil) {
        self.max = max
        self.message = message ?? "Must be at most \(max) characters"
    }
    public func validate(_ value: String) -> ValidationResult {
        value.unicodeScalars.count <= max ? .valid : .invalid(messages: [message])
    }
}

/// Validates that a string looks like an email address: `local@domain.tld` without
/// whitespace, at most 254 code points. Not a full RFC 5321 check.
///
/// With `strict`, the local part (before `@`) must also have at most 64 code points and must
/// not start or end with a dot, and the address must not contain consecutive dots.
public struct EmailValidator: ValidationRule {
    private let format: RegexValidator
    private let strict: Bool
    private let message: String
    /// Creates an email validator.
    /// - Parameters:
    ///   - strict: Whether to apply the extra local part and dot rules (default: `false`).
    ///   - message: The error message returned on failure.
    public init(strict: Bool = false, message: String = "Invalid email address") {
        self.strict = strict
        self.message = message
        self.format = RegexValidator(pattern: #"[^\s@]+@[^\s@]+\.[^\s@]+"#, message: message)
    }
    public func validate(_ value: String) -> ValidationResult {
        // The length is checked first, which also bounds the matching time.
        guard value.unicodeScalars.count <= 254 else { return .invalid(messages: [message]) }
        let result = format.validate(value)
        guard strict, result == .valid else { return result }
        return passesStrictRules(value) ? .valid : .invalid(messages: [message])
    }

    private func passesStrictRules(_ value: String) -> Bool {
        let local = value.prefix { $0 != "@" }
        return local.unicodeScalars.count <= 64
            && !local.hasPrefix(".")
            && !local.hasSuffix(".")
            && !value.contains("..")
    }
}

/// Validates that a whole string matches a regular expression.
/// An invalid pattern makes every value invalid.
///
/// Matching time depends on the pattern: avoid nested quantifiers on untrusted input.
public struct RegexValidator: ValidationRule {
    private let regex: NSRegularExpression?
    private let message: String
    /// Creates a regex validator.
    public init(pattern: String, message: String = "Invalid format") {
        // Compiled alone first, so that wrapping cannot make a broken pattern valid.
        if (try? NSRegularExpression(pattern: pattern)) != nil {
            self.regex = try? NSRegularExpression(pattern: "\\A(?:\(pattern))\\z")
        } else {
            self.regex = nil
        }
        self.message = message
    }
    public func validate(_ value: String) -> ValidationResult {
        let range = NSRange(value.startIndex..., in: value)
        return regex?.firstMatch(in: value, range: range) != nil
            ? .valid
            : .invalid(messages: [message])
    }
}

/// Chains multiple validators into a pipeline with configurable error collection mode.
public struct ValidationPipeline<Value>: ValidationRule {
    private let validators: [any ValidationRule<Value>]
    private let mode: ValidationMode

    /// Creates a validation pipeline.
    /// - Parameters:
    ///   - validators: The ordered list of validators to apply.
    ///   - mode: How to handle multiple failures (default: `.shortCircuit`).
    public init(validators: [any ValidationRule<Value>], mode: ValidationMode = .shortCircuit) {
        self.validators = validators
        self.mode = mode
    }

    /// Runs all validators against the value according to the configured mode.
    ///
    /// - **shortCircuit**: returns the first `invalid` result as-is (its `messages` array intact).
    /// - **collectAll**: accumulates every failure message across all validators into a
    ///   single `invalid(messages:)` with the full list.
    public func validate(_ value: Value) -> ValidationResult {
        var accumulated: [String] = []
        for validator in validators {
            let result = validator.validate(value)
            if case .invalid(let msgs) = result {
                if mode == .shortCircuit {
                    return .invalid(messages: msgs)
                }
                accumulated.append(contentsOf: msgs)
            }
        }
        return accumulated.isEmpty ? .valid : .invalid(messages: accumulated)
    }
}
