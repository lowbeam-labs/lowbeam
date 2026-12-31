/// What the environment says about the terminal.
struct Terminal: Equatable {
    /// Claude Code indents its status line by two columns on each side.
    static let margin = 4

    var columns: Int
    /// How many lines the window has, or nil when nobody says.
    var rows: Int?
    var depth: ANSIRenderer.ColorDepth

    var lineWidth: Int {
        max(0, columns - Self.margin)
    }

    /// How many lines the status line can have, so that the conversation keeps its room: three tenths of the window. In
    /// a low one it is a little more, up to nine lines, because that is what everything about one session takes.
    /// Whoever has chosen another number gets that, up to half of the window.
    func lineLimit(chosen: Int?) -> Int {
        guard let rows else { return chosen ?? .max }
        return chosen.map { min($0, max(1, rows / 2)) } ?? max(rows * 3 / 10, min(9, rows * 3 / 8))
    }
}

extension Terminal {
    init(environment: [String: String]) {
        // No window is larger than this, whatever it says.
        let size = { (name: String) in environment[name].flatMap { Int($0) }.flatMap { $0 > 0 ? min($0, 1000) : nil } }
        columns = size("COLUMNS") ?? 80
        rows = size("LINES")
        depth =
            switch (environment["NO_COLOR"] ?? "", environment["COLORTERM"]) {
            case ("", "truecolor"), ("", "24bit"): .full
            case ("", _): .indexed
            default: .none
            }
    }
}
