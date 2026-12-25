import Testing
import Foundation
import SyzygyFoundation
@testable import SyzygyCore

@Suite("Version Tests")
struct VersionTests {

    @Test func currentVersionMatchesManifest() throws {
        let manifest = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .appendingPathComponent("../../syzygy.yml")
            .standardized
        let lines = try String(contentsOf: manifest, encoding: .utf8).split(whereSeparator: \.isNewline)
        let version = lines.first { $0.hasPrefix("version:") }?
            .dropFirst("version:".count)
            .trimmingCharacters(in: .whitespaces)
        #expect(version == SyzygyCoreVersion.current.description)
    }
}
