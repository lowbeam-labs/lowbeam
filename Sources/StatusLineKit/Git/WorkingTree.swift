import Foundation

/// The working tree of git around a directory.
struct WorkingTree {
    /// Its top folder, without symbolic links, so that it is the same whichever way it was reached.
    let folder: URL
    /// Where git keeps what belongs to this tree alone: `.git`, or the folder that a file of that name points at, as in
    /// a linked tree or a submodule.
    let gitFolder: URL

    /// Nil when there is none, and for a directory without a path: that is what a program sees of its own when it was
    /// deleted.
    init?(around directory: String) {
        guard directory.hasPrefix("/") else { return nil }
        for folder in Self.folders(from: Self.resolved(directory)) {
            let git = folder.appending(path: ".git", directoryHint: .notDirectory)
            var isFolder: ObjCBool = false
            guard FileManager.default.fileExists(atPath: git.path, isDirectory: &isFolder) else { continue }
            self.folder = folder
            gitFolder = isFolder.boolValue ? git : Self.place(named: git, after: "gitdir: ", from: folder) ?? git
            return
        }
        return nil
    }

    /// A folder and all around it, the nearest first.
    static func folders(from folder: URL) -> some Sequence<URL> {
        sequence(first: folder) { $0.deletingLastPathComponent() }.lazy.prefix { $0.path != "/" }
    }

    /// The folder of the main tree, for a linked one: git keeps what belongs to that in <main folder>/.git/worktrees,
    /// and writes down there where the tree is. Without that, it is this one: anybody can point at the repository of
    /// somebody else.
    var mainFolder: URL {
        let path = gitFolder.path
        guard let place = path.firstRange(of: "/.git/worktrees/"),
            Self.place(named: gitFolder.appending(path: "gitdir"), from: gitFolder)?.path == folder.path + "/.git"
        else { return folder }
        return URL(filePath: String(path[..<place.lowerBound]), directoryHint: .isDirectory)
    }

    /// Without symbolic links, as the system goes there: behind one, ".." is the folder around the place that it leads
    /// to. What does not exist stays as it is written.
    static func resolved(_ path: String) -> URL {
        guard let real = realpath(path, nil) else { return URL(filePath: path).standardizedFileURL }
        defer { free(real) }
        return URL(filePath: String(cString: real)).resolvingSymlinksInPath()
    }

    /// The place that a file of git's names behind some words, seen from a folder. As git reads it, that is everything
    /// up to the end but for the line breaks there.
    private static func place(named file: URL, after words: String = "", from folder: URL) -> URL? {
        guard let text = String(ofFile: file), text.hasPrefix(words) else { return nil }
        var path = Substring(text).unicodeScalars.dropFirst(words.unicodeScalars.count)
        while let last = path.last, last == "\n" || last == "\r" { path.removeLast() }
        guard !path.isEmpty else { return nil }
        return resolved(path.first == "/" ? String(path) : folder.path + "/" + String(path))
    }
}

extension GitStatus.Head {
    /// What git's own file says, which takes no time in the largest repository. Nil outside a repository.
    init?(around directory: String) {
        guard let tree = WorkingTree(around: directory),
            let text = String(ofFile: tree.gitFolder.appending(path: "HEAD"))
        else { return nil }
        let line = text.prefix { !$0.isNewline }
        let branches = "ref: refs/heads/"
        if line.hasPrefix(branches) {
            // A repository that keeps its branches in tables has this name in the file.
            guard let name = String(line.dropFirst(branches.count)).displayable, name != ".invalid" else { return nil }
            self = .branch(name)
        } else {
            guard line.count >= 40, line.allSatisfy(\.isHexDigit) else { return nil }
            self = .detached(commit: String(line.prefix(7)))
        }
    }
}
