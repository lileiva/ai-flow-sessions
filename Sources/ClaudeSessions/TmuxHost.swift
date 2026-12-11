import Foundation
import SessionCore

/// The app's tmux server: where it is, whether to use it, and small queries against it.
@MainActor
enum TmuxHost {
    /// Settings → General. On by default; only takes effect when tmux is installed.
    static let defaultsKey = "useTmux"

    /// Apps opened from Finder don't get Homebrew's PATH, so look in the usual places.
    static let path: String? = ["/opt/homebrew/bin/tmux", "/usr/local/bin/tmux", "/usr/bin/tmux"]
        .first { FileManager.default.isExecutableFile(atPath: $0) }

    static var enabled: Bool {
        path != nil && (UserDefaults.standard.object(forKey: defaultsKey) as? Bool ?? true)
    }

    /// Written on each launch so config changes in new versions apply to new servers.
    static let configPath: String = {
        let url = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".claude-sessions/tmux.conf")
        try? Tmux.config.write(to: url, atomically: true, encoding: .utf8)
        return url.path
    }()

    @discardableResult
    static func run(_ args: [String]) -> String? {
        guard let path else { return nil }
        return ClaudeSessions.run(path, ["-L", Tmux.socket] + args)
    }

    /// The app's sessions still alive (none if the server isn't running).
    static func liveSessions() -> [String] {
        Tmux.parseSessions(run(["list-sessions", "-F", "#{session_name}\t#{pane_current_path}"]) ?? "")
    }

    /// One `#{…}` value of the session's pane, e.g. pane_tty or pane_current_path.
    static func value(_ format: String, of session: String) -> String? {
        run(["display-message", "-p", "-t", session, format])?
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Scrollback above the visible screen, with colors, to show again after reattaching.
    static func history(of session: String) -> String? {
        run(["capture-pane", "-p", "-e", "-t", session, "-S", "-5000", "-E", "-1"])
    }

    static func kill(_ session: String) { run(["kill-session", "-t", session]) }
}
