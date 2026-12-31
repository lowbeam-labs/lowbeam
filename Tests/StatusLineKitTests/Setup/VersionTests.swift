import Testing

@testable import StatusLineKit

struct VersionTests {
    @Test(
        "Versions are compared number by number",
        arguments: [
            ("2.1.336", true), ("2.1.1000", true), ("2.2.0", true), ("2.1.336-beta.1", true), ("2.1.99", false),
            ("2.1", false), ("1.9.999", false), ("claude", false),
        ])
    func order(version: String, expected: Bool) {
        #expect(Version.isAtLeast("2.1.336", version) == expected)
    }
}
