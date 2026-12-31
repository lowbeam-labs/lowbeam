import Testing

@testable import StatusLineKit

struct ANSIRendererTests {
    private let line = Line(runs: [
        Run("repo", .label, link: Link("https://example.com")), Run("  ", .quiet), Run("main", .branch),
    ])

    private func render(_ line: Line, _ depth: ANSIRenderer.ColorDepth) -> String {
        ANSIRenderer(palette: .dark, depth: depth).render(line)
    }

    @Test func writesEachColorDepthAndTheLink() {
        let open = "\u{1B}]8;;https://example.com\u{7}"
        let close = "\u{1B}]8;;\u{7}"
        #expect(
            render(line, .full)
                == "\(open)\u{1B}[1;38;2;232;230;227mrepo\(close)  \u{1B}[22;38;2;177;151;252mmain\u{1B}[0m")
        #expect(
            render(line, .indexed) == "\(open)\u{1B}[1;38;5;254mrepo\(close)  \u{1B}[22;38;5;141mmain\u{1B}[0m")
        #expect(render(line, .none) == "\(open)repo\(close)  main")
    }

    @Test("Where nobody knows the window, a text has the color that the terminal gives to every other one")
    func terminalColor() {
        for (depth, branch) in [(ANSIRenderer.ColorDepth.full, "2;143;92;240"), (.indexed, "5;99")] {
            let output = ANSIRenderer(palette: .neutral, depth: depth).render(line)
            #expect(output.contains("\u{1B}[1;39mrepo") && output.contains("\u{1B}[22;38;\(branch)mmain"))
        }
    }

    @Test("Labels are bold, also when they have the color of how something stands")
    func boldLabels() {
        let line = Line(runs: [Run("Completed", .verdict(.good)), Run("at", .state(.good)), Run("Cost", .label)])
        #expect(
            render(line, .indexed)
                == "\u{1B}[1;38;5;148mCompleted\u{1B}[22;38;5;148mat\u{1B}[1;38;5;254mCost\u{1B}[0m")
    }

    @Test("A link at the end of a line ends there, or everything after it would belong to it")
    func linkAtTheEnd() {
        let line = Line(runs: [Run("repo", .label, link: Link("https://example.com"))])
        #expect(render(line, .none).hasSuffix("repo\u{1B}]8;;\u{7}"))
    }

    @Test("Nothing in a text acts on the terminal, wherever it comes from, and spaces stay")
    func hostileText() {
        let runs = ["  ", "a\u{1B}[2J\u{7}\nb\u{202E}", " \n ", "c"].map { Run($0, .quiet) }
        #expect(render(Line(runs: runs), .none) == "  a[2Jb  c")
    }
}
