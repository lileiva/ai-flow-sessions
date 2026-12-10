import Foundation

/// Decides whether closing an embedded terminal (⌘W) deserves a confirmation.
/// Claude idle and waiting for you can be resumed later, so only real work in progress asks.
public enum CloseGuard {
    /// - Parameters:
    ///   - status: Claude's status in that terminal, if a session is running there.
    ///   - runningCommands: processes started from the terminal's shell (full paths or names).
    /// - Returns: why closing is risky, or nil to close right away.
    public static func warning(status: SessionStatus?, runningCommands: [String]) -> String? {
        let names = runningCommands.map { URL(fileURLWithPath: $0).lastPathComponent }
        switch status {
        case .working?: return "Claude está trabajando en esta terminal."
        case .blocked?: return "Claude está esperando que apruebes un permiso."
        default: break
        }
        let others = names.filter { $0 != "claude" && !$0.isEmpty }
        guard let first = others.first else { return nil }
        return "Hay un comando corriendo en esta terminal (\(first))."
    }

    /// One line per terminal that an update (which quits the app) would interrupt; nil when none.
    public static func updateWarning(busy: [(name: String, reason: String)]) -> String? {
        guard !busy.isEmpty else { return nil }
        return (["Si actualizas ahora se detendrá:"] + busy.map { "• \($0.name): \($0.reason)" })
            .joined(separator: "\n")
    }
}
