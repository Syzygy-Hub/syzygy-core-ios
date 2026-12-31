import Testing
@testable import SyzygyCore

private struct AnyRoute: Route {
    let path: String
    let parameters: [String: String]
}

@Suite("Deep Link Timing Tests")
struct DeepLinkTimingTests {

    private static let length = 100_000

    private func parse(_ url: String) -> (any Route)? {
        var parser = DeepLinkParser()
        for pattern in ["/user/:id", "/:id"] {
            parser.register(pattern: pattern) { AnyRoute(path: pattern, parameters: $0) }
        }
        var route: (any Route)?
        let elapsed = ContinuousClock().measure { route = parser.parse(url) }
        #expect(elapsed < .seconds(1))
        return route
    }

    private func long(_ unit: String) -> String {
        "myapp://" + String(repeating: unit, count: Self.length / unit.count) + "\n"
    }

    @Test func longAuthority() {
        #expect(parse(long("a"))?.parameters["id"]?.count == Self.length + 1)
    }

    /// Only the line break is left as a segment.
    @Test func manySlashes() {
        #expect(parse(long("/"))?.parameters == ["id": "\n"])
    }

    @Test(arguments: ["?", "#"])
    func manyQueryAndFragmentMarks(mark: String) {
        #expect(parse(long(mark)) == nil)
    }

    @Test(arguments: ["a/", "a?", "a#", "%20", "://", "a://"])
    func repeatedPieces(unit: String) {
        _ = parse(long(unit))
    }
}
