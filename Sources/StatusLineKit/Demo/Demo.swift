import Foundation

/// Every scenario in both palettes, each on the background its colors are chosen for. The first scenario is shown
/// whole, every other one by the lines in which it differs from that.
package struct Demo {
    private typealias Panel = (name: String, palette: Palette)

    private static let nameColumns = 24

    private let terminal: Terminal

    /// `windowColumns` is the width of the window it is printed in, or nil when that is not known. COLUMNS, when it is
    /// set, is the width to show.
    package init(environment: [String: String], windowColumns: Int?) {
        var environment = environment
        if environment["COLUMNS"] == nil, let windowColumns {
            environment["COLUMNS"] = "\(windowColumns - Self.nameColumns)"
        }
        terminal = Terminal(environment: environment)
    }

    package func render() -> String {
        let panels: [Panel] =
            terminal.depth == .none
            ? [("No color", .dark)] : [("Dark", .dark), ("Light", .light)]
        return panels.flatMap(rows).map { $0 + "\n" }.joined()
    }

    private func rows(of panel: Panel) -> [String] {
        let full = lines(of: Scenario.all[0])
        let states = Scenario.all.flatMap { scenario in
            let lines = lines(of: scenario)
            let changed = lines.filter { !full.contains($0) }
            return (changed.isEmpty ? lines : changed).enumerated().map { index, line in
                row(index == 0 ? scenario.name : "", line, panel)
            }
        }
        let title = Line(runs: [Run("\(terminal.columns) columns", .quiet)])
        return [row(panel.name, title, panel)] + states + [row("", Line(), panel)]
    }

    private func row(_ name: String, _ line: Line, _ panel: Panel) -> String {
        let margin = String(repeating: " ", count: Terminal.margin / 2)
        let gutter = margin + name.padding(toLength: Self.nameColumns, withPad: " ", startingAt: 0)
        let rest = String(repeating: " ", count: max(0, terminal.columns - margin.count - line.width))
        let runs = [Run(gutter, .quiet)] + line.runs + [Run(rest, .quiet)]
        return ANSIRenderer(palette: panel.palette, depth: terminal.depth)
            .render(Line(runs: runs), paintsBackground: true)
    }

    private func lines(of scenario: Scenario) -> [Line] {
        StatusLine(
            environment: ["COLUMNS": "\(terminal.columns)"],
            now: Scenario.now,
            calendar: Scenario.calendar,
            workingDirectory: Scenario.directory,
            git: { _, _ in scenario.git },
            spending: { _ in scenario.spending },
            nextStep: { _ in scenario.nextStep },
            upgrade: { _ in scenario.upgrade },
            limits: scenario.limits(of:),
            activity: { _, _ in scenario.activity },
            pullRequestDetails: { _, _, _ in scenario.pullRequestDetails },
            prices: { Scenario.prices }
        ).lines(for: scenario.json)
    }
}
