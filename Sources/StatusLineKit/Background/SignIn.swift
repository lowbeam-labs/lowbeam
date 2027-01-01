/// How a session gets to Claude, by the names of what is set for that: a key itself is never written down. Two windows can
/// go different ways, one with a login and the other with a key.
/// https://code.claude.com/docs/en/authentication#authentication-precedence
struct SignIn: Equatable {
    /// With one of these, a session does not go by a login of claude.ai, and only that has the limits of a plan.
    private static let others: Set = [
        "CLAUDE_CODE_USE_ANTHROPIC_AWS", "CLAUDE_CODE_USE_ANTHROPIC_GOOGLE_CLOUD", "CLAUDE_CODE_USE_BEDROCK",
        "CLAUDE_CODE_USE_FOUNDRY", "CLAUDE_CODE_USE_MANTLE", "CLAUDE_CODE_USE_VERTEX", "ANTHROPIC_API_KEY",
        "ANTHROPIC_AUTH_TOKEN", "ANTHROPIC_FEDERATION_RULE_ID", "ANTHROPIC_PROFILE", "apiKeyHelper",
    ]
    /// A login can have these as well.
    private static let logins: Set = ["ANTHROPIC_BASE_URL", "CLAUDE_CODE_OAUTH_TOKEN"]

    private(set) var names: [String]

    /// `helpers` are the settings with a command that prints a key.
    init(environment: [String: String], helpers: [String]) {
        let isOff = { (value: String) in ["", "0", "false", "no", "off"].contains(value.lowercased()) }
        let all = environment.filter { !isOff($1) }.keys + helpers
        names = all.filter { Self.others.contains($0) || Self.logins.contains($0) }.sorted()
    }

    /// Whether it can be a login of claude.ai.
    var canBeLogin: Bool { Self.others.isDisjoint(with: names) }
}
