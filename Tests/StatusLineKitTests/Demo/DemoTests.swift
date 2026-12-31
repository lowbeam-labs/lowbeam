import Testing

@testable import StatusLineKit

struct DemoTests {
    private func rows(columns: [String: String] = [:], window: Int?, colors: Colors = .full) -> [Substring] {
        Demo(environment: colors.environment.merging(columns) { $1 }, windowColumns: window).render()
            .split(separator: "\n")
    }

    @Test("Every state appears once in each palette, or once without color", arguments: [Colors.full, .none])
    func completeness(colors: Colors) {
        let rows = rows(window: 244, colors: colors).map(\.shown)
        for scenario in Scenario.all {
            #expect(
                rows.filter { $0.hasPrefix("  \(scenario.name)  ") }.count == (colors == .none ? 1 : 2),
                "\(scenario.name)")
        }
    }

    @Test("Every row is painted as wide as the window", arguments: [100, 244])
    func rowWidths(window: Int) {
        #expect(Set(rows(window: window).map(\.columnsShown)) == [window])
    }

    @Test("COLUMNS sets the width to show, in any window")
    func statedWidth() {
        let narrow = rows(columns: ["COLUMNS": "60"], window: 244).map(\.shown)
        #expect(narrow.contains { $0.contains("  60 columns") })
        #expect(narrow == rows(columns: ["COLUMNS": "60"], window: nil).map(\.shown))
    }
}
