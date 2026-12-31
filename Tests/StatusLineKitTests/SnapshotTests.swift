import Foundation
import Testing

@testable import StatusLineKit

/// The exact output of every scenario at three widths: without color, where it reads as it looks, and in both palettes.
/// `RECORD_SNAPSHOTS=1 swift test --filter SnapshotTests` writes the files; read what changed before keeping it.
struct SnapshotTests {
    private static let folder = URL(filePath: #filePath).deletingLastPathComponent().appending(path: "Snapshots")

    @Test(arguments: Scenario.all)
    func outputIsAsRecorded(scenario: Scenario) throws {
        let file = Self.folder.appending(path: scenario.fileName)
        let snapshot = scenario.snapshot
        if ProcessInfo.processInfo.environment["RECORD_SNAPSHOTS"] != nil {
            try snapshot.write(to: file, atomically: true, encoding: .utf8)
        }

        let recorded = try String(contentsOf: file, encoding: .utf8)
        #expect(snapshot == recorded)
    }
}

extension Scenario {
    fileprivate var fileName: String {
        name.replacing(" ", with: "-") + ".txt"
    }

    /// Escape characters are written as ␛ and ␇, which makes it plain text.
    fileprivate var snapshot: String {
        [60, 80, 140].flatMap { columns in
            [
                "\(columns) columns, no color\n" + output(columns: columns, colors: .none),
                "\(columns) columns, dark\n" + output(columns: columns, palette: .dark),
                "\(columns) columns, light\n" + output(columns: columns, palette: .light),
            ]
        }
        .joined(separator: "\n").replacing("\u{1B}", with: "␛").replacing("\u{7}", with: "␇")
    }
}
