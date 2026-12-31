import Testing

@testable import StatusLineKit

/// What the user has chosen to see.
struct ArrangementTests {
    private func lines(
        _ arrangement: Arrangement, scenario: String = "Full data, on pace", columns: Int = 200, rows: Int? = nil,
        mistakes: [String] = []
    ) throws -> [String] {
        let configuration = Configuration(arrangement: arrangement, mistakes: mistakes)
        return try Scenario.named(scenario).lines(columns: columns, rows: rows, configuration: configuration).map {
            line in
            line.text
        }
    }

    /// The first word of each line, behind its icon.
    private func names(_ lines: [String]) -> [String] {
        lines.map { String($0.split(separator: " ").dropFirst().first ?? "") }
    }

    @Test("There are the lines that were chosen, in that order, and nothing else")
    func chosen() throws {
        let all = try lines(Arrangement())
        #expect(try lines(Arrangement(lines: LineName.allCases)) == all)
        let some = try lines(Arrangement(lines: [.cost, .context, .limits, .project]))
        #expect(names(some) == ["Cost", "Context", "5-hour", "Weekly", "weather-app"])
        #expect(some.allSatisfy(all.contains))
        #expect(!some.contains { $0.contains("PR #142") })
        for name in LineName.allCases { #expect(try !lines(Arrangement(lines: [name])).isEmpty) }
        // Where there is nothing to say, there is no line.
        #expect(try lines(Arrangement(lines: [.pullRequest]), scenario: "Not a git folder").isEmpty)
    }

    @Test("In a low window, those further down leave first, and one line always stays")
    func lowWindow() throws {
        let arrangement = Arrangement(lines: [.skills, .cost, .context, .project, .limits])
        #expect(try names(lines(arrangement, rows: 11)) == ["Skills", "Cost", "Context", "weather-app"])
        #expect(try names(lines(arrangement, rows: 6)) == ["Skills", "Cost"])
        #expect(try names(lines(arrangement, rows: 1)) == ["Skills"])
        #expect(try names(lines(Arrangement(lines: [.limits]), rows: 1)) == ["5-hour", "Weekly"])
        // The pull request moves up only when it was to be seen and has left.
        let withPullRequest = Arrangement(lines: [.project, .context, .cost, .pullRequest])
        #expect(try lines(withPullRequest, rows: 8).map { $0.contains("PR #142") } == [true, false, false])
        #expect(try lines(Arrangement(lines: [.project, .context]), rows: 8).allSatisfy { !$0.contains("PR #142") })
    }

    @Test("There are never more lines than were chosen, and all of them in a window that has room for them")
    func height() throws {
        for height in 1...12 { #expect(try lines(Arrangement(height: height)).count == height) }
        #expect(try lines(Arrangement(height: 40)).count == lines(Arrangement()).count)
        #expect(try lines(Arrangement(height: 14), rows: 24).count == 12)
        #expect(try lines(Arrangement(height: 14), rows: 20).count == 10)
        #expect(try names(lines(Arrangement(height: 3))) == ["weather-app", "Context", "5-hour"])
        #expect(try lines(Arrangement(lines: [.limits], height: 1)).count == 1)
    }

    @Test("Without icons nothing else is missing, and everything stands below each other as before")
    func withoutIcons() throws {
        let icons = Set("📁🌿🔀💬🏁📊⏳💰🌐🧰💡🚀🔧🧠✅❌👥🕐💾🧊🟢🟡🔴⚪🔄⚡🔁✋🌳🤖")
        for scenario in Scenario.all {
            for columns in [60, 80, 140] {
                let line = try lines(Arrangement(hasIcons: false), scenario: scenario.name, columns: columns)
                #expect(line.allSatisfy { $0.allSatisfy { !icons.contains($0) } })
                #expect(line.count == (try lines(Arrangement(), scenario: scenario.name, columns: columns)).count)
                #expect(line.allSatisfy { TextWidth.of($0) <= columns - Terminal.margin })
            }
        }
        let plain = try lines(Arrangement(lines: [.context, .limits, .cost], hasIcons: false, height: 9))
        #expect(
            plain.map { $0.prefix(14) } == ["Context      [", "5-hour limit [", "Weekly limit [", "Cost         $"])
        #expect(try lines(Arrangement(lines: [.project], hasIcons: false))[0].hasPrefix("weather-app  main – 5 staged"))
    }

    @Test("Without a right side, the left one has all of the line")
    func withoutRightSide() throws {
        let both = try lines(Arrangement(), columns: 100)
        let left = try lines(Arrangement(hasRightSide: false), columns: 100)
        #expect(both[0].contains("Opus 5.6") && left.allSatisfy { !$0.contains("Opus 5.6") })
        #expect(left.allSatisfy { !$0.hasSuffix(" ") })
        // What had to leave for the right side is back.
        #expect(!both[4].contains("compacted 7 times") && left[4].contains("compacted 7 times"))
    }

    @Test("What makes no sense in the choices is said below everything else, with who can help")
    func mistake() throws {
        let mistakes = [#"there is no line "contxt""#, "another one"]
        for arrangement in [Arrangement(), .init(lines: [.context]), .init(height: 1), .init(hasIcons: false)] {
            let last = try #require(try lines(arrangement, mistakes: mistakes).last)
            #expect(last.contains(#"Your choices there is no line "contxt", and /lowbeam helps"#))
        }
        #expect(try lines(Arrangement(height: 3), mistakes: mistakes).count == 3)
        #expect(try lines(Arrangement(), columns: 60, mistakes: mistakes).last?.hasSuffix(#""contxt""#) == true)
    }

    @Test("A line is shown unless the user has chosen others")
    func shows() {
        #expect(Arrangement().shows(.suggestion))
        let some = Arrangement(lines: [.work, .cost])
        #expect(some.shows(.work, .arrival) && some.shows(.arrival, .cost) && !some.shows(.suggestion, .upgrade))
    }
}
