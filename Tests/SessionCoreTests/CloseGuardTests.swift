import Testing
@testable import SessionCore

@Suite struct CloseGuardTests {
    @Test func idleShellClosesWithoutAsking() {
        #expect(CloseGuard.warning(status: nil, runningCommands: []) == nil)
    }

    @Test func claudeWaitingForYouClosesWithoutAsking() {
        #expect(CloseGuard.warning(status: .waiting, runningCommands: ["claude"]) == nil)
    }

    @Test func claudeWorkingOrBlockedAsks() {
        #expect(CloseGuard.warning(status: .working, runningCommands: ["claude"]) != nil)
        #expect(CloseGuard.warning(status: .blocked, runningCommands: ["claude"]) != nil)
    }

    @Test func otherCommandRunningAsksAndNamesIt() {
        let w = CloseGuard.warning(status: nil, runningCommands: ["/opt/homebrew/bin/npm"])
        #expect(w?.contains("npm") == true)
    }
}

@Suite struct UpdateGuardTests {
    @Test func listsEachTerminalThatWouldBeInterrupted() {
        #expect(CloseGuard.updateWarning(busy: []) == nil)
        let text = CloseGuard.updateWarning(busy: [("web", "Claude está trabajando en esta terminal."),
                                                   ("api", "Hay un comando corriendo en esta terminal (npm).")])
        #expect(text == """
        Si actualizas ahora se detendrá:
        • web: Claude está trabajando en esta terminal.
        • api: Hay un comando corriendo en esta terminal (npm).
        """)
    }
}
