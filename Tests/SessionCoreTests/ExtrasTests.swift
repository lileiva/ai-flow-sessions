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
}
