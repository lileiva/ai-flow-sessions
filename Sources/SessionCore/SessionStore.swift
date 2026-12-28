import Foundation

/// Folds hook events into the current set of live sessions.
public struct SessionStore: Sendable {
    public private(set) var sessions: [String: Session] = [:]

    public init() {}

    public mutating func apply(_ e: HookEvent) {
        switch e.event {
        case "SessionEnd":
            sessions[e.sessionId] = nil
        case "SessionStart":
            // A tab hosts one claude at a time: /clear or a restart replaces the old session.
            sessions = sessions.filter { $0.value.tty != e.tty || e.tty.isEmpty }
            set(e, .waiting)
        case "UserPromptSubmit", "PostToolUse":
            set(e, .working)
        case "Stop":
            set(e, .waiting)
        case "Notification" where e.isPermissionRequest:
            set(e, .blocked)
        default:
            break
        }
    }

    public mutating func remove(ids: some Sequence<String>) {
        for id in ids { sessions[id] = nil }
    }

    public var needsYouCount: Int { sessions.values.filter(\.needsYou).count }

    public mutating func markSeen(_ id: String) {
        sessions[id]?.seen = true
    }

    /// Working sessions known to be idle since a given time. Not news to the user, so already seen.
    public mutating func settle(_ idle: [String: Date]) {
        for (id, since) in idle where sessions[id]?.status == .working {
            sessions[id]?.status = .waiting
            sessions[id]?.statusSince = since
            sessions[id]?.summary = nil
            sessions[id]?.seen = true
        }
    }

    public mutating func setSummary(_ summary: String, for id: String) {
        sessions[id]?.summary = summary
    }

    private mutating func set(_ e: HookEvent, _ status: SessionStatus) {
        var s = sessions[e.sessionId] ?? Session(id: e.sessionId, cwd: e.cwd, tty: e.tty,
                                                 transcriptPath: e.transcriptPath,
                                                 status: status, statusSince: e.timestamp)
        if !e.tty.isEmpty { s.tty = e.tty }
        if s.status != status {
            s.status = status
            s.statusSince = e.timestamp
            s.summary = nil
            s.seen = false
        }
        sessions[e.sessionId] = s
    }
}
