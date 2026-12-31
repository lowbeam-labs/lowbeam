import Foundation

/// On a Mac without Apple's developer tools, /usr/bin/git only stands in for the real one: each time that somebody
/// calls it, macOS opens a window and asks whether to install them.
enum GitProgram {
    /// Where the real one can be then: `man xcode-select`.
    private static let tools = [
        "/var/db/xcode_select_link", "/Applications/Xcode.app", "/Library/Developer/CommandLineTools",
    ]

    /// Whether somebody can call it. `has` says whether there is something at a path.
    static func isThere(
        environment: [String: String] = ProcessInfo.processInfo.environment,
        has: (String) -> Bool = FileManager.default.fileExists(atPath:)
    ) -> Bool {
        let folders = (environment["PATH"] ?? "").split(separator: ":")
        guard let first = folders.map({ "\($0)/git" }).first(where: has) else { return false }
        return first != "/usr/bin/git" || environment["DEVELOPER_DIR"].map(has) ?? tools.contains(where: has)
    }
}
