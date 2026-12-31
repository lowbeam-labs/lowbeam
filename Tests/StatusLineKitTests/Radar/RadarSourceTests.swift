import Foundation
import Testing

@testable import StatusLineKit

struct RadarSourceTests {
    private func items(_ source: RadarSource, _ page: String) -> [RadarItem] { source.items(in: Data(page.utf8)) }

    private func date(_ text: String) throws -> Date { try Date(text, strategy: .iso8601) }

    @Test("Of the releases of Claude Code only what is new counts, not what was fixed or is for another program")
    func releases() throws {
        let page = #"""
            [
              {
                "tag_name": "v2.1.352", "published_at": "2026-12-17T19:35:06Z", "draft": false,
                "html_url": "https://github.com/anthropics/claude-code/releases/tag/v2.1.352",
                "body": "## What's changed\n\n- Added `/diff` tabs, see [the docs](https://a.b)\n- Fixed a crash\n- Changed **fast** mode\n* Improved startup\n- [VSCode] Added a pane\n- Windows: Added a key\nAdded without a mark"
              },
              {"tag_name": "v2.1.353", "published_at": "2026-12-18T00:00:00Z", "draft": true, "body": "- Added a draft"},
              {"tag_name": "v2.1.354", "published_at": "yesterday", "body": "- Added something"},
              {"published_at": "2026-12-18T00:00:00Z", "body": "- Added something"}, 7, null
            ]
            """#
        let items = items(.claudeCode, page)
        #expect(items.map(\.text) == ["Added /diff tabs, see the docs", "Changed fast mode", "Improved startup"])
        #expect(Set(items.map(\.source)) == ["Claude Code 2.1.352"])
        #expect(try items.first?.date == date("2026-12-17T19:35:06Z"))
        #expect(items.first?.link == "https://github.com/anthropics/claude-code/releases/tag/v2.1.352")
    }

    @Test("The release notes of the platform have a heading for each day")
    func platformNotes() throws {
        let page = """
            # Release notes
            * Too early for any day
            ### December 21, 2026

            * We’ve launched **[Claude Opus 5.6](https://a.b/c)** (`claude-opus-5-6`).
              A line that goes on.
            ### Soon
            * Of no day
            ### December 9, 2026
            - An older one
            """
        let items = items(.platform, page)
        #expect(items.map(\.text) == ["We’ve launched Claude Opus 5.6 (claude-opus-5-6).", "An older one"])
        #expect(try items.map(\.date) == [date("2026-12-21T12:00:00Z"), date("2026-12-09T12:00:00Z")])
    }

    @Test("Posts come from a feed, and no other file is opened for one")
    func posts() throws {
        let secret = FileManager.default.temporaryDirectory.appending(path: "secret-\(UUID().uuidString)")
        try Data("SECRET".utf8).write(to: secret)
        defer { try? FileManager.default.removeItem(at: secret) }
        let page = """
            <?xml version="1.0"?>
            <!DOCTYPE rss [<!ENTITY file SYSTEM "\(secret.absoluteString)">]>
            <rss><channel>
              <item><title>Best &amp; new practices</title><link>https://claude.com/blog/a</link>
                <description>&lt;p&gt;What  works&lt;/p&gt;</description><pubDate>Fri, 18 Dec 2026 18:08:46 GMT</pubDate></item>
              <item><title>Without a day</title></item>
              <item><title>From a file: &file;</title><pubDate>Thu, 17 Dec 2026 01:00:00 GMT</pubDate></item>
            </channel></rss>
            """
        let items = items(.blog, page)
        #expect(items.first?.text == "Best & new practices: What works")
        #expect(items.first?.link == "https://claude.com/blog/a")
        #expect(try items.first?.date == date("2026-12-18T18:08:46Z"))
        #expect(!items.contains { $0.text.contains("SECRET") || $0.text.contains("Without a day") })
    }

    @Test("Plugins and their installs are two pages")
    func plugins() {
        let page = """
            {"plugins": [
              {"name": "swift-lsp", "description": "Swift\\nlanguage server", "homepage": "https://a.b"},
              {"name": "bare"}, {"description": "nameless"}, "swift"
            ]}
            """
        #expect(items(.plugins, page).map(\.text) == ["swift-lsp: Swift language server", "bare:"])
        #expect(items(.plugins, page).map(\.link) == ["https://a.b", nil])
        let counts = """
            {"plugins": [
              {"plugin": "swift-lsp@claude-plugins-official", "unique_installs": 118419}, {"plugin": "x@y"},
              {"plugin": "z@y", "unique_installs": -1}
            ]}
            """
        #expect(items(.installs, counts).map(\.name) == ["swift-lsp"])
        #expect(items(.installs, counts).first?.installs == 118_419)
    }

    @Test("Models have a price and a day; variants and aliases of them are left out")
    func models() throws {
        let page = """
            {"data": [
              {"id": "a/quick-1", "name": "A: Quick 1", "created": 1797888342, "context_length": 1000000,
               "description": "Small.", "pricing": {"prompt": "0.0000001", "completion": "0.0000005"}},
              {"id": "a/quick-1:free", "created": 1797888342}, {"id": "~a/quick-latest", "created": 1797888342},
              {"id": "a/unknown", "created": 1797888342}, {"id": "a/undated"}
            ]}
            """
        let items = items(.models, page)
        #expect(
            items.map(\.text) == [
                "A: Quick 1 (a/quick-1), 1M context, $0.10 in and $0.50 out for a million tokens. Small.",
                "a/unknown (a/unknown), ? in and ? out for a million tokens.",
            ])
        #expect(items.first?.link == "https://openrouter.ai/a/quick-1")
        #expect(items.first?.date == Date(timeIntervalSince1970: 1_797_888_342))
    }

    @Test("A page that has changed its form reads as nothing", arguments: RadarSource.allCases)
    func otherForms(source: RadarSource) {
        let pages = [
            "", "{}", "[]", "null", "<html><body>Moved</body></html>", #"{"plugins": 1, "data": "x"}"#, "\u{FFFD}",
        ]
        #expect(pages.allSatisfy { items(source, $0).isEmpty })
    }

    @Test("Every page is fetched over https", arguments: RadarSource.allCases)
    func addresses(source: RadarSource) {
        #expect(source.address.hasPrefix("https://"))
    }

    @Test("Nothing in a page reaches a terminal as more than text, and nobody has to read a novel")
    func cleaning() {
        let page = "### December 21, 2026\n* red \u{1B}[31m text\u{7} \(String(repeating: "x", count: 900))"
        let text = items(.platform, page).first?.text
        #expect(text?.hasPrefix("red [31m text xxx") == true)
        #expect(text?.count ?? 0 <= 400)
    }
}
