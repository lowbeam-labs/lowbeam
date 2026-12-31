import Foundation
import Testing

@testable import StatusLineKit

struct LimitKindTests {
    private func start(_ kind: LimitKind, _ period: StatusInput.Limit.Period?, end: String) throws -> String? {
        let end = try Date(end, strategy: .iso8601).timeIntervalSince1970
        let start = kind.start(of: .init(percentage: 1, resetsAt: end, period: period))
        return start.map { Date(timeIntervalSince1970: $0).formatted(.iso8601) }
    }

    @Test("A window is as long as its limit says; a month is one of the calendar")
    func starts() throws {
        #expect(try start(.fiveHour, nil, end: "2026-12-21T10:00:00Z") == "2026-12-21T05:00:00Z")
        #expect(try start(.sevenDay, nil, end: "2026-12-26T21:00:00Z") == "2026-12-19T21:00:00Z")
        #expect(try start(.spend, .daily, end: "2026-12-21T00:00:00Z") == "2026-12-20T00:00:00Z")
        #expect(try start(.spend, .weekly, end: "2026-12-21T00:00:00Z") == "2026-12-14T00:00:00Z")
        #expect(try start(.spend, .monthly, end: "2027-03-01T00:00:00Z") == "2027-02-01T00:00:00Z")
        #expect(try start(.spend, nil, end: "2027-03-01T00:00:00Z") == nil)
        #expect(LimitKind.fiveHour.start(of: .init(percentage: 1)) == nil)
    }
}
