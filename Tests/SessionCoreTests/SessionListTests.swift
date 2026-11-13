import Foundation
import Testing
@testable import SessionCore

@Suite struct SessionListTests {
    func s(_ id: String, tty: String) -> Session {
        Session(id: id, cwd: "/\(id)", tty: tty, transcriptPath: "", status: .waiting,
                statusSince: Date(timeIntervalSince1970: 0))
    }

    @Test func hostedTerminalIsMatchedToItsSessionByTTY() {
        let items = SessionList.items(sessions: [s("abc", tty: "ttys020")],
                                      hosted: [HostedRef(id: "h1", tty: "ttys020")])
        #expect(items.count == 1)
        #expect(items[0].id == "host:h1")
        #expect(items[0].session?.id == "abc")
        #expect(items[0].hostedId == "h1")
    }

    @Test func hostedTerminalWithoutSessionYetIsListedAsStarting() {
        let items = SessionList.items(sessions: [], hosted: [HostedRef(id: "h1", tty: "")])
        #expect(items.map(\.id) == ["host:h1"])
        #expect(items[0].session == nil)
    }

    @Test func externalSessionsKeepTheirOwnIdAndOrder() {
        let items = SessionList.items(sessions: [s("a", tty: "ttys001"), s("b", tty: "ttys002")],
                                      hosted: [HostedRef(id: "h1", tty: "ttys002")])
        #expect(items.map(\.id) == ["a", "host:h1"])
        #expect(items[0].hostedId == nil)
    }
}
