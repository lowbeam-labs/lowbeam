import Foundation

/// A file of the user in which this program changes something. It is whole at any time, keeps its permissions, and what
/// was in it is kept in a backup.
struct UserFile {
    private static let mostLinks = 32

    /// Where it really is, because it can be a link.
    let file: URL
    /// What was in it when somebody looked. Nil when it was not there.
    let content: Data?

    init(_ file: URL) throws {
        var place = file.resolvingSymlinksInPath()
        // A link that leads to nothing comes back as it is. Whoever took that for the file would write over the link.
        var isLink = false
        for _ in 0..<Self.mostLinks {
            guard let next = try? FileManager.default.destinationOfSymbolicLink(atPath: place.path) else { break }
            place = URL(filePath: next, relativeTo: place.deletingLastPathComponent()).absoluteURL
                .standardizedFileURL.resolvingSymlinksInPath()
            isLink = true
        }
        // Where the folder is missing as well, it is most likely somewhere that is not there at the moment.
        if isLink, !FileManager.default.fileExists(atPath: place.deletingLastPathComponent().path) {
            throw Installer.Failure.leadsNowhere(file, to: place)
        }
        self.file = place
        content = try Data(contentsIfPresent: place)
    }

    /// Throws when this program could not put this in it.
    func checkPermission(for new: Data) throws {
        guard new != content else { return }
        let isLocked = content != nil && !FileManager.default.isWritableFile(atPath: file.path)
        guard !isLocked, Self.canBeReplaced(file) else { throw Installer.Failure.isProtected(file) }
    }

    /// Whether there can be another file in the place of one, or a first one. For that, its folder matters: the next
    /// one that is there. A link that leads to nothing is in the way of every folder.
    static func canBeReplaced(_ file: URL) -> Bool {
        let files = FileManager.default
        var folder = file.deletingLastPathComponent()
        while !files.fileExists(atPath: folder.path), folder.path != "/" {
            guard (try? files.destinationOfSymbolicLink(atPath: folder.path)) == nil else { return false }
            folder.deleteLastPathComponent()
        }
        return files.isWritableFile(atPath: folder.path)
    }

    /// `backup` is where to keep what was in it, if that is worth keeping.
    func change(to new: Data, backup: URL?) throws {
        let files = FileManager.default
        if let content, let backup {
            let folder = backup.deletingLastPathComponent()
            try files.createDirectory(
                at: folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
            guard files.createFile(atPath: backup.path, contents: content, attributes: [.posixPermissions: 0o600])
            else { throw CocoaError(.fileWriteUnknown, userInfo: [NSFilePathErrorKey: backup.path]) }
        }
        guard try Data(contentsIfPresent: file) == content else { throw Installer.Failure.hasChanged(file) }
        try files.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try new.writeWhole(to: file)
        // A new one is for the user alone, as it can hold keys one day.
        if content == nil { try files.setAttributes([.posixPermissions: 0o600], ofItemAtPath: file.path) }
    }
}
