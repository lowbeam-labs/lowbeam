import Foundation
import Testing

@testable import StatusLineKit

struct ChoiceEditorTests {
    private let folder: TemporaryFolder
    private let editor: ChoiceEditor

    init() throws {
        folder = try TemporaryFolder()
        editor = ChoiceEditor(
            file: folder.url.appending(path: "data/config.json"),
            backups: Backups(folder: folder.url.appending(path: "backups"), now: .now))
    }

    private var text: String? { try? String(contentsOf: editor.file, encoding: .utf8) }
    private var backups: [String] {
        let folder = editor.backups.folder
        let names = (try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []
        return names.compactMap { try? String(contentsOf: folder.appending(path: $0), encoding: .utf8) }.sorted()
    }

    private func write(_ text: String) throws {
        try FileManager.default.createDirectory(
            at: editor.file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(text.utf8).write(to: editor.file)
    }

    @Test("A choice is made in the file, which stays as it is otherwise, and is as usual again later")
    func setAndReset() throws {
        #expect(try editor.set("icons", to: "false") == "icons is false now.")
        #expect(text == "{\n  \"icons\": false\n}\n")
        #expect(try editor.set("palette", to: "light") == "palette is \"light\" now.")
        let own = "{ \"icons\": true,\n    \"repoNames\": {\"a\": \"b\"} }\n"
        try write(own)
        #expect(try editor.set("ICONS", to: "false") == "icons is false now.")
        #expect(text == own.replacing("true", with: "false"))
        #expect(try editor.set("lines", to: "context, limits") == "lines is \"context, limits\" now.")
        #expect(Configuration(json: Data((text ?? "").utf8)).arrangement.lines == [.context, .limits])
        #expect(
            try editor.reset(["lines", "icons"]).hasPrefix("lines is as usual: all of them in this order.\nicons is "))
        #expect(Configuration(json: Data((text ?? "").utf8)) == Configuration(repoNames: ["a": "b"]))
        #expect(backups.isEmpty)
    }

    @Test("Everything that can be seen is as usual again at once, and what Claude says stays as somebody has chosen it")
    func resetAll() throws {
        let old = #"{"icons": false, "Topics": "opus", "colour": "red", "suggestions": "off", "lines": "context"}"#
        try write(old)
        let words = try editor.reset([]).split(separator: "\n")
        #expect(words[0].hasPrefix("Everything looks as usual again. The file as it was before is /"))
        #expect(words.dropFirst() == ["What Claude says stays as it is: topics, suggestions and upgrades."])
        #expect(text == "{\n  \"topics\": \"opus\",\n  \"suggestions\": \"off\"\n}\n")
        #expect(backups == [old])
        // Once more, and nothing is different.
        #expect(try editor.reset([]).hasPrefix("Everything looks as usual again.\n") && backups == [old])
        // What makes no sense was nobody's choice.
        try write(#"{"icons": false, "topics": 5}"#)
        #expect(try editor.reset([]).split(separator: "\n").count == 1)
        #expect(text == "{}\n")
    }

    @Test("A file that nobody can read is no dead end: it is said what is wrong, and everything can be as usual again")
    func damaged() throws {
        for old in ["{", #"{"icons": false,}"#] {
            try write(old)
            #expect(editor.overview().hasPrefix(Configuration.Failure.isDamaged.description))
            #expect(editor.overview().contains("--reset makes everything look as usual instead"))
            #expect(throws: Configuration.Failure.isDamaged) { try editor.set("icons", to: "false") }
            #expect(throws: Configuration.Failure.isDamaged) { try editor.reset(["icons"]) }
            #expect(text == old)
            #expect(try editor.reset([]).contains("/lowbeam turn on the ideas"))
            #expect(text == "{}\n")
        }
        #expect(Set(backups) == ["{", #"{"icons": false,}"#])
    }

    @Test("A name that is written in another way in the file is the same choice, however often it is there")
    func otherSpelling() throws {
        try write(#"{"right side": true, "rightSide": true}"#)
        _ = try editor.reset(["rightside"])
        #expect(text == "{}")
        try write(#"{"right side": true}"#)
        _ = try editor.set("rightSide", to: "false")
        #expect(text == #"{"right side": false}"#)
    }

    @Test("What makes no sense changes nothing, and it is said what would")
    func refusals() throws {
        for (name, value, words) in [
            ("pallete", "light", #"There is no choice "pallete". There are: lines, rightSide"#),
            ("lines", "contxt", #"there is no line "contxt". It is the lines from top to bottom"#),
            ("height", "many", "has to be a number of lines"),
            ("colors", #"{"good": "blue"}"#, "has to be like #4C8DFF"),
            // Nobody could read the file with that in it.
            ("colors", ##"{"good": "#4C8DFF",}"##, "has to name colors"),
        ] {
            let failure = #expect(throws: ChoiceEditor.Failure.self) { try editor.set(name, to: value) }
            #expect(failure.map { Installer.words(for: $0).contains(words) } == true)
        }
        #expect(throws: ChoiceEditor.Failure.noSuchChoice("x")) { try editor.reset(["icons", "x"]) }
        #expect(text == nil)
    }

    @Test("Everything that can be chosen is explained, with how it is now")
    func overview() throws {
        let usual = editor.overview()
        for choice in Choice.allCases {
            #expect(usual.contains("\n\(choice.rawValue) ") && usual.contains(choice.meaning))
            #expect(usual.contains("now: as usual, " + choice.usual))
        }
        #expect(text == nil && !usual.contains("makes no sense"))
        try write(#"{"height": 5, "x": 1}"#)
        let own = editor.overview()
        #expect(own.contains("now: 5\n") && own.contains(#"This makes no sense: there is no choice "x"."#))
        // Where nothing was chosen, nothing has to be made as usual.
        try FileManager.default.removeItem(at: editor.file)
        _ = try editor.reset([])
        #expect(text == nil)
    }
}
