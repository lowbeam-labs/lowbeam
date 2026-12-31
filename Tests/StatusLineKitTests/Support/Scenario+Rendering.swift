import Foundation
import Testing

@testable import StatusLineKit

/// The colors a terminal has, and how it says so.
enum Colors {
    case full, none

    var environment: [String: String] { self == .full ? ["COLORTERM": "truecolor"] : ["NO_COLOR": "1"] }
}

extension Scenario: CustomTestStringConvertible {
    public var testDescription: String { name }

    static func named(_ name: String) throws -> Scenario {
        try #require(all.first { $0.name == name })
    }

    func output(columns: Int, palette: Palette = .dark, colors: Colors = .full) -> String {
        statusLine(columns: columns, configuration: Configuration(palette: palette), colors: colors).render(json)
    }

    func lines(columns: Int, rows: Int? = nil, configuration: Configuration = Configuration()) -> [Line] {
        statusLine(columns: columns, rows: rows, configuration: configuration, colors: .full).lines(for: json)
    }

    private func statusLine(
        columns: Int, rows: Int? = nil, configuration: Configuration, colors: Colors
    ) -> StatusLine {
        let window = ["COLUMNS": "\(columns)", "LINES": rows.map(String.init) ?? "", "HOME": "/Users/you"]
        return StatusLine(
            environment: colors.environment.merging(window) { $1 },
            configuration: configuration,
            now: Scenario.now,
            calendar: Scenario.calendar,
            workingDirectory: Scenario.directory,
            git: { _, _ in git },
            spending: { _ in spending },
            nextStep: { _ in nextStep },
            upgrade: { _ in upgrade },
            limits: limits(of:),
            activity: { _, _ in activity },
            pullRequestDetails: { _, _, _ in pullRequestDetails },
            prices: { Scenario.prices })
    }
}

extension StatusLine {
    /// The text of each line for this input, in a window that has room for everything.
    static func text(
        for json: String, configuration: Configuration = Configuration(), columns: Int = 1000, git: GitStatus? = nil
    ) -> [String] {
        StatusLine(
            environment: ["COLUMNS": "\(columns)", "HOME": "/Users/you", "NO_COLOR": "1"],
            configuration: configuration,
            now: Scenario.now,
            calendar: Scenario.calendar,
            workingDirectory: "/somewhere/here",
            git: { _, _ in git },
            spending: { _ in CostLedger.Totals() },
            nextStep: { _ in nil }
        )
        .render(Data(json.utf8)).split(separator: "\n").map(\.shown)
    }
}
