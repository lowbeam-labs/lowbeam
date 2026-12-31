import Foundation

/// What this program needs in the settings of Claude Code: https://code.claude.com/docs/en/settings
enum OwnSettings {
    static let program = "~/.claude/bin/lowbeam"

    /// It runs after every answer, and every ten seconds, because time goes on without one.
    private static let statusLine = """
        {
          "type": "command",
          "command": "\(program)",
          "refreshInterval": 10
        }
        """
    /// Claude Code tells what has happened, and does not wait for an answer.
    private static let group = """
        {
          "hooks": [
            {
              "type": "command",
              "command": "\(program) --hook",
              "async": true
            }
          ]
        }
        """

    /// The settings with ours in them. What somebody has changed in ours stays. Nil when Claude Code could not read
    /// them.
    static func added(to settings: JSONText) -> JSONText? { changed(settings, by: add) }

    /// The settings without ours. Where our status line was, the one that had been there before is back, if there was
    /// one: `former` is its text.
    static func removed(from settings: JSONText, former: String? = nil) -> JSONText? {
        changed(settings) { takeAway(from: &$0, former: former) }
    }

    /// Whatever could go wrong with a file that nobody has thought of: when anything else would be different then, the
    /// answer is nil, and nothing changes.
    static func changed(_ settings: JSONText, by change: (inout JSONText) -> Void) -> JSONText? {
        guard isReadable(settings) else { return nil }
        var new = settings
        change(&new)
        guard let new = JSONText(new.data), others(in: new).isEqual(to: others(in: settings)) else { return nil }
        return new
    }

    private static func add(to settings: inout JSONText) {
        if !hasOurStatusLine(settings) { settings.set("statusLine", to: statusLine) }
        if !(settings.content["hooks"] is [String: Any]) { settings.set("hooks", to: "{}") }
        for event in events {
            guard let groups = groups(for: event, in: settings) else {
                settings.set(event, to: "[\n" + group.indented + "\n]", in: ["hooks"])
                continue
            }
            if !groups.joined().contains(where: isOurHook) { settings.append(group, to: ["hooks", .key(event)]) }
        }
    }

    private static func takeAway(from settings: inout JSONText, former: String?) {
        if let former, hasOurStatusLine(settings) { settings.putBack(former, at: ["statusLine"]) }
        for event in events {
            let place: [JSONText.Step] = ["hooks", .key(event)]
            let groups = groups(for: event, in: settings) ?? []
            guard groups.joined().contains(where: isOurHook) else { continue }
            for (index, commands) in groups.enumerated().reversed() where commands.contains(where: isOurHook) {
                // Somebody can have put another one beside it.
                guard !commands.allSatisfy(isOurHook) else {
                    settings.remove(at: place + [.index(index)])
                    continue
                }
                for (number, command) in commands.enumerated().reversed() where isOurHook(command) {
                    settings.remove(at: place + [.index(index), "hooks", .index(number)])
                }
            }
            if self.groups(for: event, in: settings)?.isEmpty == true { settings.remove(at: place) }
        }
        if (settings.content["hooks"] as? [String: Any])?.isEmpty == true { settings.remove(at: ["hooks"]) }
        // This was the first to come. Only when it is the last to go, a file in one line is that again.
        if hasOurStatusLine(settings) { settings.remove(at: ["statusLine"]) }
    }

    static func hasOurStatusLine(_ settings: JSONText) -> Bool {
        ((settings.content["statusLine"] as? [String: Any])?["command"] as? String).map(isOurs) ?? false
    }

    private static var events: [String] { HookEvent.Kind.allCases.map(\.rawValue) }

    /// Whether a command calls this program, also when there is more to it than that.
    private static func isOurs(_ command: String) -> Bool {
        words(of: command).contains { $0.hasSuffix(program.dropFirst()) }
    }

    private static func isOurHook(_ command: String) -> Bool {
        isOurs(command) && words(of: command).contains("--hook")
    }

    private static func words(of command: String) -> [Substring] {
        command.split { " \t\n;|&()'\"".contains($0) }
    }

    /// Everything but our hooks and the status line, whosever that is.
    private static func others(in settings: JSONText) -> NSDictionary {
        var settings = settings
        takeAway(from: &settings, former: nil)
        var others = settings.content
        others["statusLine"] = nil
        // What stands for nothing makes no difference: somebody can have deleted the last hook for an event.
        let hooks = (others["hooks"] as? [String: Any] ?? [:]).filter {
            !($0.value is NSNull) && ($0.value as? [Any])?.isEmpty != true
        }
        others["hooks"] = hooks.isEmpty ? nil : hooks
        return others as NSDictionary
    }

    /// The commands in each group of hooks for an event. Nil when there are none.
    private static func groups(for event: String, in settings: JSONText) -> [[String]]? {
        ((settings.content["hooks"] as? [String: Any])?[event] as? [[String: Any]])?.map { group in
            (group["hooks"] as? [[String: Any]] ?? []).map { $0["command"] as? String ?? "" }
        }
    }

    /// Whether the hooks for our events are where Claude Code looks for them.
    private static func isReadable(_ settings: JSONText) -> Bool {
        let hooks = settings.content["hooks"] ?? NSNull()
        guard let hooks = hooks as? [String: Any] else { return hooks is NSNull }
        return events.compactMap { hooks[$0] }.allSatisfy { groups in
            (groups as? [[String: Any]])?.allSatisfy { $0["hooks"] is [[String: Any]]? } ?? (groups is NSNull)
        }
    }
}

extension String {
    /// One level further in.
    fileprivate var indented: String { "  " + replacing("\n", with: "\n  ") }
}
