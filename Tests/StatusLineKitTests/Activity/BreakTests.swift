import Testing

@testable import StatusLineKit

struct BreakTests {
    private let rest = Break(began: 100, ended: 200, isIdle: true)

    @Test("It lies between two moments with the part that both have in common")
    func overlap() {
        #expect(rest.length == 100)
        #expect(rest.seconds(from: 0, to: 900) == 100)
        #expect(rest.seconds(from: 150, to: 900) == 50 && rest.seconds(from: 0, to: 150) == 50)
        #expect(rest.seconds(from: 0, to: 100) == 0 && rest.seconds(from: 200, to: 900) == 0)
        #expect(rest.seconds(from: 150, to: .infinity) == 50)
    }

    @Test("Two that meet are one, and it is only idle when both are")
    func joined() {
        let later = Break(began: 200, ended: 300, isIdle: true)
        #expect(later.joined(to: rest) == Break(began: 100, ended: 300, isIdle: true))
        #expect(Break(began: 201, ended: 300, isIdle: true).joined(to: rest) == nil)
        let inside = Break(began: 50, ended: 150, isIdle: false)
        #expect(inside.joined(to: rest) == Break(began: 50, ended: 200, isIdle: false))
    }
}
