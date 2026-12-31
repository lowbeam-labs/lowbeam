import Foundation
import Testing

@testable import StatusLineKit

struct CodebaseTests {
    private let temporary: TemporaryFolder

    /// In git: a main folder with a folder in it, two linked working trees (the second one says where the main folder
    /// is relative to itself), a submodule, a symbolic link to the main folder, and a folder that somebody has pointed
    /// at the main one, which does not know of it. Without git: an app with a package
    /// of its own, a folder of several projects, one with scripts, and one with letters.
    init() throws {
        temporary = try TemporaryFolder()
        try folder("main/.git/worktrees/fix")
        try folder("main/Sources/App")
        try temporary.write("gitdir: \(temporary.url.path)/main/.git/worktrees/fix\n", to: "trees/fix/.git")
        try temporary.write("gitdir: ../../main/.git/worktrees/try\n", to: "trees/try/.git")
        try temporary.write("\(temporary.url.path)/trees/fix/.git\n", to: "main/.git/worktrees/fix/gitdir")
        try temporary.write("../../../../trees/try/.git\n", to: "main/.git/worktrees/try/gitdir")
        try temporary.write("gitdir: ../main/.git/worktrees/fix\n", to: "strange/.git")
        try temporary.write("gitdir: ../../.git/modules/kit\n", to: "main/Vendor/kit/.git")
        try FileManager.default.createSymbolicLink(
            at: temporary.url.appending(path: "link"), withDestinationURL: temporary.url.appending(path: "main"))
        try folder("app/App.xcodeproj")
        try temporary.write("", to: "app/App/Main.swift")
        try temporary.write("", to: "app/Kit/Package.swift")
        try temporary.write("", to: "app/Kit/Sources/Kit.swift")
        try temporary.write("{}", to: "several/web/package.json")
        try temporary.write("", to: "several/web/src/page.ts")
        try temporary.write("", to: "several/server/go.mod")
        try temporary.write("", to: "scripts/daily/report.py")
        try temporary.write("", to: "letters/2026/Bank.pdf")
    }

    private func folder(_ path: String) throws {
        try FileManager.default.createDirectory(
            at: temporary.url.appending(path: path), withIntermediateDirectories: true)
    }

    private func path(_ path: String) -> String { temporary.url.appending(path: path).path }

    /// The folder of the project, as a path below the temporary one.
    private func root(of directory: String, startedIn start: String? = nil, home: String? = nil) -> String? {
        let codebase = Codebase(around: path(directory), startedIn: start.map(path), home: home.map(path))
        let base = temporary.url.resolvingSymlinksInPath().path + "/"
        return codebase.map { $0.root.replacing(base, with: "") }
    }

    @Test(
        "In git it is the repository around a directory, for a linked working tree its main folder",
        arguments: ["main", "main/Sources/App", "main/Sources/", "link", "link/Sources", "trees/fix", "trees/try"])
    func repository(path: String) {
        #expect(root(of: path) == "main")
        #expect(root(of: path, startedIn: "scripts") == "main")
    }

    @Test("A submodule is one of its own, and so is a folder that only says that it belongs to another repository")
    func others() {
        #expect(root(of: "main/Vendor/kit") == "main/Vendor/kit")
        #expect(root(of: "strange") == "strange")
    }

    @Test(
        "Without git it is the folder with the project file that the session was started in, wherever in that it is",
        arguments: zip(["app", "app/App", "app/Kit/Sources", "app/Kit"], ["app", "app", "app", "app/Kit"]))
    func projectFile(directory: String, start: String) {
        #expect(root(of: directory, startedIn: start) == start)
    }

    @Test(
        "What lies above the folder that somebody has opened, or beside it, is not theirs to read",
        arguments: zip(["app/App", "app/Kit/Sources", "app/Kit/Sources"], ["app/App", "app/App", "app/Kit/Sources"]))
    func above(directory: String, start: String) {
        #expect(root(of: directory, startedIn: start) == start)
        #expect(Codebase(around: path(directory), startedIn: path(start), home: nil)?.isMarked == false)
    }

