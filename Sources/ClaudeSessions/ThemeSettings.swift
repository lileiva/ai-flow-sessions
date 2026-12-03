import SwiftUI
import SessionCore

/// Settings → Terminal: pick a preloaded color scheme. Saved in UserDefaults, which every
/// open terminal watches, so the change shows up right away.
struct ThemeSettings: View {
    @AppStorage(TerminalTheme.defaultsKey) private var chosen = TerminalTheme.systemId

    private let columns = [GridItem(.adaptive(minimum: 150), spacing: 12)]

    var body: some View {
        ScrollView {
            LazyVGrid(columns: columns, spacing: 12) {
                card(id: TerminalTheme.systemId, name: "Sistema (claro/oscuro)", palette: .system)
                ForEach(TerminalTheme.all) { t in card(id: t.id, name: t.name, palette: .init(t)) }
            }
            .padding(20)
        }
        .frame(width: 540, height: 460)
    }

    private func card(id: String, name: String, palette: Palette) -> some View {
        let selected = chosen == id
        return Button { chosen = id } label: {
            VStack(alignment: .leading, spacing: 6) {
                ThemePreview(palette: palette)
                Text(name).font(.callout).foregroundStyle(.primary)
            }
            .padding(6)
            .background(RoundedRectangle(cornerRadius: 10)
                .strokeBorder(selected ? Color.accentColor : .clear, lineWidth: 2))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

/// The colors a preview needs; "system" uses the dynamic text colors and Terminal.app's ANSI set.
struct Palette {
    let background, foreground: Color
    let ansi: [Color]

    init(_ t: TerminalTheme) {
        background = Color(hex: t.background)
        foreground = Color(hex: t.foreground)
        ansi = t.ansi.map(Color.init(hex:))
    }

    private init(background: Color, foreground: Color, ansi: [Color]) {
        (self.background, self.foreground, self.ansi) = (background, foreground, ansi)
    }

    static let system = Palette(
        background: Color(nsColor: .textBackgroundColor), foreground: Color(nsColor: .textColor),
        ansi: ["#000000", "#c23621", "#25bc24", "#adad27", "#492ee1", "#d338d3", "#33bbc8", "#cbcccd"]
            .map(Color.init(hex:)))
}

/// A tiny fake prompt drawn with the theme, plus its 8 normal ANSI colors.
private struct ThemePreview: View {
    let palette: Palette

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            (Text("~/proyecto ").foregroundColor(palette.ansi[4])
                + Text("main ").foregroundColor(palette.ansi[2])
                + Text("$ claude").foregroundColor(palette.foreground))
            Text("✓ tests  ✗ 1 error").foregroundColor(palette.ansi[1])
            HStack(spacing: 3) {
                ForEach(0..<8, id: \.self) { i in
                    RoundedRectangle(cornerRadius: 2).fill(palette.ansi[i]).frame(width: 12, height: 8)
                }
            }
        }
        .font(.system(size: 10, design: .monospaced))
        .lineLimit(1)
        .padding(8)
        .frame(maxWidth: .infinity, minHeight: 62, alignment: .topLeading)
        .background(palette.background, in: RoundedRectangle(cornerRadius: 6))
        .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(.separator))
    }
}
