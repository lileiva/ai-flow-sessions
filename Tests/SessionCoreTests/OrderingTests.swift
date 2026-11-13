import Foundation
import Testing
@testable import SessionCore

@Suite struct OrderingTests {
    func s(_ id: String, _ status: SessionStatus, since: Double) -> Session {
        Session(id: id, cwd: "/\(id)", tty: id, transcriptPath: "", status: status,
                statusSince: Date(timeIntervalSince1970: since))
    }

    @Test func blockedThenWaitingThenWorking() {
        let input = [s("w", .working, since: 0), s("y", .waiting, since: 0), s("r", .blocked, since: 50)]
        #expect(SessionOrdering.ordered(input).map(\.id) == ["r", "y", "w"])
    }

    @Test func longestWaitingFirstWithinGroup() {
        let input = [s("new", .waiting, since: 300), s("old", .waiting, since: 100), s("mid", .waiting, since: 200)]
        #expect(SessionOrdering.ordered(input).map(\.id) == ["old", "mid", "new"])
    }
}
