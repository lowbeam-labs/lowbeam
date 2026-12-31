import Foundation
import Testing

@testable import StatusLineKit

struct DisplayTextTests {
    @Test("Nothing in the input or in a branch name reaches the terminal as a control character or a line break")
    func hostileText() {
        // An escape code, a bell, a C1 control, a line break, a reversed text direction, a zero-width space, a line
        // separator.
        let hostile = #"a\u001b[31mb\u0007c\u009bd\ne\u202ef\u200bg\u2028h"#
        let json = """
            {
              "session_id": "\(hostile)", "session_name": "\(hostile)", "model": {"display_name": "\(hostile)"},
              "effort": {"level": "\(hostile)"}, "agent": {"name": "\(hostile)"}, "worktree": {"name": "\(hostile)"},
              "workspace": {
                "current_dir": "/\(hostile)",
                "repo": {"host": "github.com", "owner": "\(hostile)", "name": "\(hostile)"}
              },
              "pr": {"number": 1, "url": "https://github.com/\(hostile)", "review_state": "\(hostile)"},
              "context_window": {"used_percentage": 1}
            }
            """
        let branch = GitStatus(porcelain: Array("# branch.oid 1\n# branch.head x\u{1B}[31my\u{202E}z\n".utf8))

        let lines = StatusLine.text(for: json, git: branch)

        #expect(
            lines.map { $0.replacing(/\ {2,}/, with: "  ") } == [
                "📁 a[31mbcdefgh  🌿 x[31myz – everything committed | 🌳 Worktree: a[31mbcdefgh | 🤖 Agent: a[31mbcdefgh"
                    + "  🧠 a[31mbcdefgh (a[31mbcdefgh effort)",
                "🔀 PR #1  open", "💬 a[31mbcdefgh", "📊 Context  [█░░░░░░░░░] 1%",
            ])
    }

    @Test("Text with nothing left to see is no text", arguments: ["", "  ", "\u{1B}\u{7}\u{200B}", "\n\t"])
    func nothingToSee(text: String) {
        #expect(text.displayable == nil)
    }
}
