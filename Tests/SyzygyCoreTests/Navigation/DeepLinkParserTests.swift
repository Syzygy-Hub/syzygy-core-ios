import Testing
@testable import SyzygyCore

private struct LinkRoute: Route {
    let path: String
    let parameters: [String: String]
}

@Suite("Deep Link Tests")
struct DeepLinkParserTests {

    private func parser(_ pattern: String, ignoredHosts: [String] = []) -> DeepLinkParser {
        var parser = DeepLinkParser(ignoredHosts: ignoredHosts)
        parser.register(pattern: pattern) { LinkRoute(path: pattern, parameters: $0) }
        return parser
    }

    @Test(arguments: [
        ("myapp://user/42", "42"),
        ("https://ex.com/user/42?ref=x#a", "42"),
        ("HTTP://ex.com:8080/user/42", "42"),
        ("/user/42?ref=x", "42"),
        ("/user/42?next=https://ex.com/a", "42"),
        ("/user/42#top", "42"),
        ("/user/42/", "42"),
        ("user/42", "42"),
        ("/user/a%20b", "a b"),
        ("/user/a%2Fb", "a/b")
    ])
    func matches(url: String, id: String) {
        #expect(parser("/user/:id").parse(url)?.parameters == ["id": id])
    }

    @Test(arguments: ["/other", "/user", "/user/42/extra", "myapp://host/user/42", "https://user/42", ""])
    func doesNotMatch(url: String) {
        #expect(parser("/user/:id").parse(url) == nil)
    }

    @Test func customSchemeAuthorityIsTheFirstSegment() {
        #expect(parser("/host/user/:id").parse("myapp://host/user/42")?.parameters == ["id": "42"])
    }

    @Test func ignoredHostsAreDropped() {
        let parser = parser("/user/:id", ignoredHosts: ["host"])
        #expect(parser.parse("myapp://host/user/42")?.parameters == ["id": "42"])
        #expect(parser.parse("myapp://HOST/user/42")?.parameters == ["id": "42"])
        #expect(parser.parse("myapp://other/user/42") == nil)
    }
}
