import Foundation

/// The folders that hold all kinds of things, such as the home folder or Downloads. None of them is a project, whatever
/// lies in it: a suggestion would mean reading everything else there. A project in one of them is one.
struct GeneralFolders {
    var home: String?

    /// The names of the folders that macOS makes in every home folder.
    private static let inHome: Set = [
        "applications", "desktop", "documents", "downloads", "library", "movies", "music", "pictures", "public",
    ]
    /// What lies directly in one of these is general, too: other home folders, disks, and the folders of the system.
    private static let parents: Set = ["/", "/private", "/users", "/volumes"]

    func contains(_ folder: String) -> Bool {
        // The file system of a Mac does not tell upper from lower case, so a path can be written in either.
        let folder = folder.lowercased()
        let parent = Self.parent(of: folder)
        if folder == "/" || Self.parents.contains(parent) { return true }
        guard let home = home?.lowercased() else { return false }
        if home == folder || home.hasPrefix(folder + "/") { return true }
        if parent == home {
            let name = folder.dropFirst(home.count + 1)
            return name.hasPrefix(".") || Self.inHome.contains(String(name))
        }
        // Two levels of the library are apps and cloud drives.
        let library = home + "/library"
        return parent == library || Self.parent(of: parent) == library
    }

    private static func parent(of path: String) -> String {
        URL(filePath: path).deletingLastPathComponent().path
    }
}
