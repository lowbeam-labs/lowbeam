import Testing

@testable import StatusLineKit

struct LinkTests {
    @Test(
        "Only an https address makes a link",
        arguments: [
            "http://github.com/a", "javascript:alert(1)", "file:///etc/passwd", "ssh://git@github.com/a",
            "github.com/a", "https://", "https:///path", "",
        ])
    func otherAddresses(address: String) {
        #expect(Link(address) == nil)
    }

    @Test("An address is encoded, so nothing in it can end the escape sequence early")
    func encoding() {
        #expect(Link("https://github.com/a/b/pull/1")?.address == "https://github.com/a/b/pull/1")
        #expect(Link("https://github.com/a\u{7}b\u{1B}c")?.address == "https://github.com/a%07b%1Bc")
        #expect(Link(host: "gitlab.com", path: "/a/b/機 1")?.address == "https://gitlab.com/a/b/%E6%A9%9F%201")
        #expect(Link(host: "git.xn--p1ai", path: "/a")?.address == "https://git.xn--p1ai/a")
        #expect(Link(host: "git-1.example.com", path: "/a") != nil)
    }

    @Test(
        "A host that a browser cannot open makes no link, though it may look like one",
        arguments: ["work", "github.com-work", "a.b/c", "a b.com", "é.com", ""])
    func otherHosts(host: String) {
        #expect(Link(host: host, path: "/a/b") == nil)
    }
}
