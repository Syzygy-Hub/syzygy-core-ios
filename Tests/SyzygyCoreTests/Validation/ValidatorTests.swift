import Testing
@testable import SyzygyCore

@Suite("Validation Tests")
struct ValidatorTests {

    @Test func requiredValidator() {
        let validator = RequiredValidator()
        #expect(validator.validate("hello") == .valid)
        #expect(validator.validate("") != .valid)
        #expect(validator.validate("   ") != .valid)
    }

    @Test func minAndMaxLength() {
        let min = MinLengthValidator(3)
        #expect(min.validate("ab") != .valid)
        #expect(min.validate("abc") == .valid)

        let max = MaxLengthValidator(5)
        #expect(max.validate("hello") == .valid)
        #expect(max.validate("toolong") != .valid)
    }

    @Test func emailValidator() {
        let validator = EmailValidator()
        #expect(validator.validate("user@example.com") == .valid)
        #expect(validator.validate("noat") != .valid)
        #expect(validator.validate("@example.com") != .valid)
        #expect(validator.validate("user@.com") != .valid)
    }

    @Test func pipelineShortCircuit() {
        let pipeline = ValidationPipeline<String>(
            validators: [RequiredValidator(), MinLengthValidator(5)],
            mode: .shortCircuit
        )
        // Empty triggers required first; result carries a single-message list.
        if case .invalid(let msgs) = pipeline.validate("") {
            #expect(msgs == ["Value is required"])
        } else {
            Issue.record("Expected invalid")
        }
    }

    @Test func pipelineCollectAllBothPass() {
        // MinLength(2) + MaxLength(10): "hello" (5 chars) passes both.
        let pipeline = ValidationPipeline<String>(
            validators: [MinLengthValidator(2), MaxLengthValidator(10)],
            mode: .collectAll
        )
        #expect(pipeline.validate("hello") == .valid)
    }

    @Test func pipelineCollectAllSecondFails() {
        // MinLength(2) + MaxLength(4): "hello" (5 chars) passes min, fails max → 1 error.
        let pipeline = ValidationPipeline<String>(
            validators: [MinLengthValidator(2), MaxLengthValidator(4)],
            mode: .collectAll
        )
        if case .invalid(let msgs) = pipeline.validate("hello") {
            #expect(msgs.count == 1)
        } else {
            Issue.record("Expected 1 invalid message")
        }
    }

    @Test func pipelineCollectAllBothFail() {
        // MinLength(10) + MaxLength(100): "hello" (5 chars) fails min, passes max — wait, MaxLength(100)
        // passes for "hello". So use MinLength(10) + MaxLength(3) to get 2 failures:
        // "hello" (5) fails both — length 5 < 10 and 5 > 3.
        let pipeline = ValidationPipeline<String>(
            validators: [MinLengthValidator(10), MaxLengthValidator(3)],
            mode: .collectAll
        )
        if case .invalid(let msgs) = pipeline.validate("hello") {
            #expect(msgs.count == 2)
        } else {
            Issue.record("Expected 2 invalid messages")
        }
    }

    @Test(arguments: ["user@example.com", "a.b+c@sub.example.co", "a@b.c", "a..b@example.com"])
    func emailAccepts(value: String) {
        #expect(EmailValidator().validate(value) == .valid)
    }

    @Test(arguments: [
        "a b@example.com", "a@@example.com", "a@example", "a@example.com ", "a@example.com\n", "a@.com", "a@b."
    ])
    func emailRejects(value: String) {
        #expect(EmailValidator().validate(value) != .valid)
    }

    @Test func emailLengthLimitIs254() {
        let local = String(repeating: "a", count: 249)
        #expect(EmailValidator().validate("\(local)@b.co") == .valid)
        #expect(EmailValidator().validate("a\(local)@b.co") != .valid)
    }

    @Test(arguments: [".a@example.com", "a.@example.com", "a..b@example.com", "a@example..com"])
    func onlyStrictModeRejectsMisplacedDots(value: String) {
        #expect(EmailValidator().validate(value) == .valid)
        #expect(EmailValidator(strict: true, message: "bad").validate(value) == .invalid(messages: ["bad"]))
    }

    @Test func strictModeLimitsTheLocalPartTo64() {
        let strict = EmailValidator(strict: true)
        let local = String(repeating: "a", count: 64)
        #expect(strict.validate("\(local)@example.com") == .valid)
        #expect(strict.validate("a\(local)@example.com") != .valid)
        #expect(EmailValidator().validate("a\(local)@example.com") == .valid)
    }

    @Test func strictModeKeepsTheDefaultRules() {
        let strict = EmailValidator(strict: true)
        #expect(strict.validate("user@example.com") == .valid)
        #expect(strict.validate("a b@example.com") != .valid)
        #expect(strict.validate("a@\(String(repeating: "b", count: 250)).com") != .valid)
    }

    @Test func regexMustMatchTheWholeValue() {
        let digits = RegexValidator(pattern: "[0-9]+")
        #expect(digits.validate("123") == .valid)
        #expect(digits.validate("a123") != .valid)
        #expect(digits.validate("123a") != .valid)
        #expect(digits.validate("123\n") != .valid)
        #expect(RegexValidator(pattern: "a|ab").validate("ab") == .valid)
    }

    @Test(arguments: ["(", "[", "a)(?:b"])
    func invalidPatternIsAnInvalidResult(pattern: String) {
        let validator = RegexValidator(pattern: pattern, message: "bad")
        #expect(validator.validate("ab") == .invalid(messages: ["bad"]))
    }

    @Test func lengthsCountCodePoints() {
        let flag = "\u{1F1EE}\u{1F1F3}" // one grapheme, two code points
        #expect(MinLengthValidator(2).validate(flag) == .valid)
        #expect(MaxLengthValidator(1).validate(flag) != .valid)
    }
}