    @Test(
        "In a folder of several projects it is the one the session is in, and in none of them all of them",
        arguments: zip(
            ["several/web/src", "several/server", "several"], ["several/web", "several/server", "several"]))
    func severalProjects(directory: String, expected: String) {
        #expect(root(of: directory, startedIn: "several") == expected)
    }

    @Test func aPackageInAnAppIsPartOfTheAppInSuchAFolderToo() {
        #expect(root(of: "app/Kit/Sources", startedIn: "") == "app")
    }

    @Test("Without any mark it is the folder the session was started in, if there is code in it")
    func unmarked() {
        #expect(root(of: "scripts/daily", startedIn: "scripts") == "scripts")
        #expect(Codebase(around: path("scripts"), home: nil)?.hasCode == true)
        #expect(Codebase(around: path("letters/2026"), startedIn: path("letters"), home: nil)?.hasCode == false)
        #expect(Codebase(around: path("app"), home: nil)?.isMarked == true)
    }

    @Test("A session that has gone somewhere else still works on what it was started for")
    func elsewhere() {
        #expect(root(of: "letters", startedIn: "app") == "app")
        #expect(root(of: "letters", startedIn: "main/Sources") == "main")
        #expect(root(of: "app/Kit", startedIn: "scripts") == "app/Kit")
        #expect(root(of: "app/Kit/Sources", startedIn: "scripts") == "scripts")
        #expect(root(of: "several/web/src", startedIn: "app") == "app")
        #expect(root(of: "letters", startedIn: "scripts") == "scripts")
    }

    @Test(
        "The folder it finds is the one that it finds from there",
        arguments: ["app/App", "several", "scripts", "link/Sources"])
    func isStable(directory: String) throws {
        let codebase = try #require(Codebase(around: path(directory), home: nil))
        #expect(Codebase(around: codebase.root, home: nil) == codebase)
    }

    @Test("Folders that hold all kinds of things are none, whatever lies in them, but projects in them are")
    func generalFolders() throws {
        try temporary.write("{}", to: "home/package.json")
        try temporary.write("", to: "home/Downloads/script.py")
        try temporary.write("", to: "home/Downloads/tool/Package.swift")
        try temporary.write("", to: "home/tools/run.sh")
        #expect(root(of: "home", home: "home") == nil)
        #expect(root(of: "home/Downloads", home: "home") == nil)
        #expect(root(of: "home/Downloads/tool", startedIn: "home/Downloads", home: "home") == "home/Downloads/tool")
        #expect(root(of: "home/tools", startedIn: "home/tools", home: "home") == "home/tools")
        #expect(root(of: "home/tools", startedIn: "home", home: "home") == nil)
    }

    @Test(
        "A home folder that is kept in git is none either, and what lies in it goes by its own files",
        arguments: ["main", "link"])
    func homeInGit(home: String) {
        #expect(root(of: "main", home: home) == nil)
        #expect(root(of: "main/Sources", home: home) == "main/Sources")
        #expect(root(of: "main/Vendor/kit", home: home) == "main/Vendor/kit")
        #expect(root(of: "main/Sources", home: home + "/Sources/App") == nil)
    }

    @Test("A hidden folder has settings and keys in it, so it has to be marked")
    func hiddenFolders() throws {
        try temporary.write("", to: "a/.config/tool/run.sh")
        #expect(root(of: "a/.config/tool") == nil)
        try temporary.write("", to: "a/.config/tool/Makefile")
        #expect(root(of: "a/.config/tool") == "a/.config/tool")
    }

    @Test("Where there is no folder, there is none")
    func noFolder() {
        #expect(Codebase(around: "/", home: nil) == nil)
        #expect(Codebase(around: "", home: nil) == nil)
        #expect(Codebase(around: "", startedIn: path("app"), home: nil)?.root.hasSuffix("/app") == true)
    }
}
