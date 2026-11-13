import Testing
@testable import SessionCore

@Suite struct DroppedPathTests {
    @Test func plainPathIsUnchanged() {
        #expect(DroppedPaths.text(for: ["/Users/me/a.png"]) == "/Users/me/a.png ")
    }

    @Test func spacesAndShellCharsAreBackslashEscaped() {
        #expect(DroppedPaths.text(for: ["/Users/me/Captura de pantalla (1).png"])
                == #"/Users/me/Captura\ de\ pantalla\ \(1\).png "#)
        #expect(DroppedPaths.escape("it's&$x") == #"it\'s\&\$x"#)
    }

    @Test func multipleFilesAreSpaceSeparated() {
        #expect(DroppedPaths.text(for: ["/a b", "/c"]) == #"/a\ b /c "#)
    }
}
