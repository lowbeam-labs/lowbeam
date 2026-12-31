import Foundation

/// The files in which Claude Code keeps settings: `~/.claude` has one of them, and `.claude` in the folder of a project
/// two. https://code.claude.com/docs/en/settings#where-to-put-your-settings
enum SettingsFiles {
    /// The one that is for everybody.
    static func shared(in folder: URL) -> JSONObject? { object(in: folder.appending(path: "settings.json")) }

    /// The one in a project that is for this user alone.
    static func personal(in folder: URL) -> JSONObject? { object(in: folder.appending(path: "settings.local.json")) }

    /// Both, the one that counts more at the end.
    static func all(in folder: URL) -> [JSONObject] { [shared(in: folder), personal(in: folder)].compactMap(\.self) }

    /// Those that count for a session which was started in a folder, the one that counts most at the end. `user` is the
    /// one of the user: https://code.claude.com/docs/en/settings#settings-precedence
    static func inForce(over user: JSONObject?, startedIn start: String?, home: String?) -> [JSONObject] {
        var all = [user].compactMap(\.self)
        guard let start else { return all }
        all += self.all(in: folder(of: start))
        // In git, the personal ones are kept at the top of the main tree.
        let root = Codebase.repository(around: start, home: home)
        if let personal = root.flatMap({ personal(in: folder(of: $0)) }) { all.append(personal) }
        return all
    }

    /// Where a project keeps them.
    static func folder(of project: String) -> URL {
        URL(filePath: project, directoryHint: .isDirectory).appending(path: ".claude", directoryHint: .isDirectory)
    }

    static func object(in file: URL) -> JSONObject? { Data(ofFile: file).flatMap(JSONObject.init) }
}
