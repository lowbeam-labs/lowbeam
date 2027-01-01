import Foundation

/// The choices in config.json. One that is missing is as usual, and so is one that makes no sense, which the user hears
/// of.
struct Configuration: Equatable {
    package enum Failure: String, OwnFailure {
        case isDamaged = """
            ~/Library/Application Support/lowbeam/config.json is not valid JSON, so nothing in it counts. \
            Often a comma or a quotation mark is missing, or there is one too many.
            """

        package var description: String { rawValue }
    }

    var arrangement = Arrangement()
    /// Nil when it depends on the theme of Claude Code.
    var palette: Palette?
    /// The user's own ones, which come before those of the palette.
    var colors: [Palette.Name: Palette.Color] = [:]
    /// Names to show instead of the ones that repositories and folders have.
    var repoNames: [String: String] = [:]
    /// The model that finds out what is worth building next. Its runs cost something, so there are none until one is
    /// named.
    var suggestionModel: String?
    /// The model that finds out what a session is about. There are none of its runs either until one is named.
    var topicModel: String?
    /// The model that looks for what would help most from the world of AI. The same goes for its runs.
    var upgradeModel: String?
    /// Whether there is a file that cannot be read.
    var isDamaged = false
    /// What in it makes no sense, in words for the user.
    var mistakes: [String] = []

    /// All colors, in a window with this theme of Claude Code.
    func palette(theme: String?) -> Palette {
        colors.reduce(into: palette ?? .matching(theme: theme)) { $0.set($1.key, to: $1.value) }
    }
}

extension Configuration {
    init(json: Data) {
        guard let text = JSONText(json), let root = JSONObject(parsing: text.data) else {
            (isDamaged, mistakes) = (true, ["config.json is not valid JSON, so nothing in it counts"])
            return
        }
        for key in root.keys {
            guard let choice = Choice.named(key) else {
                mistakes.append("there is no choice \"\(Self.shown(key))\"")
                continue
            }
            read(choice, key, in: root)
        }
    }

    private mutating func read(_ choice: Choice, _ key: String, in root: JSONObject) {
        switch choice {
        case .lines: readLines(key, in: root)
        case .rightSide: arrangement.hasRightSide = yesOrNo(key, in: root)
        case .icons: arrangement.hasIcons = yesOrNo(key, in: root)
        case .height:
            arrangement.height = root.count(key).flatMap { $0 > 0 ? $0 : nil }
            if arrangement.height == nil { mistakes.append("\"\(key)\" has to be a number of lines, such as 8") }
        case .palette:
            switch root.string(key) {
            case "dark": palette = .dark
            case "light": palette = .light
            case "auto": palette = nil
            default: mistakes.append("\"\(key)\" has to be \"auto\", \"dark\" or \"light\"")
            }
        case .colors: readColors(key, in: root)
        case .topics: topicModel = model(key, in: root)
        case .suggestions: suggestionModel = model(key, in: root)
        case .upgrades: upgradeModel = model(key, in: root)
        case .repoNames:
            repoNames = root.object(key)?.texts ?? [:]
            if root.object(key) == nil { mistakes.append("\"\(key)\" has to name repositories and names for them") }
        }
    }

    private mutating func readLines(_ key: String, in root: JSONObject) {
        // One text with commas in it says the same.
        let words = root.string(key)?.split(separator: ",").map(String.init) ?? root.strings(key)
        if words.map(\.lettersOnly) == ["all"] { return }
        var names: [LineName] = []
        for word in words {
            guard let name = LineName(word) else {
                mistakes.append("there is no line \"\(Self.shown(word))\"")
                continue
            }
            if !names.contains(name) { names.append(name) }
        }
        if words.isEmpty { mistakes.append("\"\(key)\" has to name at least one line") }
        arrangement.lines = names.isEmpty ? nil : names
    }

    private mutating func readColors(_ key: String, in root: JSONObject) {
        guard let own = root.object(key) else {
            mistakes.append("\"\(key)\" has to name colors, such as {\"good\": \"#4C8DFF\"}")
            return
        }
        for name in own.keys {
            guard let part = Palette.Name.named(name) else {
                mistakes.append("there is nothing called \"\(Self.shown(name))\" to color")
                continue
            }
            guard let color = own.string(name).flatMap({ Palette.Color($0) }) else {
                mistakes.append("the color for \"\(Self.shown(name))\" has to be like #4C8DFF")
                continue
            }
            colors[part] = color
        }
    }

    private mutating func yesOrNo(_ key: String, in root: JSONObject) -> Bool {
        let answer = root.bool(key)
        if answer == nil { mistakes.append("\"\(key)\" has to be true or false") }
        return answer ?? true
    }

    private mutating func model(_ key: String, in root: JSONObject) -> String? {
        // It becomes an argument of Claude Code.
        guard let model = root.text(key), !model.hasPrefix("-"), !model.contains(where: \.isWhitespace) else {
            mistakes.append("\"\(key)\" has to be a model, such as \"haiku\", or \"off\"")
            return nil
        }
        return model == "off" ? nil : model
    }

    /// Anybody can have written anything into the file.
    private static func shown(_ word: String) -> String {
        (word.trimmingCharacters(in: .whitespaces).displayable ?? "").abridged(to: 30)
    }
}
