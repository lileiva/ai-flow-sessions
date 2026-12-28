import AppKit
import Foundation
import SessionCore

/// Tails ~/.claude-sessions/events.jsonl and keeps the session list up to date.
@MainActor
final class SessionsModel: ObservableObject {
    @Published private(set) var sessions: [Session] = []
    @Published private(set) var now = Date()
    /// Git branch/diff per working directory, refreshed in the background.
    @Published private(set) var git: [String: GitStatus] = [:]
    /// Model, effort and context use per session id, read from each transcript.
    @Published private(set) var stats: [String: TranscriptStats] = [:]
    @Published private(set) var names = SessionNames(url: FileManager.default.homeDirectoryForCurrentUser
        .appendingPathComponent(".claude-sessions/names.json"))

    /// Which sessions run in Claude's daemon (`/fork`) and which terminals show them.
    @Published private(set) var registry = SessionsModel.loadRegistry()

    private var store = SessionStore()
    private var offset: UInt64 = 0
    private var pending = ""
    private var ticks = 0
    private var summarizing: Set<String> = []
    private var notifiedBlocked: Set<String> = []
    /// Status each session had at the last publish, to spot "working → waiting".
    private var lastStatus: [String: (status: SessionStatus, since: Date)] = [:]

    /// Settings → General: notify when a session finishes its turn (on unless turned off).
    static let notifyOnFinishKey = "notifyOnFinish"
    private var notifyOnFinish: Bool { UserDefaults.standard.object(forKey: Self.notifyOnFinishKey) as? Bool ?? true }
    private var timer: Timer?

    let eventsURL = FileManager.default.homeDirectoryForCurrentUser
        .appendingPathComponent(".claude-sessions/events.jsonl")

    var needsYouCount: Int {
        let hidden = registry.hidden(in: sessions)
        return sessions.filter { $0.needsYou && !hidden.contains($0.id) }.count
    }

