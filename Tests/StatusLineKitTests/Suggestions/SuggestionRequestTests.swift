import Foundation
import Testing

@testable import StatusLineKit

struct SuggestionRequestTests {
    @Test("The run can read and search files where there is a codebase, for a limited amount of money")
    func run() {
        let command = SuggestionRequest.run(model: "haiku", readsFiles: true).command(program: "")
        #expect(command.value(of: "--tools") == "Read,Grep,Glob")
        #expect(command.value(of: "--max-budget-usd").flatMap(Double.init) == 0.5)
        #expect(command.value(of: "--model") == "haiku")
        #expect(
            SuggestionRequest.run(model: "haiku", readsFiles: false).command(program: "").value(of: "--tools") == "")
    }

    @Test("What the user wants to be kept in mind is passed on")
    func rules() {
        let prompt = SuggestionRequest.prompt(readsFiles: true, rules: "- No leash.", messages: [], avoiding: [])
        #expect(prompt.hasSuffix("<keep_in_mind>\n- No leash.\n</keep_in_mind>"))
    }

    @Test func formerSuggestionsAreNamedSoThatNoneComesBack() {
        let first = SuggestionRequest.prompt(readsFiles: true, rules: nil, messages: [], avoiding: [])
        let next = SuggestionRequest.prompt(
            readsFiles: true, rules: nil, messages: [], avoiding: ["alerts", "reports"])
        #expect(!first.contains("suggested before"))
        #expect(next.hasPrefix(first))
        #expect(next.hasSuffix("suggested before. Suggest something different from all of them:\n- alerts\n- reports"))
    }

    @Test(
        "What was said is passed on, and the task says what it is for",
        arguments: zip([true, false], ["go by the messages below instead", "Find out from the messages"]))
    func messages(readsFiles: Bool, task: String) {
        let prompt = SuggestionRequest.prompt(
            readsFiles: readsFiles, rules: nil, messages: ["User: a rain map", "Claude: Sure."], avoiding: ["alerts"])
        #expect(prompt.contains(task))
        #expect(prompt.hasSuffix("\n<messages>\nUser: a rain map\nClaude: Sure.\n</messages>"))
    }

    @Test("Without any messages, a project that was just created gets none, whatever it is called")
    func newProject() {
        let prompt = SuggestionRequest.prompt(readsFiles: true, rules: nil, messages: [], avoiding: [])
        #expect(prompt.contains("answer with an empty suggestion and stop, whatever its name may promise"))
        #expect(!prompt.contains("<messages>"))
    }
}
