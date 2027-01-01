import Foundation

/// What a company has set for Claude Code on its Macs. It counts more than anything of the user:
/// https://code.claude.com/docs/en/managed-settings#how-claude-code-combines-managed-sources
struct CompanySettings {
    /// Why Claude Code shows none of the user's status lines.
    enum Ban: String {
        /// Only the company can set one.
        case onlyTheirs = "allowManagedHooksOnly"
        /// All of them are turned off.
        case off = "disableAllHooks"
        /// The company has set one.
        case theirs = "statusLine"
    }

    static let pluginsOnly = "strictPluginOnlyCustomization"
    /// They say how the others count, and nothing else.
    private static let controls: Set = ["managedSourcesBehavior", "wslInheritsWindowsSettings"]

    /// Where Claude Code keeps what it has got from a server.
    var claudeFolder: URL
    /// Where macOS keeps what the profiles of a company set, for the whole Mac and, in a folder with their name, for a
    /// user.
    var profiles = URL(filePath: "/Library/Managed Preferences", directoryHint: .isDirectory)
    var user = NSUserName()
    /// Where the files of a company are.
    var folder = URL(filePath: "/Library/Application Support/ClaudeCode", directoryHint: .isDirectory)

    /// Nil when it shows the one that the user has set.
    var ban: Ban? {
        let settings = inForce
        if settings.contains(where: { Self.isOn($0[Ban.off.rawValue]) }) { return .off }
        if settings.contains(where: { Self.isOn($0[Ban.onlyTheirs.rawValue]) }) { return .onlyTheirs }
        return settings.contains { $0[Ban.theirs.rawValue] is [String: Any] } ? .theirs : nil
    }

    /// Whether Claude Code knows no skills of the user.
    var bansSkills: Bool {
        inForce.contains { settings in
            let value = settings[Self.pluginsOnly]
            return Self.isOn(value) || (value as? [String])?.contains("skills") == true
        }
    }

    /// Claude Code also takes the word for it.
    private static func isOn(_ value: Any?) -> Bool {
        value as? Bool == true || (value as? String)?.lowercased() == "true"
    }

    /// The sources that count, the first one most. That is only the first which says anything, unless it says that they
    /// all do.
    private var inForce: [[String: Any]] {
        let server = object(in: claudeFolder.appending(path: "remote-settings.json"))
        let name = "com.anthropic.claudecode.plist"
        let profile = [profiles.appending(path: name), profiles.appending(path: "\(user)/\(name)")]
            .compactMap { NSDictionary(contentsOf: $0) as? [String: Any] }
        let parts = try? FileManager.default.contentsOfDirectory(
            at: folder.appending(path: "managed-settings.d"), includingPropertiesForKeys: nil,
            options: .skipsHiddenFiles)
        let files =
            [folder.appending(path: "managed-settings.json")]
            + (parts ?? []).filter { $0.pathExtension == "json" }.sorted { $0.path < $1.path }
        // Within one source, what comes later counts more.
        let sources = [[server].compactMap(\.self), profile, files.compactMap(object)]
            .map { $0.reduce(into: [String: Any]()) { all, part in all.merge(part) { $1 } } }
            .filter { !Set($0.keys).subtracting(Self.controls).isEmpty }
        return sources.first?["managedSourcesBehavior"] as? String == "merge" ? sources : Array(sources.prefix(1))
    }

    private func object(in file: URL) -> [String: Any]? {
        Data(ofFile: file).flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] }
    }
}
