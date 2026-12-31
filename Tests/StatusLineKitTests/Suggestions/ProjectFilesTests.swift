import Foundation
import Testing

@testable import StatusLineKit

struct ProjectFilesTests {
    private let temporary: TemporaryFolder

    init() throws {
        temporary = try TemporaryFolder()
    }

    private var root: String { temporary.url.path }

    private func add(_ paths: String...) throws {
        for path in paths { try temporary.write("", to: path) }
    }

    @Test(
        "A project file marks the folder it lies in, and no other",
        arguments: ["Package.swift", "App.xcodeproj", "package.json", "Shop.sln", "Makefile", ".hg"])
    func marks(name: String) throws {
        #expect(!ProjectFiles.mark(root))
        try add("inner/" + name)
        #expect(!ProjectFiles.mark(root))
        #expect(ProjectFiles.mark(root + "/inner"))
        #expect(ProjectFiles.isCode(in: root))
    }

    @Test(
        "Code is found not far below the folder, and so is a description at its top",
        arguments: ["main.py", "Tools/Clean.SH", "a/b/page.vue", "README.md", "CLAUDE.md", "index.html"])
    func code(path: String) throws {
        try add("notes.txt", "photos/1.heic", path)
        #expect(ProjectFiles.isCode(in: root))
    }

    @Test(
        "Other files are none, nor is code that is hidden or far below",
        arguments: ["Bank.pdf", "a/b/c/main.py", ".hidden/main.py", "notes/README.md", "saved/page.html", "swift"])
    func noCode(path: String) throws {
        try add("notes.txt", "photos/1.heic", path)
        #expect(!ProjectFiles.isCode(in: root))
    }

    @Test("Projects are found deeper than code, because people sort them into folders")
    func projectsInFolders() throws {
        try add("practice/2026/december/solved/App/App.xcodeproj")
        #expect(ProjectFiles.isCode(in: root))
        #expect(!ProjectFiles.isCode(in: root, projectDepth: 5))
    }

    @Test("Code among many other files does not make the folder a project")
    func limit() throws {
        try add("a/1.heic", "a/2.heic", "a/3.heic", "a/b/main.py")
        #expect(ProjectFiles.isCode(in: root, limit: 6))
        #expect(!ProjectFiles.isCode(in: root, limit: 4))
    }

    @Test func aFolderThatIsNotThereHasNothing() {
        #expect(!ProjectFiles.mark("/nowhere"))
        #expect(!ProjectFiles.isCode(in: "/nowhere"))
    }

    @Test("A link does not lead out of the folder")
    func links() throws {
        let other = try TemporaryFolder()
        try Data().write(to: other.url.appending(path: "main.py"))
        try FileManager.default.createSymbolicLink(
            at: temporary.url.appending(path: "link"), withDestinationURL: other.url)
        #expect(!ProjectFiles.isCode(in: root))
    }
}
