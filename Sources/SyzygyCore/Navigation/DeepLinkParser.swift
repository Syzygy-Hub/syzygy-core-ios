// MARK: - Deep links
// Deep link URL parsing against `/path/:param` patterns.

import Foundation

/// Parses deep link URLs into routes using registered patterns.
///
/// - Custom schemes: the authority is the first path segment, so `myapp://host/user/42`
///   matches `/host/user/:id`. Hosts listed in `ignoredHosts` are dropped.
/// - `http` and `https`: the host is always dropped.
/// - The query, the fragment and empty segments (such as a trailing slash) are ignored.
/// - Each segment is percent-decoded after the path is split.
public struct DeepLinkParser: Sendable {
    private var patterns: [(segments: [String], factory: @Sendable ([String: String]) -> any Route)] = []
    private let ignoredHosts: Set<String>

    /// Creates a new deep link parser.
    /// - Parameter ignoredHosts: Custom-scheme hosts that are not part of the path (case-insensitive).
    public init(ignoredHosts: [String] = []) {
        self.ignoredHosts = Set(ignoredHosts.map { $0.lowercased() })
    }

    /// Registers a URL pattern with parameter placeholders (`:paramName`).
    /// Patterns are tried in registration order.
    /// - Parameters:
    ///   - pattern: A path pattern like `/users/:id/profile`.
    ///   - routeFactory: A closure that builds a `Route` from extracted parameters.
    public mutating func register(pattern: String, routeFactory: @escaping @Sendable ([String: String]) -> any Route) {
        let segments = pattern.split(separator: "/").map(String.init)
        patterns.append((segments: segments, factory: routeFactory))
    }

    /// Parses a URL string against registered patterns.
    /// - Parameter url: The URL string to parse.
    /// - Returns: A matching `Route` with extracted parameters, or `nil` if no pattern matches.
    public func parse(_ url: String) -> (any Route)? {
        let urlSegments = pathSegments(of: url)
        for entry in patterns {
            if let params = match(urlSegments: urlSegments, patternSegments: entry.segments) {
                return entry.factory(params)
            }
        }
        return nil
    }

    private func pathSegments(of url: String) -> [String] {
        // The query and fragment go first: they may themselves contain "://".
        var path = url.prefix { $0 != "?" && $0 != "#" }
        var authority: Substring?
        var scheme = ""
        if let separator = path.range(of: "://"), isScheme(path[..<separator.lowerBound]) {
            scheme = path[..<separator.lowerBound].lowercased()
            let rest = path[separator.upperBound...]
            let end = rest.firstIndex(of: "/") ?? rest.endIndex
            authority = rest[..<end]
            path = rest[end...]
        }

        var segments = path.split(separator: "/")
        if let authority, !authority.isEmpty, scheme != "http", scheme != "https",
           !ignoredHosts.contains(authority.lowercased()) {
            segments.insert(authority, at: 0)
        }
        return segments.map { $0.removingPercentEncoding ?? String($0) }
    }

    private func isScheme(_ text: Substring) -> Bool {
        guard let first = text.first, first.isLetter else { return false }
        return text.allSatisfy { $0.isLetter || $0.isNumber || "+-.".contains($0) }
    }

    private func match(urlSegments: [String], patternSegments: [String]) -> [String: String]? {
        guard urlSegments.count == patternSegments.count else { return nil }
        var params: [String: String] = [:]
        for (url, pattern) in zip(urlSegments, patternSegments) {
            if pattern.hasPrefix(":") {
                params[String(pattern.dropFirst())] = url
            } else if url != pattern {
                return nil
            }
        }
        return params
    }
}