    nonisolated private static func loadRegistry() -> ClaudeRegistry {
        let dir = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".claude/sessions")
        return .load(directory: dir, attached: ClaudeCommand.attached(ps: run("/bin/ps", ["-axo", "tty=,args="]) ?? ""))
    }

    private func refreshRegistry() {
        Task.detached {
            let snapshot = Self.loadRegistry()
            await MainActor.run {
                if self.registry != snapshot { self.registry = snapshot }
                let before = self.store.sessions
                self.store.settle(snapshot.parkedIdle)
                if self.store.sessions != before { self.publish(notify: false) }
            }
        }
    }

    func markSeen(_ id: String) {
        guard store.sessions[id]?.seen == false else { return }
        store.markSeen(id)
        sessions = store.sessions.values.sorted { $0.id < $1.id }
    }

    /// A terminal closed from the app: drop its session now instead of waiting for the prune tick.
    func forget(_ id: String) {
        store.remove(ids: [id])
        publish(notify: false)
    }

    init() {
        readNewEvents(isReplay: true)
        timer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.tick() }
        }
    }

    private func tick() {
        now = Date()
        readNewEvents(isReplay: false)
        ticks += 1
        if ticks % 10 == 0 { pruneDeadSessions() }
        if ticks % 15 == 1 { refreshGit() }
        if ticks % 3 == 0 { refreshStats() }
        if ticks % 2 == 0 { refreshRegistry() }
    }

    private func readNewEvents(isReplay: Bool) {
        guard let handle = try? FileHandle(forReadingFrom: eventsURL) else { return }
        defer { try? handle.close() }
        let size = (try? handle.seekToEnd()) ?? 0
        if size < offset { offset = 0; store = SessionStore() }   // file was truncated/rotated
        guard size > offset else { return }
        try? handle.seek(toOffset: offset)
        let chunk = String(decoding: handle.readDataToEndOfFile(), as: UTF8.self)
        offset = size

        // Keep a partial trailing line for the next read.
        var lines = (pending + chunk).components(separatedBy: "\n")
        pending = lines.removeLast()
        for line in lines {
            guard let e = HookEvent.parse(line: line) else { continue }
            store.apply(e)
        }
        if isReplay { pruneDeadSessions(); compactIfLarge() }
        publish(notify: !isReplay)
    }

    /// Rewrites the log with only live sessions' events. A hook line appended during the
    /// few ms of the rewrite could be lost; acceptable for a startup-only cleanup.
    private func compactIfLarge() {
        guard let size = try? FileManager.default.attributesOfItem(atPath: eventsURL.path)[.size] as? UInt64,
              size > 1_000_000,
              let text = try? String(contentsOf: eventsURL, encoding: .utf8) else { return }
        let kept = EventLog.compact(lines: text.components(separatedBy: "\n"), keeping: Set(store.sessions.keys))
        let out = kept.joined(separator: "\n") + (kept.isEmpty ? "" : "\n")
        guard (try? out.write(to: eventsURL, atomically: true, encoding: .utf8)) != nil else { return }
        offset = UInt64(out.utf8.count)
        pending = ""
    }

    /// Sessions killed without SessionEnd (closed tab, crash) would otherwise stay forever.
    private func pruneDeadSessions() {
        guard let alive = TerminalJumper.ttysRunningClaude() else { return }
        let dead = store.sessions.values
            .filter { !$0.tty.isEmpty && !alive.contains($0.tty) }
            .map(\.id)
        guard !dead.isEmpty else { return }
        store.remove(ids: dead)
        publish(notify: false)
    }

    private func publish(notify: Bool) {
        sessions = store.sessions.values.sorted { $0.id < $1.id }
        refreshGit()
        refreshStats()
        for s in sessions where s.status != .working && s.summary == nil {
            summarize(s)
        }
        let blocked = Set(sessions.filter { $0.status == .blocked }.map(\.id))
        if notify {
            for s in sessions where s.status == .blocked && !notifiedBlocked.contains(s.id) {
                Notifier.post(title: "\(info(for: s).title) necesita permiso",
                              body: Transcript.lastTurns(path: s.transcriptPath, limit: 1).first?.text ?? "",
                              sessionId: s.id)
            }
        }
        notifiedBlocked = blocked
        if notify {
            for s in sessions {
                guard let prev = lastStatus[s.id],
                      FinishNotice.shouldNotify(from: prev.status, since: prev.since, to: s.status, at: s.statusSince,
                                                enabled: notifyOnFinish, appActive: NSApp.isActive) else { continue }
                Notifier.post(title: "\(info(for: s).title) terminó",
                              body: Transcript.lastTurns(path: s.transcriptPath, limit: 1).first?.text ?? "",
                              sessionId: s.id)
            }
        }
        lastStatus = Dictionary(uniqueKeysWithValues: sessions.map { ($0.id, ($0.status, $0.statusSince)) })
    }

    private func summarize(_ s: Session) {
        let key = "\(s.id)@\(s.statusSince.timeIntervalSince1970)"
        guard !summarizing.contains(key) else { return }
        summarizing.insert(key)
        let since = s.statusSince
        Task.detached {
            let summary = await Summarizer.summarize(transcriptPath: s.transcriptPath)
            await MainActor.run {
                // Drop stale results if the session moved on meanwhile.
                guard let summary, self.store.sessions[s.id]?.statusSince == since else { return }
                self.store.setSummary(summary, for: s.id)
                self.sessions = self.store.sessions.values.sorted { $0.id < $1.id }
            }
        }
    }

    private func refreshGit() {
        let dirs = Set(sessions.map(\.cwd))
        Task.detached {
            var result: [String: GitStatus] = [:]
            for dir in dirs {
                guard let branch = run("/usr/bin/git", ["-C", dir, "rev-parse", "--abbrev-ref", "HEAD"]) else { continue }
                let stat = run("/usr/bin/git", ["-C", dir, "diff", "--shortstat", "HEAD"]) ?? ""
                result[dir] = GitStatus(branch: branch, shortstat: stat)
            }
            let snapshot = result
            await MainActor.run { self.git = snapshot }
        }
    }

    private func refreshStats() {
        let paths = sessions.map { ($0.id, $0.transcriptPath) }
        Task.detached {
            var result: [String: TranscriptStats] = [:]
            for (id, path) in paths { result[id] = Transcript.stats(path: path) }
            let snapshot = result
            await MainActor.run { if self.stats != snapshot { self.stats = snapshot } }
        }
    }

    /// Windows set in ~/.claude/settings.json (modelSettings.<id>.autoCompactWindow).
    private lazy var configuredWindows: [String: Int] = {
        let url = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".claude/settings.json")
        return (try? Data(contentsOf: url)).map(ContextWindow.configured(fromSettings:)) ?? [:]
    }()

    func info(for s: Session) -> SessionInfo {
        let st = stats[s.id]
        let path = PathLabel.short(s.cwd, home: NSHomeDirectory())
        var percent: Int?
        if let model = st?.model, let used = st?.contextTokens {
            percent = ContextWindow.percent(used: used, window: ContextWindow.size(model: model, configured: configuredWindows, used: used))
        }
        let process = registry.process(s.id)
        // Forks share the folder and may copy the original's title; Claude's own name tells them apart.
        let background = process?.jobId == nil ? nil : process?.name
        let name = names.name(for: s.id) ?? registry.parkedOrigin(of: s.id).flatMap(names.name(for:))
        return SessionInfo(title: name ?? background ?? st?.customTitle ?? path, path: path,
                           model: st?.model.map(ModelName.display), effort: st?.effort, contextPercent: percent)
    }

    func rename(_ id: String, to name: String) { names.set(name, for: id) }

    func history(for s: Session, limit: Int) -> [Turn] {
        Transcript.lastTurns(path: s.transcriptPath, limit: limit)
    }
}

/// What a row or header shows about a session beyond its status.
struct SessionInfo: Equatable {
    /// Your name for it, Claude's /rename title, or the folder with its parent.
    let title: String
    let path: String
    let model: String?
    let effort: String?
    let contextPercent: Int?

    var hasCustomTitle: Bool { title != path }
}
