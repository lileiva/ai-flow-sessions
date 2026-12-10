import Foundation
import Testing
@testable import SessionCore

@Suite struct GitStatusTests {
    @Test func parsesShortstat() {
        let g = GitStatus(branch: "feat/checkout\n", shortstat: " 3 files changed, 120 insertions(+), 30 deletions(-)\n")
        #expect(g.branch == "feat/checkout")
        #expect(g.added == 120)
        #expect(g.removed == 30)
        #expect(g.label == "feat/checkout · +120 −30")
    }

    @Test func cleanTreeShowsOnlyBranch() {
        let g = GitStatus(branch: "main", shortstat: "")
        #expect(g.label == "main")
    }

    @Test func onlyInsertions() {
        let g = GitStatus(branch: "main", shortstat: " 1 file changed, 4 insertions(+)")
        #expect(g.added == 4)
        #expect(g.removed == 0)
    }
}

@Suite struct SearchTests {
    let turns = [
        Turn(role: .user, text: "arregla el checkout"),
        Turn(role: .assistant, text: "Revisé el endpoint de pagos y el cálculo del IVA estaba mal redondeado en el carrito."),
    ]

    @Test func snippetAroundMatchCaseInsensitive() throws {
        let s = try #require(Transcript.snippet(in: turns, matching: "iva", radius: 15))
        #expect(s.contains("IVA"))
        #expect(s.hasPrefix("…"))
    }

    @Test func noMatchNoSnippet() {
        #expect(Transcript.snippet(in: turns, matching: "kubernetes", radius: 10) == nil)
    }

    @Test func cwdFromTranscript() {
        let jsonl = """
        {"type":"summary","summary":"x"}
        {"type":"user","cwd":"/Users/me/code/landing","message":{"role":"user","content":"hola"}}
        """
        #expect(Transcript.cwd(fromJSONL: jsonl) == "/Users/me/code/landing")
    }
}

@Suite struct RestoreTests {
    @Test func onlyHostedItemsWithASessionAreRestorable() {
        let s = Session(id: "abc", cwd: "/p", tty: "t1", transcriptPath: "", status: .waiting,
                        statusSince: Date(timeIntervalSince1970: 0))
        let ext = Session(id: "ext", cwd: "/q", tty: "t2", transcriptPath: "", status: .waiting,
                          statusSince: Date(timeIntervalSince1970: 0))
        let items = SessionList.items(sessions: [s, ext],
                                      hosted: [HostedRef(id: "h1", tty: "t1"), HostedRef(id: "h2", tty: "")])
        #expect(SessionList.restorable(items) == [Restorable(sessionId: "abc", cwd: "/p")])
    }

    @Test func agentViewTerminalsComeBackWithTheirCommand() {
        let items = SessionList.items(sessions: [], hosted: [HostedRef(id: "h1", tty: "t1"), HostedRef(id: "h2", tty: "t2")])
        let list = SessionList.restorable(items, commands: ["h1": "claude agents"], cwds: ["h1": "/p", "h2": "/q"])
        #expect(list == [Restorable(command: "claude agents", cwd: "/p")])
        #expect(list.first?.shellCommand == "claude agents")
        #expect(Restorable(sessionId: "abc", cwd: "/p").shellCommand == "claude --resume abc")
    }

    @Test func oldRestoreFilesStillLoad() throws {
        let json = #"[{"cwd":"/p","sessionId":"abc"}]"#
        let list = try JSONDecoder().decode([Restorable].self, from: Data(json.utf8))
        #expect(list == [Restorable(sessionId: "abc", cwd: "/p")])
    }
}

@Suite struct ClaudeCommandTests {
    @Test func agentViewIsRestorableWithItsOptions() {
        #expect(ClaudeCommand.restorable(psArgs: "/Users/me/.local/bin/claude agents") == "claude agents")
        #expect(ClaudeCommand.restorable(psArgs: "claude agents --cwd /Users/me/plugins/ai-flow")
                == "claude agents '--cwd' '/Users/me/plugins/ai-flow'")
    }

    @Test func attachKeepsTheWholeNameAsOneArgument() {
        #expect(ClaudeCommand.restorable(psArgs: "claude attach icm-architect ai-flow comparison")
                == "claude attach 'icm-architect ai-flow comparison'")
        #expect(ClaudeCommand.restorable(psArgs: "claude attach it's") == #"claude attach 'it'\''s'"#)
    }

    @Test func otherCommandsAreNotRestorable() {
        #expect(ClaudeCommand.restorable(psArgs: "claude") == nil)
        #expect(ClaudeCommand.restorable(psArgs: "claude --resume abc") == nil)
        #expect(ClaudeCommand.restorable(psArgs: "npm run agents") == nil)
        #expect(ClaudeCommand.restorable(psArgs: "claude attach") == nil)
    }
}
