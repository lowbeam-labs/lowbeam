/// Turns a laid-out line into terminal output. Nothing is measured from here on, so no escape code ever counts as
/// width.
struct ANSIRenderer {
    enum ColorDepth {
        case none, indexed, full
    }

    var palette: Palette
    var depth: ColorDepth

    func render(_ line: Line, paintsBackground: Bool = false) -> String {
        var output = paintsBackground ? code("", palette.background, layer: 4) : ""
        var tone: Tone?
        var link: Link?
        for run in line.runs {
            if run.link != link {
                output += hyperlink(run.link)
                link = run.link
            }
            // Between two words, spaces need no color of their own.
            if run.tone != tone, tone == nil || run.text.contains(where: { $0 != " " }) {
                output += code(run.tone.isBold ? "1;" : "22;", palette[run.tone], layer: 3)
                tone = run.tone
            }
            // Texts are cleaned where they come in. What was kept on disk since then has to be as harmless.
            output += run.text.displayable ?? run.text.filter { $0 == " " }
        }
        if link != nil { output += hyperlink(nil) }
        return depth == .none || line.runs.isEmpty ? output : output + "\u{1B}[0m"
    }

    /// `weight` makes the text bold (1) or regular (22), and `layer` is the text itself (3) or what is behind it (4).
    private func code(_ weight: String, _ color: Palette.Color?, layer: Int) -> String {
        switch (depth, color) {
        case (.none, _): ""
        case (_, nil): "\u{1B}[\(weight)\(layer)9m"
        case (.indexed, let color?): "\u{1B}[\(weight)\(layer)8;5;\(color.index)m"
        case (.full, let color?): "\u{1B}[\(weight)\(layer)8;2;\(color.red);\(color.green);\(color.blue)m"
        }
    }

    private func hyperlink(_ link: Link?) -> String {
        "\u{1B}]8;;\(link?.address ?? "")\u{7}"
    }
}

extension Tone {
    fileprivate var isBold: Bool {
        switch self {
        case .label, .verdict: true
        case .primary, .quiet, .model, .branch, .added, .removed, .state, .limit: false
        }
    }
}
