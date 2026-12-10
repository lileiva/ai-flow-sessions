import AppKit
import SwiftTerm
import SessionCore

/// A claude process running in a terminal embedded in the app.
@MainActor
final class HostedTerminal: NSObject, LocalProcessTerminalViewDelegate {
    let id = UUID().uuidString
    let cwd: String
    let view: DropTerminalView
    private(set) var tty = ""
    var onExit: ((HostedTerminal) -> Void)?

    /// `command` (e.g. "claude --resume <id>" or "claude agents") runs first, then the shell.
    init(cwd: String, command: String?) {
        self.cwd = cwd
        view = DropTerminalView(frame: NSRect(x: 0, y: 0, width: 800, height: 500))
        super.init()
        view.processDelegate = self
        view.hostedId = id
        view.font = NSFont.monospacedSystemFont(ofSize: 13, weight: .regular)

        // A plain interactive login shell: same PATH, aliases and tools as in iTerm.
        // A restored terminal runs its command first and drops back to the shell when it exits.
        let args = command.map { ["-l", "-c", "\($0); exec zsh -l"] } ?? ["-l"]
        view.startProcess(executable: "/bin/zsh", args: args,
                          environment: Self.childEnvironment(), execName: "-zsh", currentDirectory: cwd)
        tty = Self.tty(of: view.process.shellPid)
    }

    var ref: HostedRef { HostedRef(id: id, tty: tty) }

    var projectName: String { URL(fileURLWithPath: cwd).lastPathComponent }

    func terminate() { view.process.terminate() }

    /// Hangs up everything on this terminal's tty (shell, claude and whatever they started),
    /// like closing a tab in iTerm. A plain SIGTERM is ignored by interactive zsh.
    func hangUp() {
        if !tty.isEmpty { run("/usr/bin/pkill", ["-HUP", "-t", tty]) } else { terminate() }
    }

    /// `claude agents` / `claude attach …` running in this terminal, ready to rerun on restore.
    var agentViewCommand: String? {
        let pid = view.process.shellPid
        guard pid > 0, let kids = run("/usr/bin/pgrep", ["-P", "\(pid)"]) else { return nil }
        let pids = kids.split(separator: "\n").joined(separator: ",")
        return (run("/bin/ps", ["-o", "args=", "-p", pids]) ?? "")
            .split(separator: "\n").lazy.compactMap { ClaudeCommand.restorable(psArgs: String($0)) }.first
    }

    /// Commands started directly by the shell (e.g. claude, npm), as reported by ps.
    var runningCommands: [String] {
        let pid = view.process.shellPid
        guard pid > 0, let kids = run("/usr/bin/pgrep", ["-P", "\(pid)"]) else { return [] }
        let pids = kids.split(separator: "\n").joined(separator: ",")
        return (run("/bin/ps", ["-o", "comm=", "-p", pids]) ?? "")
            .split(separator: "\n").map { $0.trimmingCharacters(in: .whitespaces) }
    }

    /// Answers Claude's permission prompt: Enter takes the highlighted default ("Yes"),
    /// Esc declines and lets you tell Claude what to do instead.
    func answerPermission(allow: Bool) {
        view.send(data: ArraySlice(Array((allow ? "\r" : "\u{1b}").utf8)))
    }

