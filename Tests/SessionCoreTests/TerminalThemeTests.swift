import Testing
@testable import SessionCore

@Suite struct TerminalThemeTests {
    @Test func parsesHexColors() {
        #expect(RGB8(hex: "#282a36") == RGB8(r: 0x28, g: 0x2a, b: 0x36))
        #expect(RGB8(hex: "FFFFFF") == RGB8(r: 255, g: 255, b: 255))
        #expect(RGB8(hex: "#12345") == nil)
        #expect(RGB8(hex: "#zzzzzz") == nil)
    }

    @Test func everyThemeIsComplete() {
        #expect(TerminalTheme.all.count >= 8)
        #expect(Set(TerminalTheme.all.map(\.id)).count == TerminalTheme.all.count)
        for t in TerminalTheme.all {
            #expect(t.ansi.count == 16, "\(t.id) needs 16 ANSI colors")
            for hex in [t.background, t.foreground, t.cursor, t.selection] + t.ansi {
                #expect(RGB8(hex: hex) != nil, "\(t.id): bad color \(hex)")
            }
        }
    }

    @Test func systemIsNotATheme() {
        #expect(TerminalTheme.named("dracula")?.name == "Dracula")
        #expect(TerminalTheme.named(TerminalTheme.systemId) == nil)
        #expect(TerminalTheme.named("no-existe") == nil)
    }
}
