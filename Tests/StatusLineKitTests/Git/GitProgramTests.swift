import Testing

@testable import StatusLineKit

struct GitProgramTests {
    private func isThere(_ path: String?, _ files: Set<String>, developerFolder: String? = nil) -> Bool {
        var environment: [String: String] = [:]
        environment["PATH"] = path
        environment["DEVELOPER_DIR"] = developerFolder
        return GitProgram.isThere(environment: environment, has: files.contains)
    }

    @Test(
        "The stand-in of macOS counts only where the tools are that it stands for",
        arguments: ["/var/db/xcode_select_link", "/Applications/Xcode.app", "/Library/Developer/CommandLineTools"])
    func standIn(tools: String) {
        let path = "/usr/local/bin:/usr/bin:/bin"
        #expect(!isThere(path, ["/usr/bin/git"]))
        #expect(isThere(path, ["/usr/bin/git", tools]))
        #expect(isThere(path, ["/usr/bin/git", "/xcode"], developerFolder: "/xcode"))
        // Whoever names a folder that is gone has none, whatever else is there.
        #expect(!isThere(path, ["/usr/bin/git", tools], developerFolder: "/gone"))
    }

    @Test("Any other git is a real one, if it is found first")
    func others() {
        #expect(isThere("/opt/homebrew/bin:/usr/bin", ["/opt/homebrew/bin/git", "/usr/bin/git"]))
        #expect(!isThere("/usr/bin:/opt/homebrew/bin", ["/opt/homebrew/bin/git", "/usr/bin/git"]))
        #expect(!isThere("/usr/bin:/bin", []))
        #expect(!isThere(nil, ["/usr/bin/git", "/Applications/Xcode.app"]))
    }

    @Test("There is one here, where these tests are built")
    func here() {
        #expect(GitProgram.isThere())
    }
}
