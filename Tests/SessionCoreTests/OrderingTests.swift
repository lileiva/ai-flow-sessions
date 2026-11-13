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

@Suite struct SeenOrderingTests {
    @Test func seenWaitingDropsBelowUnseenWaiting() {
        var seenOld = Session(id: "seen", cwd: "/a", tty: "a", transcriptPath: "", status: .waiting,
                              statusSince: Date(timeIntervalSince1970: 0))
        seenOld.seen = true
        let unseenNew = Session(id: "unseen", cwd: "/b", tty: "b", transcriptPath: "", status: .waiting,
                                statusSince: Date(timeIntervalSince1970: 500))
        let working = Session(id: "work", cwd: "/c", tty: "c", transcriptPath: "", status: .working,
                              statusSince: Date(timeIntervalSince1970: 0))
        #expect(SessionOrdering.ordered([working, seenOld, unseenNew]).map(\.id) == ["unseen", "seen", "work"])
    }
}

@Suite struct EventLogTests {
    @Test func compactKeepsOnlyLiveSessions() {
        let lines = [
            #"{"event":"Stop","session_id":"live","ts":1}"#,
            #"{"event":"Stop","session_id":"dead","ts":2}"#,
            "garbage",
        ]
        #expect(EventLog.compact(lines: lines, keeping: ["live"]) == [lines[0]])
    }
}
