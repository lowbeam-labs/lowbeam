import Foundation

/// What is set up in Claude Code already, by name alone. No value is read into it, because there are keys among them.
struct ClaudeSetup: Encodable, Equatable {
    /// More names than this say nothing more.
    private static let limit = 100

    var version: String?
    var plugins: [String] = []
    /// Those that are there but turned off, in all projects or in this one.
    var pluginsTurnedOff: [String] = []
    var hooks: [String] = []
    var skills: [String] = []
    var commands: [String] = []
    var agents: [String] = []
    var mcpServers: [String] = []

    init() {}

    /// Everything for all projects, and for one of them if there is one. The version is the first word of what
    /// `claude --version` prints.
    init(claudeFolder: URL, home: URL, project: String?, version: String?) {
        self.version = version?.split(separator: " ").first.map(String.init)
        let project = project.map { URL(filePath: $0, directoryHint: .isDirectory) }
        let folders = [claudeFolder] + (project.map { [$0.appending(path: ".claude")] } ?? [])

        let settings = folders.flatMap(SettingsFiles.all)
        // They are given as name@marketplace.
        let plugins = { (isOn: Bool) in
            settings.compactMap { $0.object("enabledPlugins") }.flatMap { plugins in
                plugins.keys.filter { plugins.bool($0) == isOn }.map { String($0.prefix { $0 != "@" }) }
            }
        }
        self.plugins = Self.names(plugins(true))
        pluginsTurnedOff = Self.names(plugins(false))
        hooks = Self.names(settings.compactMap { $0.object("hooks") }.flatMap(\.keys))

        skills = Self.names(
            folders.flatMap { folder in
                Self.contents(of: folder.appending(path: "skills")).filter {
                    FileManager.default.fileExists(atPath: $0.appending(path: "SKILL.md").path)
                }
            }.map(\.lastPathComponent))
        commands = Self.names(folders.flatMap { Self.documents(in: $0.appending(path: "commands")) })
        agents = Self.names(folders.flatMap { Self.documents(in: $0.appending(path: "agents")) })

        // It lies in the home folder, or in the folder of the settings when that is another one.
        let own = [home, claudeFolder].compactMap { SettingsFiles.object(in: $0.appending(path: ".claude.json")) }
        let servers =
            own
            + (project.map { project in
                own.compactMap { $0.object("projects")?.object(project.path) }
                    + [SettingsFiles.object(in: project.appending(path: ".mcp.json"))].compactMap(\.self)
            } ?? [])
        mcpServers = Self.names(servers.compactMap { $0.object("mcpServers") }.flatMap(\.keys))
    }

    private static func contents(of folder: URL) -> [URL] {
        (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []
    }

    private static func documents(in folder: URL) -> [String] {
        contents(of: folder).filter { $0.pathExtension == "md" }.map { $0.deletingPathExtension().lastPathComponent }
    }

    private static func names(_ names: [String]) -> [String] {
        Array(Set(names.compactMap(\.displayable)).sorted().prefix(limit))
    }
}
