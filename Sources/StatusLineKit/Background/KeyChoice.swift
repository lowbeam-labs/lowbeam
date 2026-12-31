/// Whether the sessions of the user leave a key alone that is in their environment. Claude Code asks once whether to
/// use it, but a run that nobody watches always does, and somebody with a plan would pay for it:
/// https://code.claude.com/docs/en/authentication#authentication-precedence
struct KeyChoice {
    static let variable = "ANTHROPIC_API_KEY"

    var cache: Cache
    /// The folder with the settings of Claude Code, when it is not the usual one. The choice is kept in there.
    var account: String?
    /// Whether there is such a key.
    var hasKey: Bool

    /// Nil as long as nobody knows.
    var isDeclined: Bool? { hasKey ? cache.value(for: key) : false }

    /// Only a session that goes by a plan hears of its limits. Before the first answer, nobody can say.
    func note(isOnPlan: Bool?) {
        guard hasKey, let isOnPlan, isOnPlan != isDeclined else { return }
        cache.store(isOnPlan, for: key)
    }

    private var key: String { ["declined key", account].compactMap(\.self).joined(separator: "\n") }
}
