import Foundation

extension Command {
    /// A run of Claude Code that nobody waits for. It has no commands, no way to change a file, no web access and none
    /// of the settings, hooks and servers of the user but what it is given here. What it is told comes on its standard
    /// input, because every user of a Mac can read the arguments of a program.
    static func claude(tools: [String] = [], settings: [String: Any], _ options: [String]) -> Command {
        let json = try? JSONSerialization.data(
            withJSONObject: settings, options: [.sortedKeys, .withoutEscapingSlashes])
        return Command(
            [
                "claude", "--print", "--restricted", "--strict-mcp-config", "--no-session-persistence",
                "--tools", tools.joined(separator: ","),
                "--settings", String(decoding: json ?? Data("{}".utf8), as: UTF8.self),
            ] + options)
    }
}

/// Such a run that asks a model. At most it can read, and that only what nobody has forbidden.
struct BackgroundRun {
    var model: String
    /// The level it works at, even where the environment sets a higher one for everything: it is to be quick and cheap.
    var effort: String
    /// In US dollars.
    var budget: Double
    /// The names of the texts that make up its answer.
    var answer: [String]
    /// Whether it can read and search the files in its folder, and in these others.
    var readsFiles = false
    var otherFolders: [String] = []
    var restrictions = Restrictions()
    var access = Access()

    /// `program` is the path of this one.
    func command(program: String) -> Command {
        var settings = access.settings(program: program)
        settings["env"] = ["CLAUDE_CODE_EFFORT_LEVEL": effort]
        if readsFiles { settings["permissions"] = ["deny": restrictions.rules] }
        let properties = answer.map { #""\#($0)": {"type": "string"}"# }.joined(separator: ", ")
        let required = answer.map { #""\#($0)""# }.joined(separator: ", ")
        return .claude(
            tools: readsFiles ? ["Read", "Grep", "Glob"] : [], settings: settings,
            otherFolders.flatMap { ["--add-dir", $0] } + [
                "--disable-slash-commands", "--model", model, "--max-budget-usd", String(format: "%.2f", budget),
                "--output-format", "json", "--json-schema",
                #"{"type": "object", "properties": {\#(properties)}, "required": [\#(required)]}"#,
            ])
    }
}
