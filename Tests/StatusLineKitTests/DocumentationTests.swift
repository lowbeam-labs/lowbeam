import Foundation
import Testing

@testable import StatusLineKit

struct DocumentationTests {
    private static let folder = URL(filePath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        .deletingLastPathComponent()

    private func text(_ path: String) throws -> String {
        try String(contentsOf: Self.folder.appending(path: path), encoding: .utf8)
    }

    @Test("The example in the README is what the program shows")
    func example() throws {
        let example = try #require(try text("README.md").split(separator: "```\n").dropFirst().first)
        let lines = try Scenario.named("Full data, on pace").lines(columns: 146).map { line in
            line.text.replacing(/\ +$/, with: "")
        }
        #expect(example.split(separator: "\n").map(String.init) == lines)
    }

    @Test("The README names the oldest Claude Code that the installer takes")
    func requirement() throws {
        #expect(try text("README.md").contains(Installer.oldestClaudeCode + " or later"))
    }

    @Test("The README names everything that can be chosen, and its example is one that makes sense")
    func choices() throws {
        let readme = try text("README.md")
        for choice in Choice.allCases { #expect(readme.contains("\n| `\(choice.rawValue)` | ")) }
        for name in LineName.allCases { #expect(readme.contains("`\(name.rawValue)`")) }
        for name in Palette.Name.allCases {
            #expect(readme.matches(of: /`([A-Za-z]+)`/).contains { Palette.Name.named(String($0.1)) == name })
        }
        let example = try #require(
            readme.split(separator: "```json\n").dropFirst().first?.split(separator: "```").first)
        let configuration = Configuration(json: Data(example.utf8))
        #expect(configuration.mistakes.isEmpty && configuration.arrangement.lines?.count == 7)
    }

    @Test("The line that installs it is the same everywhere, and gets the installer and the program from one release")
    func oneLine() throws {
        let release = "https://github.com/lowbeam-labs/lowbeam/releases/latest/download/"
        let line = "curl -fsSL \(release)install.sh | zsh"
        let installer = try text("install.sh")
        #expect(try text("README.md").contains("```sh\n\(line)\n```"))
        #expect(installer.contains("#   \(line)\n"))
        #expect(installer.contains("release=\(release)lowbeam.zip\n"))
    }

    @Test(
        "Every link from one page to another leads somewhere",
        arguments: ["README.md", "CONTRIBUTING.md", "SECURITY.md", "docs/guide.md", "docs/how-it-works.md"])
    func links(page: String) throws {
        let folder = page.split(separator: "/").dropLast().map { $0 + "/" }.joined()
        let links = try text(page).matches(of: /\]\((?!https:)([^)#\s]*)#?([^)\s]*)\)/)
        #expect(!links.isEmpty)
        for link in links {
            let (path, section) = (String(link.1), String(link.2))
            let target = path.isEmpty ? page : folder + path
            let content = try #require(try? text(target), "\(page) names \(target)")
            // GitHub makes the name of a section from its heading.
            let sections = content.matches(of: /(?m)^#+ (.+)$/).map { heading in
                heading.1.lowercased().filter { $0.isLetter || $0.isNumber || " -".contains($0) }
                    .replacing(" ", with: "-")
            }
            #expect(section.isEmpty || sections.contains(section), "\(page) names \(target)#\(section)")
        }
    }
}
