import Foundation
import Testing
@testable import SessionCore

@Suite struct TranscriptTests {
    let jsonl = """
    {"type":"user","message":{"role":"user","content":"arregla el checkout"}}
    {"type":"assistant","message":{"role":"assistant","content":[{"type":"text","text":"Voy a revisar el endpoint."},{"type":"tool_use","name":"Read"}]}}
    {"type":"user","message":{"role":"user","content":[{"type":"tool_result","content":"file contents"}]}}
    {"type":"summary","summary":"x"}
    {"type":"assistant","message":{"role":"assistant","content":[{"type":"text","text":"Listo. ¿Borro el endpoint viejo?"}]}}
    """

    @Test func extractsOnlyHumanReadableTurns() {
        let turns = Transcript.turns(fromJSONL: jsonl)
        #expect(turns.map(\.role) == [.user, .assistant, .assistant])
        #expect(turns.first?.text == "arregla el checkout")
        #expect(turns.last?.text == "Listo. ¿Borro el endpoint viejo?")
    }

    @Test func skipsInjectedSystemReminderPrompts() {
        let line = #"{"type":"user","message":{"role":"user","content":"<command-name>/clear</command-name>"}}"#
        #expect(Transcript.turns(fromJSONL: line).isEmpty)
    }
}
