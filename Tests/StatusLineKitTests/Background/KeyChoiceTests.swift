import Foundation
import Testing

@testable import StatusLineKit

struct KeyChoiceTests {
    private let folder: TemporaryFolder

    init() throws { folder = try TemporaryFolder() }

    private func choice(hasKey: Bool = true, account: String? = nil) -> KeyChoice {
        KeyChoice(cache: Cache(folder: folder.url), account: account, hasKey: hasKey)
    }

    @Test("A session that goes by a plan although there is a key does not want that key")
    func declined() {
        #expect(choice().isDeclined == nil)
        // Before the first answer, nobody can say.
        choice().note(isOnPlan: nil)
        #expect(choice().isDeclined == nil)
        choice().note(isOnPlan: true)
        #expect(choice().isDeclined == true)
        choice().note(isOnPlan: nil)
        #expect(choice().isDeclined == true)
        // Somebody has thought better of it.
        choice().note(isOnPlan: false)
        #expect(choice().isDeclined == false)
    }

    @Test("Where there is no key, there is nothing to choose, and nothing is learned about one")
    func withoutKey() {
        #expect(choice(hasKey: false).isDeclined == false)
        choice(hasKey: false).note(isOnPlan: true)
        #expect(choice().isDeclined == nil)
    }

    @Test("Two accounts side by side choose for themselves")
    func accounts() {
        choice(account: "/other").note(isOnPlan: true)
        #expect(choice().isDeclined == nil)
        #expect(choice(account: "/other").isDeclined == true)
    }
}
