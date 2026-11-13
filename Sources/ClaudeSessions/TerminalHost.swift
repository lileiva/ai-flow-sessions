import AppKit
import SwiftTerm
import SessionCore

/// A claude process running in a terminal embedded in the app.
@MainActor
final class HostedTerminal: NSObject, LocalProcessTerminalViewDelegate {
    let id = UUID().uuidString
    let cwd: String
    let view: LocalProcessTerminalView
    private(set) var tty = ""
    var onExit: ((HostedTerminal) -> Void)?

    init(cwd: String, resumeSessionId: String?) {
        self.cwd = cwd
        view = LocalProcessTerminalView(frame: NSRect(x: 0, y: 0, width: 800, height: 500))
        super.init()
        view.processDelegate = self
        view.font = NSFont.monospacedSystemFont(ofSize: 13, weight: .regular)

        // A plain interactive login shell: same PATH, aliases and tools as in iTerm.
        // Resuming runs claude first and drops back to the shell when it exits.
        let args = resumeSessionId.map { ["-l", "-c", "claude --resume \($0); exec zsh -l"] } ?? ["-l"]
        view.startProcess(executable: "/bin/zsh", args: args,
                          environment: Self.childEnvironment(), execName: "-zsh", currentDirectory: cwd)
        tty = Self.tty(of: view.process.shellPid)
    }

    var ref: HostedRef { HostedRef(id: id, tty: tty) }

    var projectName: String { URL(fileURLWithPath: cwd).lastPathComponent }

    func terminate() { view.process.terminate() }

    /// Answers Claude's permission prompt: Enter takes the highlighted default ("Yes"),
    /// Esc declines and lets you tell Claude what to do instead.
    func answerPermission(allow: Bool) {
        view.send(data: ArraySlice(Array((allow ? "\r" : "\u{1b}").utf8)))
    }

    /// If the app was launched from inside a Claude session it inherits CLAUDECODE & co;
    /// passing those on makes the embedded claude believe it is nested.
    private static func childEnvironment() -> [String] {
        var env = ProcessInfo.processInfo.environment.filter {
            !$0.key.hasPrefix("CLAUDE_CODE") && $0.key != "CLAUDECODE" && $0.key != "CLAUDE_SESSIONS_SKIP"
        }
        env["TERM"] = "xterm-256color"
        env["COLORTERM"] = "truecolor"
        env["LANG"] = env["LANG"] ?? "en_US.UTF-8"
        return env.map { "\($0.key)=\($0.value)" }
    }

    private static func tty(of pid: pid_t) -> String {
        guard pid > 0, let out = run("/bin/ps", ["-o", "tty=", "-p", "\(pid)"]) else { return "" }
        let t = out.trimmingCharacters(in: .whitespacesAndNewlines)
        return t == "??" ? "" : t
    }

    // MARK: LocalProcessTerminalViewDelegate
    nonisolated func sizeChanged(source: LocalProcessTerminalView, newCols: Int, newRows: Int) {}
    nonisolated func setTerminalTitle(source: LocalProcessTerminalView, title: String) {}
    nonisolated func hostCurrentDirectoryUpdate(source: TerminalView, directory: String?) {}
    nonisolated func processTerminated(source: TerminalView, exitCode: Int32?) {
        Task { @MainActor in self.onExit?(self) }
    }
}

/// Owns the embedded terminals. They stay alive while you switch between sessions.
@MainActor
final class TerminalHost: ObservableObject {
    @Published private(set) var terminals: [HostedTerminal] = []

    @discardableResult
    func start(cwd: String, resumeSessionId: String? = nil) -> HostedTerminal {
        let t = HostedTerminal(cwd: cwd, resumeSessionId: resumeSessionId)
        t.onExit = { [weak self] t in self?.terminals.removeAll { $0 === t } }
        terminals.append(t)
        return t
    }

    func terminal(id: String) -> HostedTerminal? { terminals.first { $0.id == id } }

    var refs: [HostedRef] { terminals.map(\.ref) }

    /// New console tab in $HOME; the user cds wherever and types `claude`.
    func newShell() -> HostedTerminal {
        start(cwd: FileManager.default.homeDirectoryForCurrentUser.path)
    }
}
