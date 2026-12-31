import Testing

@testable import StatusLineKit

struct GaugeTests {
    @Test(
        "The bar is empty only at 0 % and full only at 100 %",
        arguments: zip([0, 1, 19, 20, 58, 99, 100, 104], [0, 1, 1, 2, 5, 9, 10, 10]))
    func bar(percentage: Int, filled: Int) {
        let runs = Gauge(icon: "", label: "", percentage: percentage, level: .good).segments.flatMap(\.runs)
        let cells = runs.map(\.text).joined().filter { "█░".contains($0) }
        #expect(cells == String(repeating: "█", count: filled) + String(repeating: "░", count: 10 - filled))
    }

    @Test("A verdict that asks for something stays as long as the gauge does, and any other one can leave before")
    func verdicts() {
        let kinds = Level.allCases.map { level in
            Gauge(icon: "", label: "", percentage: 1, level: level, verdict: "so").segments.last?.kind
        }
        #expect(kinds == [.outlook, nil, nil])
    }

    @Test(
        "The bar, the percentage and the verdict have one color, in the shades of the gauge", arguments: Level.allCases)
    func shades(level: Level) {
        let gauge = Gauge(icon: "", label: "", percentage: 50, level: level, shades: Tone.limit, verdict: "so")
        let colored = gauge.segments.flatMap(\.runs).filter { ["█████", "50%", "so"].contains($0.text) }
        #expect(colored.map(\.tone) == [.limit(level), .limit(level), .limit(level)])
    }
}
