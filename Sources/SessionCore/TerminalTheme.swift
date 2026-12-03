import Foundation

/// An sRGB color with 8-bit channels, read from "#rrggbb".
public struct RGB8: Equatable, Sendable {
    public let r, g, b: UInt8

    public init(r: UInt8, g: UInt8, b: UInt8) { (self.r, self.g, self.b) = (r, g, b) }

    public init?(hex: String) {
        let s = hex.hasPrefix("#") ? String(hex.dropFirst()) : hex
        guard s.count == 6, let v = UInt32(s, radix: 16) else { return nil }
        self.init(r: UInt8(v >> 16 & 0xff), g: UInt8(v >> 8 & 0xff), b: UInt8(v & 0xff))
    }
}

/// A preloaded color scheme for the embedded terminals: background, text, cursor,
/// selection and the 16 ANSI colors (8 normal, then 8 bright) that programs draw with.
public struct TerminalTheme: Identifiable, Equatable, Sendable {
    public let id: String
    public let name: String
    public let background, foreground, cursor, selection: String
    public let ansi: [String]

    /// UserDefaults key holding the chosen theme id.
    public static let defaultsKey = "terminalTheme"
    /// Not a theme: follow the system's light/dark text colors.
    public static let systemId = "system"

    public static func named(_ id: String) -> TerminalTheme? { all.first { $0.id == id } }

    public static let all: [TerminalTheme] = [
        TerminalTheme(id: "dracula", name: "Dracula",
                      background: "#282a36", foreground: "#f8f8f2", cursor: "#f8f8f2", selection: "#44475a",
                      ansi: ["#21222c", "#ff5555", "#50fa7b", "#f1fa8c", "#bd93f9", "#ff79c6", "#8be9fd", "#f8f8f2",
                             "#6272a4", "#ff6e6e", "#69ff94", "#ffffa5", "#d6acff", "#ff92df", "#a4ffff", "#ffffff"]),
        TerminalTheme(id: "one-dark", name: "One Dark",
                      background: "#282c34", foreground: "#abb2bf", cursor: "#528bff", selection: "#3e4451",
                      ansi: ["#282c34", "#e06c75", "#98c379", "#e5c07b", "#61afef", "#c678dd", "#56b6c2", "#abb2bf",
                             "#5c6370", "#e06c75", "#98c379", "#e5c07b", "#61afef", "#c678dd", "#56b6c2", "#ffffff"]),
        TerminalTheme(id: "tokyo-night", name: "Tokyo Night",
                      background: "#1a1b26", foreground: "#c0caf5", cursor: "#c0caf5", selection: "#33467c",
                      ansi: ["#15161e", "#f7768e", "#9ece6a", "#e0af68", "#7aa2f7", "#bb9af7", "#7dcfff", "#a9b1d6",
                             "#414868", "#f7768e", "#9ece6a", "#e0af68", "#7aa2f7", "#bb9af7", "#7dcfff", "#c0caf5"]),
        TerminalTheme(id: "catppuccin-mocha", name: "Catppuccin Mocha",
                      background: "#1e1e2e", foreground: "#cdd6f4", cursor: "#f5e0dc", selection: "#585b70",
                      ansi: ["#45475a", "#f38ba8", "#a6e3a1", "#f9e2af", "#89b4fa", "#f5c2e7", "#94e2d5", "#bac2de",
                             "#585b70", "#f38ba8", "#a6e3a1", "#f9e2af", "#89b4fa", "#f5c2e7", "#94e2d5", "#a6adc8"]),
        TerminalTheme(id: "nord", name: "Nord",
                      background: "#2e3440", foreground: "#d8dee9", cursor: "#d8dee9", selection: "#434c5e",
                      ansi: ["#3b4252", "#bf616a", "#a3be8c", "#ebcb8b", "#81a1c1", "#b48ead", "#88c0d0", "#e5e9f0",
                             "#4c566a", "#bf616a", "#a3be8c", "#ebcb8b", "#81a1c1", "#b48ead", "#8fbcbb", "#eceff4"]),
        TerminalTheme(id: "gruvbox-dark", name: "Gruvbox Dark",
                      background: "#282828", foreground: "#ebdbb2", cursor: "#ebdbb2", selection: "#504945",
                      ansi: ["#282828", "#cc241d", "#98971a", "#d79921", "#458588", "#b16286", "#689d6a", "#a89984",
                             "#928374", "#fb4934", "#b8bb26", "#fabd2f", "#83a598", "#d3869b", "#8ec07c", "#ebdbb2"]),
        TerminalTheme(id: "monokai", name: "Monokai",
                      background: "#272822", foreground: "#f8f8f2", cursor: "#f8f8f0", selection: "#49483e",
                      ansi: ["#272822", "#f92672", "#a6e22e", "#f4bf75", "#66d9ef", "#ae81ff", "#a1efe4", "#f8f8f2",
                             "#75715e", "#f92672", "#a6e22e", "#f4bf75", "#66d9ef", "#ae81ff", "#a1efe4", "#f9f8f5"]),
        TerminalTheme(id: "solarized-dark", name: "Solarized Dark",
                      background: "#002b36", foreground: "#839496", cursor: "#93a1a1", selection: "#073642",
                      ansi: ["#073642", "#dc322f", "#859900", "#b58900", "#268bd2", "#d33682", "#2aa198", "#eee8d5",
                             "#002b36", "#cb4b16", "#586e75", "#657b83", "#839496", "#6c71c4", "#93a1a1", "#fdf6e3"]),
        TerminalTheme(id: "solarized-light", name: "Solarized Light",
                      background: "#fdf6e3", foreground: "#657b83", cursor: "#586e75", selection: "#eee8d5",
                      ansi: ["#073642", "#dc322f", "#859900", "#b58900", "#268bd2", "#d33682", "#2aa198", "#eee8d5",
                             "#002b36", "#cb4b16", "#586e75", "#657b83", "#839496", "#6c71c4", "#93a1a1", "#fdf6e3"]),
        TerminalTheme(id: "github-light", name: "GitHub Light",
                      background: "#ffffff", foreground: "#24292f", cursor: "#0969da", selection: "#b6e3ff",
                      ansi: ["#24292f", "#cf222e", "#116329", "#4d2d00", "#0969da", "#8250df", "#1b7c83", "#6e7781",
                             "#57606a", "#a40e26", "#1a7f37", "#633c01", "#218bff", "#a475f9", "#3192aa", "#8c959f"]),
    ]
}
