import AppKit
import SwiftTerm
import SwiftUI
import SessionCore

/// SwiftTerm's color type; named apart from SwiftUI.Color.
typealias TermColor = SwiftTerm.Color

private func rgb(_ hex: String) -> RGB8 { RGB8(hex: hex) ?? RGB8(r: 0, g: 0, b: 0) }

extension NSColor {
    convenience init(_ hex: String) {
        let c = rgb(hex)
        self.init(srgbRed: CGFloat(c.r) / 255, green: CGFloat(c.g) / 255, blue: CGFloat(c.b) / 255, alpha: 1)
    }
}

extension TermColor {
    convenience init(_ hex: String) {
        let c = rgb(hex)
        self.init(red8: UInt16(c.r), green8: UInt16(c.g), blue8: UInt16(c.b))
    }
}

extension SwiftUI.Color {
    init(hex: String) { self.init(nsColor: NSColor(hex)) }
}
