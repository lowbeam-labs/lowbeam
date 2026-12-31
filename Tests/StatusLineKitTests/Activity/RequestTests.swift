import Testing

@testable import StatusLineKit

struct RequestTests {
    private func request(_ moments: ConversationLines.Moment...) -> [Double?] {
        var request = Request()
        for moment in moments { request.follow(moment) }
        return [request.began, request.ended]
    }

    private func ending(_ moments: ConversationLines.Moment...) -> Request.Ending {
        var request = Request()
        for moment in moments { request.follow(moment) }
        return request.ending
    }

    private func answer(_ id: String, _ time: Double, isLast: Bool = false) -> ConversationLines.Moment {
        .answer(.init(id: id, time: time, tokens: 9, context: 9, isLast: isLast))
    }

    @Test("A request goes from the message to the end of the last answer, whatever comes in between")
    func simple() {
        #expect(request() == [nil, nil])
        #expect(request(.prompt(time: 1)) == [1, nil])
        #expect(
            request(.prompt(time: 1), .input(time: 5, toolUse: "t"), .compaction(time: 5), .report(of: [], time: 6))
                == [
                    1, nil,
                ])
        #expect(
            request(.prompt(time: 1), answer("a", 9, isLast: true), .end(.completed, time: 10, agents: 0)) == [1, 9])
        #expect(
            request(.prompt(time: 1), .end(.completed, time: 9, agents: 0), .end(.completed, time: 10, agents: 0)) == [
                1, 9,
            ])
        // A command that runs in the background asks for nothing, and neither does its end.
        #expect(request(.launch("a", isCommand: true, time: 1), .landing("a", isWhole: true, time: 2)) == [nil, nil])
    }

    @Test("A request ends as its first end says, and the next one is another story")
    func endings() {
        let start = ConversationLines.Moment.prompt(time: 1)
        #expect(ending(start, answer("a", 9, isLast: true), .end(.interrupted, time: 10, agents: 0)) == .completed)
        #expect(
            ending(start, .end(.interrupted, time: 9, agents: 0), .end(.completed, time: 10, agents: 0)) == .interrupted
        )
        #expect(ending(start, .end(.stopped, time: 9, agents: 0)) == .stopped)
        // Its agents have brought it to its end after all.
        #expect(
            ending(start, .end(.stopped, time: 9, agents: 2), .report(of: [], time: 20), answer("b", 25, isLast: true))
                == .completed)
        #expect(
            ending(start, .end(.stopped, time: 9, agents: 0), .prompt(time: 20), answer("b", 25, isLast: true))
                == .completed)
    }

    @Test("The last answer can have several parts, which are not another request")
    func partsOfTheLastAnswer() {
        let parts = request(
            .prompt(time: 1), answer("a", 5), answer("b", 1800, isLast: true), answer("b", 1802, isLast: true),
            .end(.completed, time: 1803, agents: 0))
        #expect(parts == [1, 1802])
        // What comes after that is one, whoever has asked for it.
        #expect(request(.prompt(time: 1), answer("a", 5, isLast: true), answer("b", 90)) == [90, nil])
    }

    @Test("A new message is a new request, also when the one before was cut off")
    func newMessage() {
        #expect(request(.prompt(time: 1), .end(.completed, time: 9, agents: 0), .prompt(time: 20)) == [20, nil])
        #expect(
            request(.prompt(time: 1), answer("a", 5), .compaction(time: 7), .prompt(time: 90_000)) == [90_000, nil])
        // What Claude Code adds itself is none.
        #expect(request(.prompt(time: 1), .input(time: 20, toolUse: nil)) == [1, nil])
        #expect(request(.input(time: 20, toolUse: nil)) == [20, nil])
    }

    /// When the user has asked for it, and when Claude has begun with it.
    private func asked(_ moments: [ConversationLines.Moment]) -> [Double?] {
        var request = Request()
        for moment in moments { request.follow(moment) }
        return [request.asked, request.began]
    }

    @Test("What was started in the background belongs to the message it was started for, however much later it ends")
    func launches() {
        let first: [ConversationLines.Moment] = [
            .prompt(time: 1), .launch("a", isCommand: true, time: 2), .launch("view", isCommand: false, time: 3),
            answer("m", 5, isLast: true),
        ]
        let later = { (moments: [ConversationLines.Moment]) in asked(first + moments) }
        #expect(later([]) == [1, 1])
        #expect(later([.landing("a", isWhole: true, time: 90), .report(of: ["a"], time: 90)]) == [1, 90])
        #expect(later([.report(of: ["x", "view"], time: 90)]) == [1, 90])
        // Something that nobody has seen begin was started for the last message, and what begins by itself for none.
        #expect(later([.report(of: ["x"], time: 90)]) == [1, 90])
        #expect(asked([.report(of: ["x"], time: 90)]) == [90, 90])
        #expect(later([.input(time: 90, toolUse: nil)]) == [90, 90])
        // Another request came in between, and another report.
        let others = [
            .prompt(time: 20), answer("n", 30, isLast: true), .report(of: ["x"], time: 40),
            answer("o", 50, isLast: true),
        ]
        #expect(later(others + [.report(of: ["a"], time: 90)]) == [1, 90])
        // An agent that is given something else to do works for the later message.
        #expect(
            later(
                [.prompt(time: 20), .launch("view", isCommand: false, time: 21), answer("n", 30, isLast: true)]
                    + [.report(of: ["view"], time: 90)]) == [20, 90])
        // While Claude is at it, a report begins nothing.
        #expect(later([.prompt(time: 20), .report(of: ["a"], time: 90)]) == [20, 20])
        // What is started after a report was asked for with the same message.
        let chain = [
            .report(of: ["a"], time: 90), .launch("b", isCommand: true, time: 91), answer("n", 92, isLast: true),
        ]
        #expect(later(chain + [.report(of: ["b"], time: 200)]) == [1, 200])
    }

    @Test("After a gap, nobody claims to know when something was asked for that may have begun in it")
    func gap() {
        let follow = { (moments: [ConversationLines.Moment]) in
            var request = Request(isAfterGap: true)
            for moment in moments { request.follow(moment) }
            return request
        }
        let start: [ConversationLines.Moment] = [
            .input(time: 5, toolUse: "t"), .launch("a", isCommand: true, time: 6), answer("m", 7, isLast: true),
        ]
        #expect(follow(start).isCut)
        #expect(follow(start).began == 5)
        #expect(follow(start).asked == nil)
        for source in ["a", "x"] {
            let later = follow(start + [.report(of: [source], time: 90)])
            #expect(later.asked == nil)
            #expect(later.began == 90)
            #expect(!later.isCut)
        }
        // After a usage limit it is still the same one.
        #expect(follow([.continuation(time: 900)]).isCut)
        #expect(follow([.input(time: 5, toolUse: "t"), .continuation(time: 900)]).began == 5)
        #expect(!follow([.prompt(time: 5), .continuation(time: 900)]).isCut)
        // What begins by itself has begun then, and with a message everything is known again.
        #expect(follow(start + [.input(time: 90, toolUse: nil)]).asked == 90)
        let known = follow([
            .prompt(time: 20), .launch("b", isCommand: true, time: 21), answer("n", 30, isLast: true),
            .report(of: ["b"], time: 90),
        ])
        #expect(known.asked == 20)
        #expect(!known.isCut)
        // This one can have been started in the gap, for an earlier message.
        #expect(follow([.prompt(time: 20), answer("n", 30, isLast: true), .report(of: ["x"], time: 90)]).asked == nil)
        #expect(!Request().isCut)
    }

    @Test("When a Stop hook sends Claude on, it is still the same request")
    func resumption() {
        var request = Request()
        for moment in [
            .prompt(time: 1), answer("m", 50, isLast: true), .resumption(time: 60),
        ] as [ConversationLines.Moment] { request.follow(moment) }
        #expect((request.began, request.asked, request.ended) == (1, 1, nil))
        request.follow(answer("n", 90, isLast: true))
        #expect((request.began, request.asked, request.ended) == (1, 1, 90))
    }

    @Test("After a usage limit, the same request goes on, however it has ended, and the time in between was no work")
    func continuation() {
        let ends: [(moments: [ConversationLines.Moment], began: Double, worked: Double)] = [
            ([.end(.stopped, time: 50, agents: 0)], 1, 99), ([answer("m", 50, isLast: true)], 1, 99),
            // Nobody has noted an end, so nobody can say how long it was at a standstill.
            ([], 1, 949),
            // A report was refused in the meantime.
            (
                [answer("m", 50, isLast: true), .report(of: ["b"], time: 60), .end(.stopped, time: 61, agents: 0)], 60,
                51
            ),
        ]
        for (moments, began, worked) in ends {
            var request = Request()
            let start: [ConversationLines.Moment] = [.prompt(time: 1), .launch("b", isCommand: true, time: 2)]
            for moment in start + moments + [.continuation(time: 900)] { request.follow(moment) }
            #expect((request.began, request.asked, request.ended) == (began, 1, nil))
            request.follow(answer("n", 950, isLast: true))
            #expect(request.completion == Completion(began: began, ended: 950, seconds: worked))
            // What was started before still belongs to it.
            request.follow(.report(of: ["b"], time: 990))
            #expect((request.began, request.asked, request.idle) == (990, 1, nil))
        }
        #expect(request(.continuation(time: 900)) == [900, nil])
    }

    // MARK: How long it takes

    @Test("It takes from its beginning to its end, and that is told when another one begins")
    func completion() {
        var request = Request()
        let ends = [
            .prompt(time: 1), answer("m", 50, isLast: true), .end(.completed, time: 51, agents: 0),
            .report(of: ["b"], time: 90), answer("n", 95, isLast: true), .round(of: "c", time: 300),
            // Whatever has not come to a good end took no time that others could be compared with.
            .end(.interrupted, time: 310, agents: 0), .prompt(time: 320), .end(.stopped, time: 330, agents: 0),
            .prompt(time: 340), .prompt(time: 350), answer("o", 360, isLast: true),
        ].map { request.follow($0) }
        #expect(
            ends.compactMap(\.self) == [
                Completion(began: 1, ended: 50, seconds: 49), Completion(began: 90, ended: 95, seconds: 5),
            ])
        #expect((ends[3]?.ended, ends[5]?.ended) == (50, 95))
        #expect(request.completion == Completion(began: 350, ended: 360, seconds: 10))
        #expect(Request().completion == nil)
        #expect(Request().seconds(at: 5) == nil)
    }

    @Test("It is not done as long as its agents are at work, or when nobody has seen it begin")
    func unknownLength() {
        var request = Request()
        for moment in [.prompt(time: 1), .end(.completed, time: 50, agents: 2)] as [ConversationLines.Moment] {
            request.follow(moment)
        }
        #expect(request.completion == nil)
        #expect(request.follow(.report(of: [], time: 80)) == nil)
        request.follow(answer("m", 90, isLast: true))
        request.follow(.end(.completed, time: 91, agents: 0))
        #expect(request.completion == Completion(began: 1, ended: 90, seconds: 89))
        var cut = Request(isAfterGap: true)
        for moment in [.input(time: 5, toolUse: "t"), answer("m", 50, isLast: true)] { cut.follow(moment) }
        #expect(cut.completion == nil)
        #expect(cut.follow(.prompt(time: 60)) == nil)
    }

    @Test("The time in which a question waits for the user was no work, however many there are at a time")
    func questions() {
        let ask = { (id: String, time: Double) in
            ConversationLines.Moment.toolUse(id: id, label: ToolLabel.question, time: time)
        }
        let reply = { (id: String, time: Double) in ConversationLines.Moment.input(time: time, toolUse: id) }
        let worked = { (moments: [ConversationLines.Moment]) in
            var request = Request()
            for moment in [.prompt(time: 0)] + moments + [answer("m", 1000, isLast: true)] { request.follow(moment) }
            return request.completion?.seconds
        }
        #expect(worked([]) == 1000)
        #expect(worked([ask("q", 100), reply("q", 300)]) == 800)
        #expect(worked([ask("q", 100), reply("q", 300), ask("r", 400), reply("r", 450)]) == 750)
        #expect(worked([ask("q", 100), ask("r", 110), reply("q", 300), reply("r", 400)]) == 700)
        // Another tool that is at work meanwhile changes nothing, and a second answer does not, either.
        let tool = ConversationLines.Moment.toolUse(id: "t", label: "Build", time: 100)
        #expect(worked([tool, ask("q", 100), reply("t", 200), reply("q", 300), reply("q", 350)]) == 800)
        #expect(worked([tool, reply("t", 200)]) == 1000)
        // One that nobody has answered belongs to the request that was cut off.
        #expect(worked([ask("q", 100), .end(.interrupted, time: 150, agents: 0), .prompt(time: 600)]) == 400)
        #expect(
            worked([ask("q", 100), .end(.stopped, time: 150, agents: 0), .continuation(time: 600), reply("q", 700)])
                == 550)
    }

    @Test("One that is cut is made whole with what was before, unless it has begun after that by itself")
    func joined() throws {
        let follow = { (moments: [ConversationLines.Moment], isAfterGap: Bool) in
            var request = Request(isAfterGap: isAfterGap)
            for moment in moments { request.follow(moment) }
            return request
        }
        let ask = ConversationLines.Moment.toolUse(id: "q", label: ToolLabel.question, time: 20)
        let first: [ConversationLines.Moment] = [.prompt(time: 1), ask, .input(time: 30, toolUse: "q")]
        let end = answer("m", 90, isLast: true)
        let later: [ConversationLines.Moment] = [
            .input(time: 40, toolUse: "t"), .toolUse(id: "r", label: ToolLabel.question, time: 50),
            .input(time: 55, toolUse: "r"), end,
        ]
        let whole = follow(later, true).joined(to: follow(first, false))
        #expect((whole.began, whole.asked, whole.ended, whole.isCut) == (1, 1, 90, false))
        #expect(whole.completion == Completion(began: 1, ended: 90, seconds: 74))
        #expect(follow([.input(time: 40, toolUse: "t")], true).joined(to: follow(first, false)).seconds(at: 61) == 50)
        // The one before was over, so this is another one that nobody has seen begin.
        let alone = follow(later, true)
        #expect(alone.joined(to: follow(first + [answer("a", 35, isLast: true)], false)) == alone)
        #expect(alone.joined(to: Request()) == alone)
        let stoppedLater: [ConversationLines.Moment] = [
            .input(time: 40, toolUse: "t"), .end(.stopped, time: 50, agents: 0), .continuation(time: 600),
        ]
        let another = follow(stoppedLater, true)
        #expect(another.joined(to: follow(first + [answer("a", 35, isLast: true)], false)) == another)
        // Nothing is missing.
        let known = follow([.prompt(time: 40), end], true)
        #expect(known.joined(to: follow(first, false)) == known)
        // The gap has ended while a usage limit was reached.
        let stopped = follow(first + [.end(.stopped, time: 35, agents: 0)], false)
        let continued = follow([.continuation(time: 600), answer("m", 620, isLast: true)], true).joined(to: stopped)
        #expect((continued.began, continued.asked) == (1, 1))
        #expect(continued.completion == Completion(began: 1, ended: 620, seconds: 44))
    }

    @Test("A round is a request of its own, which nobody has asked for before")
    func round() {
        var request = Request()
        for moment in [
            .prompt(time: 1), .schedule("c", first: 60), answer("m", 50, isLast: true), .round(of: "c", time: 60),
        ] as [ConversationLines.Moment] { request.follow(moment) }
        #expect((request.began, request.asked, request.ended) == (60, 60, nil))
        // One that was cut off with the program does not go on with it.
        request.follow(.round(of: "c", time: 90))
        #expect((request.began, request.asked, request.ended) == (90, 90, nil))
    }

    @Test("Of many launches, the oldest are forgotten, and then they count for the last message")
    func manyLaunches() {
        let many = (1...130).flatMap { number in
            [
                ConversationLines.Moment.prompt(time: Double(number)),
                .launch("\(number)", isCommand: true, time: Double(number)),
            ]
        }
        let end = ConversationLines.Moment.end(.completed, time: 400, agents: 0)
        #expect(asked(many + [end, .report(of: ["31"], time: 500)]) == [31, 500])
        #expect(asked(many + [end, .report(of: ["30"], time: 500)]) == [130, 500])
    }

    @Test("What agents report belongs to the request that has started them")
    func agents() {
        let start = ConversationLines.Moment.prompt(time: 1)
        #expect(request(start, .end(.completed, time: 9, agents: 2), .report(of: [], time: 20)) == [1, nil])
        #expect(
            request(
                start, .end(.completed, time: 9, agents: 2), .report(of: [], time: 20), answer("b", 25, isLast: true))
                == [1, 25])
        #expect(request(start, .end(.completed, time: 9, agents: 2), .prompt(time: 20)) == [20, nil])
        // A command in the background is none of them: Claude Code counts from its report.
        #expect(request(start, .end(.completed, time: 9, agents: 0), .report(of: [], time: 20)) == [20, nil])
        let later = request(
            start, .end(.completed, time: 9, agents: 2), .report(of: [], time: 20),
            .end(.completed, time: 25, agents: 0), .report(of: [], time: 30))
        #expect(later == [30, nil])
    }
}
