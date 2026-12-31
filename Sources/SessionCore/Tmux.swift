import Foundation

/// Embedded terminals can run inside tmux, on a server of the app's own, so they outlive the
/// app: quitting, updating or a crash only disconnects the window, and the next launch reattaches.
public enum Tmux {
    /// `tmux -L`: a separate server, so the user's own tmux sessions and .tmux.conf are untouched.
    public static let socket = "ai-flow-sessions"
    static let prefix = "afs-"

    public static func sessionName(hostedId: String) -> String { prefix + hostedId }

    public static func hostedId(session: String) -> String? {
        session.hasPrefix(prefix) ? String(session.dropFirst(prefix.count)) : nil
    }

    /// tmux kept invisible: no status bar, no prefix key (Ctrl-b stays Claude's), Esc
    /// delivered at once (it answers permission prompts), and no alternate screen so output
    /// scrolls into the terminal's own scrollback.
    public static let config = """
    set -g prefix None
    unbind-key C-b
    set -g status off
    set -sg escape-time 0
    set -g mouse off
    set -g history-limit 50000
    set -g default-terminal "xterm-256color"
    set -ga terminal-overrides ",xterm-256color:Tc:smcup@:rmcup@"
    set -s terminal-features[100] "xterm-256color:hyperlinks"
    set -g allow-passthrough on
    set -g focus-events on
    set -g set-clipboard on
    set -g window-size latest
    set -g exit-empty on

    """

    /// The config's hyperlinks line for a server already running, which never rereads the
    /// config: lets the URL behind a link's text through. Applies to clients attached afterwards.
    public static let enableHyperlinksArgs =
        ["set", "-s", "terminal-features[100]", "xterm-256color:hyperlinks"]

    /// Creates the session or, if it is still alive, attaches to it (`-A`); the command only
    /// runs when it is created.
    public static func newSessionArgs(config: String, session: String, cwd: String, command: String?) -> [String] {
        ["-L", socket, "-f", config, "new-session", "-A", "-s", session, "-c", cwd, "--", "/bin/zsh"]
            + shellArgs(command: command)
    }

    /// zsh's arguments for a terminal: a login shell, as in iTerm. A command (e.g. "claude
    /// --resume …") runs first in an interactive one (`-i`), so ~/.zshrc and the PATH it sets
    /// load before it; then the terminal drops back to the shell.
    public static func shellArgs(command: String?) -> [String] {
        command.map { ["-l", "-i", "-c", "\($0); exec zsh -l"] } ?? ["-l"]
    }

    /// Only the name: without a UTF-8 locale tmux prints a tab in -F as "_", gluing fields.
    public static let listSessionsArgs = ["list-sessions", "-F", "#{session_name}"]

    /// The app's sessions from `tmux list-sessions` (anything after a tab is ignored).
    public static func parseSessions(_ out: String) -> [String] {
        out.split(separator: "\n").compactMap { line in
            let name = String(line.split(separator: "\t", maxSplits: 1).first ?? "")
            return hostedId(session: name) == nil ? nil : name
        }
    }
}

/// What to do at launch with the saved terminals and the tmux sessions still alive.
public enum RestorePlan {
    /// Live sessions reattach at once (saved order first, then any others, e.g. after a crash
    /// lost the list); saved terminals whose session is gone wait for "Retomar".
    public static func make(saved: [Restorable], live: [String]) -> (attach: [String], pending: [Restorable]) {
        let liveSet = Set(live)
        let known = saved.compactMap(\.tmuxSession).filter(liveSet.contains)
        let attach = known + live.filter { !known.contains($0) }.sorted()
        let pending = saved.filter { $0.tmuxSession.map { !liveSet.contains($0) } ?? true }
        return (attach, pending)
    }
}
