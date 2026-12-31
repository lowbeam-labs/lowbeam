import Testing

@testable import StatusLineKit

struct CommandClockTests {
    @Test("A command takes from its launch to the first word of its end, also when that comes later")
    func durations() {
        var clock = CommandClock()
        #expect(
            clock.follow([.launch("a", isCommand: true, time: 10), .launch("b", isCommand: true, time: 20)]).isEmpty)
        #expect(clock.began == ["a": 10, "b": 20])
        let ends = clock.follow([
            .landing("b", isWhole: true, time: 50), .landing("b", isWhole: true, time: 90),
            .landing("an agent", isWhole: true, time: 91), .prompt(time: 95),
        ])
        #expect(ends.map(\.ended) == [50])
        #expect(ends.map(\.seconds) == [30])
        #expect(clock.began == ["a": 10])
        // The clock of the Mac was set back.
        #expect(clock.follow([.landing("a", isWhole: true, time: 5)]).map(\.seconds) == [0])
    }

    @Test("What the user has stopped is over, but says nothing about how long such a command takes")
    func stopped() {
        var clock = CommandClock()
        #expect(
            clock.follow([.launch("a", isCommand: true, time: 10), .landing("a", isWhole: false, time: 20)]).isEmpty)
        #expect(clock.began.isEmpty)
    }

    @Test("It is known whether one of them went on after a moment")
    func atWork() {
        var clock = CommandClock()
        #expect(!clock.isAtWork(after: 0))
        for (command, start, end) in [("a", 10.0, 50.0), ("b", 20, 40)] {
            _ = clock.follow([.launch(command, isCommand: true, time: start)])
            #expect(clock.isAtWork(after: 100))
            _ = clock.follow([.landing(command, isWhole: command == "a", time: end)])
            #expect((clock.isAtWork(after: 30), clock.isAtWork(after: 60)) == (true, false))
        }
        #expect(clock.isAtWork(after: 45))
        // What else ends in the background is none of its business.
        _ = clock.follow([.landing("an agent", isWhole: true, time: 90)])
        #expect(!clock.isAtWork(after: 60))
    }

    @Test("Agents are timed elsewhere")
    func agents() {
        var clock = CommandClock()
        #expect(
            clock.follow([.launch("a", isCommand: false, time: 10), .landing("a", isWhole: true, time: 50)]).isEmpty)
        #expect(clock.began.isEmpty)
    }

    @Test("Of many whose end nobody hears of, the oldest are forgotten")
    func limit() {
        var clock = CommandClock()
        _ = clock.follow((1...130).map { .launch("\($0)", isCommand: true, time: Double($0)) })
        #expect(clock.began.count == 100)
        #expect(clock.began.values.min() == 31)
    }
}
