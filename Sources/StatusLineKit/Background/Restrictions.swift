import Foundation

/// What a run in the background leaves alone, as rules of Claude Code. It has none of the settings of the user, so it
/// has to be told what they or a project have forbidden: https://code.claude.com/docs/en/permissions#read-and-edit
struct Restrictions: Equatable {
    /// Where keys and passwords usually are, which is also in the addresses that git keeps. No suggestion needs them,
    /// so nobody has to forbid them first.
    private static let secrets = [
        ".env", ".env.*", "*.env", ".envrc", "secrets/**", "secrets.*", "credentials.json", "client_secret*.json",
        "service-account*.json", "serviceAccount*.json", ".netrc", ".npmrc", ".pypirc", ".htpasswd",
        ".git-credentials", ".git/**", ".ssh/**", ".aws/**", ".kube/**", ".docker/**", "id_rsa", "id_ecdsa",
        "id_ed25519", "*.pem", "*.key", "*.p8", "*.p12", "*.pfx", "*.ppk", "*.jks", "*.keystore", "*.kdbx", "*.tfvars",
        "*.tfvars.*", "*.tfstate", "*.tfstate.*",
        // Those of Claude Code: what it sets for programs, the commands that somebody has allowed, and its servers.
        "**/.claude/settings*.json", ".mcp.json",
    ]
    /// Those that a run can have.
    private static let tools: Set = ["Read", "Grep", "Glob"]

    private(set) var rules = Self.secrets.map { "Read(\($0))" }

    init() {}

    /// For a run in the folder of a codebase. The settings where the session was started hold for it, too.
    init(claudeFolder: URL, codebase: String, startedIn start: String, home: String?) {
        let others = start == codebase ? [] : [start]
        let projects = [codebase] + others
        // In git, some are kept at the top of the main tree.
        let root = Codebase.repository(around: start, home: home).flatMap { projects.contains($0) ? nil : $0 }
        rules += Self.rules(in: SettingsFiles.shared(in: claudeFolder)).flatMap {
            Self.resolved($0, in: [claudeFolder.path], others)
        }
        rules += (projects + [root].compactMap(\.self)).map(SettingsFiles.folder).flatMap(SettingsFiles.all)
            .flatMap(Self.rules)
            .flatMap { Self.resolved($0, in: projects, others) }
    }

    /// What is forbidden in there, and what somebody wants to be asked about first: here is nobody to ask.
    private static func rules(in settings: JSONObject?) -> [String] {
        let permissions = settings?.object("permissions")
        return ["deny", "ask"].flatMap { permissions?.strings($0) ?? [] }.filter { rule in
            let tool = rule.prefix { $0 != "(" }
            return tools.contains(String(tool)) || tool.contains("*")
        }
    }

    /// The same rule for a run. A path can begin where the settings are, which a run knows nothing about, or be meant
    /// for any folder that somebody works in.
    private static func resolved(_ rule: String, in places: [String], _ others: [String]) -> [String] {
        guard rule.hasPrefix("Read("), rule.hasSuffix(")") else { return [rule] }
        let path = String(rule.dropFirst("Read(".count).dropLast())
        // An exception. Among the rules of others, it could allow what they forbid.
        if path.hasPrefix("!") { return [] }
        if path.hasPrefix("//") || path.hasPrefix("~") { return [rule] }
        if path.hasPrefix("/") { return places.map { "Read(/\(literal($0))\(path))" } }
        let name = path.hasPrefix("./") ? String(path.dropFirst(2)) : path
        return [rule] + others.map { "Read(/\(literal($0))/**/\(name))" }
    }

    /// The path of a folder in a pattern, where some characters mean more than themselves.
    private static func literal(_ path: String) -> String {
        path.reduce(into: "") { $0 += #"\[]*?!#"#.contains($1) ? "\\\($1)" : "\($1)" }
    }
}
