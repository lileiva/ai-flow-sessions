import Foundation
import Testing
@testable import SessionCore

/// `/fork` and "send to background" run conversations in Claude's daemon, on ttys no tab owns.
@Suite struct BackgroundSessionTests {
    func s(_ id: String, tty: String, _ status: SessionStatus = .waiting) -> Session {
        Session(id: id, cwd: "/p", tty: tty, transcriptPath: "", status: status,
                statusSince: Date(timeIntervalSince1970: 0))
    }
    let fork = ClaudeProcess(sessionId: "fork-id", jobId: "f0", name: "Tareas ⑂")
    let job = ClaudeProcess(sessionId: "job-id", jobId: "j0", name: "Tareas")
    let parked = ClaudeProcess(sessionId: "orig", parkedJobId: "j0")

    @Test func parsesClaudesSessionFile() throws {
        let bg = #"{"pid":1,"sessionId":"a","kind":"bg","jobId":"a1","name":"X ⑂","startedAt":5}"#
        #expect(ClaudeProcess.parse(Data(bg.utf8)) == ClaudeProcess(sessionId: "a", jobId: "a1", name: "X ⑂", startedAt: 5))
        let tab = #"{"pid":2,"sessionId":"b","kind":"interactive","jobId":"zz","parkedJobId":"a1"}"#
        #expect(ClaudeProcess.parse(Data(tab.utf8)) == ClaudeProcess(sessionId: "b", parkedJobId: "a1"))
        #expect(ClaudeProcess.parse(Data("nope".utf8)) == nil)
    }

    @Test func newestProcessWinsWhenAStaleFileRemains() {
        let r = ClaudeRegistry([ClaudeProcess(sessionId: "a", startedAt: 9),
                                ClaudeProcess(sessionId: "a", jobId: "a1", startedAt: 1)])
        #expect(r.process("a")?.jobId == nil)
    }

    @Test func forkIsABackgroundRowWithNoTabToJumpTo() {
        let items = SessionList.items(sessions: [s("fork-id", tty: "ttys022"), s("x", tty: "ttys001")], hosted: [],
                                      registry: ClaudeRegistry([fork]))
        #expect(items.map(\.jobId) == ["f0", nil])
        #expect(items.map(\.tabTty) == [nil, "ttys001"])
    }

    @Test func parkedTerminalShowsTheConversationThatMovedToBackground() {
        // The original never gets a Stop, so on its own it would look "working" forever.
        let items = SessionList.items(
            sessions: [s("job-id", tty: "ttys023"), s("orig", tty: "ttys004", .working)],
            hosted: [HostedRef(id: "h", tty: "ttys004")], registry: ClaudeRegistry([parked, job]))
        #expect(items.count == 1)
        #expect(items[0].id == "host:h")
        #expect(items[0].session?.id == "job-id")
        #expect(items[0].isParked)
    }

    @Test func parkedInAnExternalTabStillJumpsToThatTab() {
        let items = SessionList.items(sessions: [s("job-id", tty: "ttys023"), s("orig", tty: "ttys004")],
                                      hosted: [], registry: ClaudeRegistry([parked, job]))
        #expect(items.map(\.id) == ["job-id"])
        #expect(items[0].tabTty == "ttys004")
    }

    @Test func parkedSessionStaysWhileItsJobIsUnknown() {
        let items = SessionList.items(sessions: [s("orig", tty: "ttys004")],
                                      hosted: [HostedRef(id: "h", tty: "ttys004")], registry: ClaudeRegistry([parked]))
        #expect(items.map { $0.session?.id } == ["orig"])
        #expect(!items[0].isParked)
    }

    @Test func terminalAttachedToAForkIsPairedWithIt() {
        let items = SessionList.items(sessions: [s("fork-id", tty: "ttys022")],
                                      hosted: [HostedRef(id: "h", tty: "ttys030")],
                                      registry: ClaudeRegistry([fork], attached: ["ttys030": "f0"]))
        #expect(items.map(\.id) == ["host:h"])
        #expect(items[0].session?.id == "fork-id")
        #expect(!items[0].isParked)
    }

    @Test func attachedTerminalsAreFoundInPs() {
        let ps = """
        ttys030  claude attach f0
        ttys031  /Users/me/.local/bin/claude attach Tareas de Linear
        ttys032  /bin/zsh -l -i -c claude attach f1; exec zsh -l
        ttys033  claude --resume abc
        ??       claude daemon run
        """
        #expect(ClaudeCommand.attached(ps: ps) == ["ttys030": "f0", "ttys031": "Tareas de Linear"])
    }

    @Test func backgroundSessionsAreAttachedNotResumed() {
        let r = ClaudeRegistry([fork, parked])
        #expect(r.openCommand(sessionId: "fork-id") == "claude attach 'f0'")
        #expect(r.openCommand(sessionId: "orig") == "claude --resume orig")
        let items = SessionList.items(sessions: [s("fork-id", tty: "ttys022")],
                                      hosted: [HostedRef(id: "h", tty: "ttys030")],
                                      registry: ClaudeRegistry([fork], attached: ["ttys030": "f0"]))
        #expect(SessionList.restorable(items) == [Restorable(command: "claude attach 'f0'", cwd: "/p")])
    }

    @Test func supersededSessionsAreOnlyThoseWhoseJobIsListed() {
        let r = ClaudeRegistry([parked, job])
        #expect(r.superseded(in: [s("orig", tty: "a"), s("job-id", tty: "b")]) == ["orig"])
        #expect(r.superseded(in: [s("orig", tty: "a")]).isEmpty)
    }

    @Test func daemonProcessesCountAsClaudeSoForksAreNotPruned() {
        // `ps -t <tty> -o comm=` for a fork, a tab, a full path and a tab where claude exited.
        #expect(ClaudeCommand.isRunning(psComm: "claude bg-spare\nengram\ncaffeinate\n"))
        #expect(ClaudeCommand.isRunning(psComm: "/bin/zsh\nclaude\nengram\n"))
        #expect(ClaudeCommand.isRunning(psComm: "/Users/me/.local/bin/claude\n"))
        #expect(!ClaudeCommand.isRunning(psComm: "/bin/zsh\nclaude-other\n"))
        #expect(!ClaudeCommand.isRunning(psComm: ""))
    }
}
