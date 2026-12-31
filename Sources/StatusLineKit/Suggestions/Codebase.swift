import Foundation

/// The project that a session works on.
struct Codebase: Equatable {
    /// Its folder, without symbolic links. In git it is the main working tree, also when the session is in a linked
    /// one.
    var root: String
    /// Whether git or a project file says that it is one. Otherwise only the files in it can tell.
    var isMarked = true
}

extension Codebase {
    /// The project around a directory, for a session that was started in `start`. Nil where that is anybody's guess.
    init?(around directory: String, startedIn start: String? = nil, home: String?) {
        let directory = Self.resolved(directory)
        guard let start = start.flatMap(Self.resolved) ?? directory else { return nil }
        let general = GeneralFolders(home: home.flatMap(Self.resolved))

        // The session can be somewhere else than where it was started.
        for place in directory == start ? [start] : [directory ?? start, start] {
            if let root = Self.repository(around: place, general)
                ?? Self.marked(around: place, startedIn: start, general)
            {
                self.init(root: root)
                return
            }
        }
        // Without any mark it is the folder that somebody has started Claude in, unless it is hidden: such a folder has
        // settings and keys in it.
        guard !general.contains(start), !start.contains("/.") else { return nil }
        self.init(root: start, isMarked: false)
    }

    /// Whether there is anything to suggest something for.
    var hasCode: Bool { isMarked || ProjectFiles.isCode(in: root) }

    /// The top of the main working tree around a directory. Nil outside git, and where that is a folder of all kinds of
    /// things.
    static func repository(around directory: String, home: String?) -> String? {
        repository(around: directory, GeneralFolders(home: home.flatMap(resolved)))
    }

    private static func repository(around directory: String, _ general: GeneralFolders) -> String? {
        guard let tree = WorkingTree(around: directory), !general.contains(tree.folder.path) else { return nil }
        return tree.mainFolder.path
    }

    /// The folder with the project file: the one that the session was started in or, when that holds several projects,
    /// the one in it that the session has gone to. Nobody has opened what lies above that, or beside it.
    private static func marked(around directory: String, startedIn start: String, _ general: GeneralFolders) -> String?
    {
        let folders = WorkingTree.folders(from: URL(filePath: directory)).map(\.path)
        // A project can have others in it, such as packages of its own.
        return folders.prefix((folders.firstIndex(of: start) ?? 0) + 1).last {
            !general.contains($0) && ProjectFiles.mark($0)
        }
    }

    /// Nil for a directory without a path: that is what a program sees of its own when it was deleted.
    private static func resolved(_ path: String) -> String? {
        path.hasPrefix("/") ? WorkingTree.resolved(path).path : nil
    }
}