    /// Types a slash command into Claude's prompt (e.g. "/compact"). Enter goes a moment later:
    /// text and Enter arriving together look like a paste, which Claude doesn't submit.
    func runCommand(_ command: String) {
        view.send(txt: command)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { [view] in
            view.send(data: ArraySlice(Array("\r".utf8)))
        }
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
    /// Shared so the app delegate can ask about open terminals on quit.
    static let shared = TerminalHost()

    @Published private(set) var terminals: [HostedTerminal] = []
    /// Sessions that were open inside the app last time it ran.
    @Published private(set) var pendingRestore: [Restorable] = []
    /// Set while quitting so dying terminals don't wipe the restore list.
    var isTerminating = false

    private let restoreURL = FileManager.default.homeDirectoryForCurrentUser
        .appendingPathComponent(".claude-sessions/hosted.json")

    private init() {
        if let data = try? Data(contentsOf: restoreURL),
           let list = try? JSONDecoder().decode([Restorable].self, from: data) {
            pendingRestore = list
        }
    }

    /// Set by the main view: what each terminal would lose if the app quit now (name, reason).
    var workInProgress: (() -> [(name: String, reason: String)])?

    /// Set by the main view: builds the current restore list (needs the sessions it shows).
    var snapshotRestorable: (() -> [Restorable])?

    /// Saves the restore list now; called on changes, every few seconds and right before quitting.
    func saveNow() { snapshotRestorable.map { saveRestorable($0()) } }

    /// Called whenever the list changes; keeps the file current even if the app crashes.
    func saveRestorable(_ list: [Restorable]) {
        guard !isTerminating, pendingRestore.isEmpty else { return }
        try? JSONEncoder().encode(list).write(to: restoreURL, options: .atomic)
    }

    func restoreAll() -> HostedTerminal? {
        let list = pendingRestore
        pendingRestore = []
        return list.map { start(cwd: $0.cwd, command: $0.shellCommand) }.last
    }

    func discardRestore() {
        pendingRestore = []
        try? FileManager.default.removeItem(at: restoreURL)
    }

    /// Terminals still running something (claude or a command) besides the bare shell.
    var busyCount: Int {
        terminals.filter { t in
            let pid = t.view.process.shellPid
            return pid > 0 && run("/usr/bin/pgrep", ["-P", "\(pid)"]) != nil
        }.count
    }

    @discardableResult
    func start(cwd: String, resumeSessionId: String? = nil) -> HostedTerminal {
        start(cwd: cwd, command: resumeSessionId.map { "claude --resume \($0)" })
    }

    @discardableResult
    func start(cwd: String, command: String?) -> HostedTerminal {
        let t = HostedTerminal(cwd: cwd, command: command)
        t.onExit = { [weak self] t in self?.terminals.removeAll { $0 === t } }
        terminals.append(t)
        return t
    }

    func terminal(id: String) -> HostedTerminal? { terminals.first { $0.id == id } }

    /// Closes the terminal now; its row disappears without waiting for the process to die.
    func close(_ t: HostedTerminal) {
        t.onExit = nil
        terminals.removeAll { $0 === t }
        t.hangUp()
    }

    var refs: [HostedRef] { terminals.map(\.ref) }

    /// New console tab; the user cds wherever and types `claude`. Defaults to $HOME.
    func newShell(in cwd: String? = nil) -> HostedTerminal {
        start(cwd: cwd ?? FileManager.default.homeDirectoryForCurrentUser.path)
    }
}

/// Embedded terminal that accepts files dragged from Finder (or images from anywhere), like iTerm:
/// the escaped path is typed in, so Claude Code attaches images and reads files the same way.
final class DropTerminalView: LocalProcessTerminalView {
    /// Which HostedTerminal this is, so ⌘W can say which one to close.
    var hostedId = ""

    /// ⌘W closes the focused terminal (not the window), like a tab in iTerm.
    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        let mods = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        if mods == .command, event.charactersIgnoringModifiers == "w", window?.firstResponder === self {
            NotificationCenter.default.post(name: .closeTerminal, object: hostedId)
            return true
        }
        return super.performKeyEquivalent(with: event)
    }

    override init(frame: NSRect) {
        super.init(frame: frame)
        registerForDraggedTypes([.fileURL])
        applyTheme()
        // Settings writes the chosen theme to UserDefaults; every open terminal follows it live.
        themeObserver = NotificationCenter.default.addObserver(
            forName: UserDefaults.didChangeNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, self.themeId != Self.chosenThemeId else { return }
                self.applyTheme()
            }
        }
    }

    deinit { themeObserver.map(NotificationCenter.default.removeObserver) }

    private var themeObserver: NSObjectProtocol?
    private var themeId = ""

    private static var chosenThemeId: String {
        UserDefaults.standard.string(forKey: TerminalTheme.defaultsKey) ?? TerminalTheme.systemId
    }

    /// The "system" choice follows light/dark mode. SwiftTerm turns NSColor into a fixed terminal
    /// color when assigned, so the dynamic system colors must be resolved again on each change.
    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        if themeId == TerminalTheme.systemId { applyTheme() }
    }

    private func applyTheme() {
        themeId = Self.chosenThemeId
        // Background and text go first: SwiftTerm derives the 256-color palette from them.
        if let t = TerminalTheme.named(themeId) {
            nativeBackgroundColor = NSColor(t.background)
            nativeForegroundColor = NSColor(t.foreground)
            caretColor = NSColor(t.cursor)
            selectedTextBackgroundColor = NSColor(t.selection)
            installColors(t.ansi.map(TermColor.init))
        } else {
            themeId = TerminalTheme.systemId
            effectiveAppearance.performAsCurrentDrawingAppearance {
                configureNativeColors()
                caretColor = .selectedControlColor
                selectedTextBackgroundColor = NSColor.selectedTextBackgroundColor.usingColorSpace(.sRGB) ?? .selectedTextBackgroundColor
            }
            installColors(TermColor.terminalAppColors)
        }
        needsDisplay = true
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) not used") }

    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
        fileURLs(sender).isEmpty ? [] : .copy
    }

    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        let paths = fileURLs(sender).map(\.path)
        guard !paths.isEmpty else { return false }
        send(txt: DroppedPaths.text(for: paths))
        window?.makeFirstResponder(self)
        return true
    }

    private func fileURLs(_ info: NSDraggingInfo) -> [URL] {
        info.draggingPasteboard.readObjects(forClasses: [NSURL.self],
                                            options: [.urlReadingFileURLsOnly: true]) as? [URL] ?? []
    }
}
