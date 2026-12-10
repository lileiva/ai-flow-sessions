import Foundation
import Testing
@testable import SessionCore

@Suite struct OrderingTests {
    func s(_ id: String, _ status: SessionStatus) -> Session {
        Session(id: id, cwd: "/\(id)", tty: id, transcriptPath: "", status: status,
                statusSince: Date(timeIntervalSince1970: 0))
    }

    @Test func sortsByNameOnlyIgnoringStatus() {
        let input = [s("w", .working), s("y", .waiting), s("r", .blocked)]
        let names = ["w": "web", "y": "API pagos", "r": "zeta"]
        #expect(SessionOrdering.byName(input, title: { names[$0.id]! }).map(\.id) == ["y", "w", "r"])
    }

    @Test func namesCompareLikeFinder() {
        let input = [s("b", .waiting), s("a", .waiting), s("c", .waiting), s("d", .waiting)]
        let names = ["a": "proyecto 10", "b": "proyecto 2", "c": "Árbol", "d": "abeja"]
        #expect(SessionOrdering.byName(input, title: { names[$0.id]! }).map(\.id) == ["d", "c", "b", "a"])
    }

    @Test func sameNameKeepsAStableOrder() {
        let input = [s("2", .working), s("1", .waiting)]
        #expect(SessionOrdering.byName(input, title: { _ in "x" }).map(\.id) == ["1", "2"])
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
