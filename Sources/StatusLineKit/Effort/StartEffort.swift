/// The effort level to start `claude` with: the highest one for a new session, and for one that goes on the level it
/// had.
package struct StartEffort {
    static let highest = "max"

    var log: EffortLog

    /// A level among the arguments counts, but not before the name of a session: there, Claude Code's own line for
    /// resuming one repeats the level it was started with, whatever it was set to later.
    package func level(for arguments: [String]) -> String {
        // Whatever follows "--" is a prompt.
        let options = Array(arguments.prefix { $0 != "--" })
        guard let (session, end) = resumedSession(in: options) else { return level(in: options) ?? Self.highest }
        return level(in: Array(options[end...])) ?? log.level(of: session) ?? level(in: options) ?? Self.highest
    }

    /// The session that the arguments name, and where they go on after it. Without a name, `claude` lets the user
    /// choose, and nobody knows which one it will be.
    private func resumedSession(in options: [String]) -> (session: String, end: Int)? {
        for (index, option) in options.enumerated() {
            if option == "--resume" || option == "-r" {
                return index + 1 < options.count ? (options[index + 1], index + 2) : nil
            }
            if let session = value(of: "--resume=", in: option) { return (session, index + 1) }
            if !option.hasPrefix("--"), let session = value(of: "-r", in: option) { return (session, index + 1) }
        }
        return nil
    }

    /// The last level among the options, which is the one that `claude` goes by.
    private func level(in options: [String]) -> String? {
        for (index, option) in options.enumerated().reversed() {
            if option == "--effort", index + 1 < options.count { return options[index + 1] }
            if let level = value(of: "--effort=", in: option) { return level }
        }
        return nil
    }

    private func value(of name: String, in option: String) -> String? {
        option.hasPrefix(name) && option.count > name.count ? String(option.dropFirst(name.count)) : nil
    }
}
