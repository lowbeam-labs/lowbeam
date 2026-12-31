import Foundation

/// Where this program and those that it starts look for others.
package enum SearchPath {
    /// A folder in there can be written as seen from the current one, and an empty name means the current one itself.
    /// With that, a project decides what `git` or `claude` is, because they are started in its folder. So only the
    /// others count.
    package static func leaveOutRelativeFolders() {
        guard let path = ProcessInfo.processInfo.environment["PATH"] else { return }
        setenv("PATH", absolute(path), 1)
    }

    static func absolute(_ path: String) -> String {
        let folders = path.split(separator: ":").filter { $0.hasPrefix("/") }
        return folders.isEmpty ? "/usr/bin:/bin" : folders.joined(separator: ":")
    }
}
