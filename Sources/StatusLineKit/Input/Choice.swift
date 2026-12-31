/// What the user can choose. These are the names in config.json, and what is said about them to whoever chooses.
enum Choice: String, CaseIterable {
    case lines, rightSide, icons, height, palette, colors, topics, suggestions, upgrades, repoNames

    /// What Claude says, which costs something.
    static let ideas: [Choice] = [.topics, .suggestions, .upgrades]

    /// What it is for, and what it can be.
    var meaning: String {
        switch self {
        case .lines:
            "the lines from top to bottom, such as \"context, limits, cost\", or \"all\". There are: "
                + LineName.allCases.map(\.rawValue).joined(separator: ", ")
                + ". One that is left out costs nothing"
        case .rightSide: "whether there is something on the right side: true or false"
        case .icons: "whether there are icons: true or false"
        case .height: "how many lines there are at most, up to half of the window"
        case .palette: "colors for a \"dark\" or a \"light\" window, or \"auto\" to go with the theme of Claude Code"
        case .colors:
            "colors of your own, such as {\"good\": \"#4C8DFF\"}. There are: "
                + Palette.Name.allCases.map(\.rawValue).joined(separator: ", ")
        case .topics: "the model that says what a session is about, such as \"haiku\", or \"off\""
        case .suggestions: "the model that says what to build next, such as \"sonnet\", or \"off\""
        case .upgrades: "the model that says what is new and would help most, such as \"sonnet\", or \"off\""
        case .repoNames: "other names for repositories and folders, such as {\"ios-sunny\": \"weather-app\"}"
        }
    }

    /// How it is when nobody has chosen.
    var usual: String {
        switch self {
        case .lines: "all of them in this order"
        case .rightSide, .icons: "true"
        case .height: "three tenths of the window, and more in a low one"
        case .palette: "\"auto\""
        case .colors: "those of the palette"
        case .topics, .suggestions, .upgrades: "\"off\""
        case .repoNames: "the names that they have"
        }
    }
}
