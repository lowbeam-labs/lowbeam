import Testing

@testable import StatusLineKit

struct GeneralFoldersTests {
    private let folders = GeneralFolders(home: "/Users/you")

    @Test(
        "Hold all kinds of things",
        arguments: [
            "/", "/opt", "/tmp", "/private/tmp", "/Volumes/Disk", "/Users", "/Users/other", "/Users/Shared",
            "/Users/you",
            "/Users/you/Downloads", "/users/YOU/downloads", "/Users/you/Documents", "/Users/you/Desktop",
            "/Users/you/Library/Caches", "/Users/you/Library/Mobile Documents/com~apple~CloudDocs",
            "/Users/you/Library/CloudStorage/Dropbox", "/Users/you/.ssh", "/Users/you/.config",
        ])
    func general(folder: String) {
        #expect(folders.contains(folder))
    }

    @Test(
        "Can be a project",
        arguments: [
            "/Users/you/app", "/Users/you/downloads-app", "/Users/you/Downloads/app", "/Users/you/Documents/work/app",
            "/Users/you/.config/tool", "/Users/you/Library/CloudStorage/Dropbox/app", "/Volumes/Disk/app", "/tmp/app",
            "/opt/app", "/Users/youngster/Downloads/app",
        ])
    func other(folder: String) {
        #expect(!folders.contains(folder))
    }

    @Test func withoutAHomeFolderTheOthersStillCount() {
        #expect(GeneralFolders(home: nil).contains("/Users/you"))
        #expect(!GeneralFolders(home: nil).contains("/Users/you/Downloads"))
    }
}
