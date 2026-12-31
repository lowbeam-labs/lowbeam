import Foundation

/// What gets Claude Code to its models where a company has arranged that itself. A run in the background has none of
/// the settings of a session, so it has to be told: https://code.claude.com/docs/en/settings-reference#apikeyhelper
struct Access: Equatable {
    /// Settings with a command that prints a key. Others renew a key that is kept elsewhere, and can open a window for
    /// that; the session that somebody works in has done so already.
    private static let names = ["apiKeyHelper", "awsCredentialExport"]

    /// The commands, by the names of their settings.
    private(set) var helpers: [String: String] = [:]
    /// The one that prints headers for a gateway. Claude Code only takes it from the settings of the user, and not from
    /// those of a run.
    private(set) var headersHelper: String?
    /// Under which names the models can be reached, such as the ones that a company has given them on Amazon Bedrock.
    private(set) var models: [String: String] = [:]
    /// What Claude Code adds to the environment of everything it starts, whatever the project.
    private(set) var environment: [String: String] = [:]
    /// The folder of the project whose settings count, too.
    private(set) var project: String?

    init() {}

    /// The way of a session that was started in a folder. Claude Code has only begun there, and shown this status line,
    /// because the user trusts it: https://code.claude.com/docs/en/permissions#what-runs-before-you-trust-a-folder
    init(claudeFolder: URL, startedIn start: String?, home: String?) {
        let user = SettingsFiles.shared(in: claudeFolder)
        let all = SettingsFiles.inForce(over: user, startedIn: start, home: home)
        for name in Self.names { helpers[name] = all.compactMap { $0.string(name) }.last }
        helpers = helpers.filter { !$0.value.isEmpty }
        headersHelper = user?.string("customHeadersHelper").flatMap { $0.isEmpty ? nil : $0 }
        for settings in all { models.merge(settings.object("modelOverrides")?.strings ?? [:]) { $1 } }
        environment = user?.object("env")?.strings ?? [:]
        project = start
    }

    /// The settings for a run. A helper can have a key in it, and everybody on a Mac can read how a program was
    /// started. So what is named here is this program, which becomes the helper when it is asked to.
    func settings(program: String) -> [String: Any] {
        let words = { (name: String) in
            [Self.quoted(program), "--sign-in", name] + [project].compactMap { $0.map(Self.quoted) }
        }
        var settings: [String: Any] = helpers.reduce(into: [:]) { $0[$1.key] = words($1.key).joined(separator: " ") }
        if !models.isEmpty { settings["modelOverrides"] = models }
        return settings
    }

    /// What that helper has printed, in the form in which a run gets it from its environment. Nil when it is of no use.
    static func headers(printed json: Data) -> String? {
        let headers = JSONObject(parsing: json)?.strings.filter { name, value in
            (name + value).unicodeScalars.allSatisfy { $0.isASCII && $0.value >= 0x20 && $0.value != 0x7F }
        }
        guard let headers, !headers.isEmpty else { return nil }
        return headers.sorted { $0.key < $1.key }.map { "\($0.key): \($0.value)" }.joined(separator: "\n")
    }

    /// As one word for a shell.
    private static func quoted(_ text: String) -> String { "'" + text.replacing("'", with: #"'\''"#) + "'" }
}
