import Foundation
import Testing

@testable import StatusLineKit

struct DownloadTests {
    private func answer(_ output: String) -> Download.Answer? { Download.answer(in: Array(output.utf8)) }

    @Test("A page comes with the mark of its version, which may have lines of its own above it")
    func pages() {
        #expect(answer("one\ntwo\n200 W/\"abc\"") == .page(Data("one\ntwo".utf8), mark: "W/\"abc\""))
        #expect(answer("page\n200 ") == .page(Data("page".utf8), mark: nil))
        #expect(answer("\n304 \"abc\"") == .unchanged)
    }

    @Test(
        "Anything else is no page",
        arguments: ["", "page", "Not found\n404 ", "\n500 \"abc\"", "\n000 ", "page\nabc 200"])
    func noPages(output: String) {
        #expect(answer(output) == nil)
    }

    @Test("A mark goes into a header of the next request, so one that could be more than that is dropped")
    func unsafeMarks() {
        #expect(answer("page\n200 a\u{7F}b") == .page(Data("page".utf8), mark: nil))
        #expect(answer("page\n200 " + String(repeating: "a", count: 201)) == .page(Data("page".utf8), mark: nil))
    }

    @Test("Only https is used, also where a page has moved, and nothing about the user is told")
    func command() {
        let command = Download.command("https://a.b/c", mark: "\"m\"")
        #expect(command.arguments.prefix(2) == ["/usr/bin/curl", "--disable"])
        #expect(command.arguments.suffix(4) == ["--header", "If-None-Match: \"m\"", "--url", "https://a.b/c"])
        #expect(command.value(of: "--proto") == "=https")
        #expect(command.value(of: "--proto-redir") == "=https")
        #expect(command.value(of: "--user-agent") == "lowbeam")
        #expect(!Download.command("https://a.b/c", mark: nil).arguments.contains("--header"))
    }

    @Test(
        "What cannot be reached is no page, and neither is a file on this Mac",
        arguments: ["https://localhost:1/", "file:///etc/hosts"])
    func unreachable(address: String) {
        #expect(Download.get(address, mark: nil) == nil)
    }
}
