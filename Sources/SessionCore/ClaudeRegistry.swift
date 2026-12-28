import Foundation

/// A running Claude, from the file it keeps at ~/.claude/sessions/<pid>.json.
public struct ClaudeProcess: Equatable, Sendable {
    public let sessionId: String
    /// Set when it runs in Claude's daemon (`/fork`, `claude --bg`): its tty belongs to no tab.
    public let jobId: String?
    /// Set when this terminal's conversation moved on to that background job.
    public let parkedJobId: String?
    /// Claude's title for it; forks carry a "⑂".
    public let name: String?
    public let startedAt: Double
    /// An empty session Claude's daemon keeps warm for the next fork; nobody opened it.
    public let isSpare: Bool
    /// Since when Claude reports itself idle; nil while it works.
    public let idleSince: Date?

    public init(sessionId: String, jobId: String? = nil, parkedJobId: String? = nil, name: String? = nil,
                startedAt: Double = 0, isSpare: Bool = false, idleSince: Date? = nil) {
        (self.sessionId, self.jobId, self.parkedJobId) = (sessionId, jobId, parkedJobId)
        (self.name, self.startedAt) = (name, startedAt)
        (self.isSpare, self.idleSince) = (isSpare, idleSince)
    }

    private struct Raw: Decodable {
        let sessionId: String
        let kind: String?
        let jobId: String?
        let parkedJobId: String?
        let name: String?
        let startedAt: Double?
        let spare: Bool?
        let status: String?
        let statusUpdatedAt: Double?
    }

    public static func parse(_ data: Data) -> ClaudeProcess? {
        guard let raw = try? JSONDecoder().decode(Raw.self, from: data) else { return nil }
        return ClaudeProcess(sessionId: raw.sessionId, jobId: raw.kind == "bg" ? raw.jobId : nil,
                             parkedJobId: raw.parkedJobId, name: raw.name, startedAt: raw.startedAt ?? 0,
                             isSpare: raw.spare ?? false,
                             idleSince: raw.status == "idle"
                                 ? raw.statusUpdatedAt.map { Date(timeIntervalSince1970: $0 / 1000) } : nil)
    }
}

/// Which sessions run in the background and which terminals show them.
public struct ClaudeRegistry: Equatable, Sendable {
    private let bySession: [String: ClaudeProcess]
    /// tty → what `claude attach` was given there (a job id, or part of a name).
    let attached: [String: String]

    public init(_ processes: [ClaudeProcess] = [], attached: [String: String] = [:]) {
        // A killed Claude can leave its file behind: the newest one wins.
        bySession = Dictionary(processes.map { ($0.sessionId, $0) }) { $0.startedAt >= $1.startedAt ? $0 : $1 }
        self.attached = attached
    }

    public static func load(directory: URL, attached: [String: String]) -> ClaudeRegistry {
        let files = (try? FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)) ?? []
        return ClaudeRegistry(files.filter { $0.pathExtension == "json" }
            .compactMap { try? Data(contentsOf: $0) }.compactMap(ClaudeProcess.parse), attached: attached)
    }

    public func process(_ sessionId: String) -> ClaudeProcess? { bySession[sessionId] }

    /// The session whose terminal was left showing this background one, if any.
    public func parkedOrigin(of sessionId: String) -> String? {
        guard let job = process(sessionId)?.jobId else { return nil }
        return bySession.values.first { $0.parkedJobId == job }?.sessionId
    }

    /// Resuming a conversation that is still running would start a second copy; attach instead.
    public func openCommand(sessionId: String) -> String {
        process(sessionId)?.jobId.map(ClaudeCommand.attach) ?? "claude --resume \(sessionId)"
    }

    /// Sessions not worth a row: those replaced by the background job they went on as
    /// (when it is also listed), and the daemon's empty spares.
    public func hidden(in sessions: [Session]) -> Set<String> {
        Set(sessions.compactMap { parkedOrigin(of: $0.id) }
            + sessions.map(\.id).filter { process($0)?.isSpare == true })
    }

    /// Sessions left in the background that are idle, and since when. They never get a Stop
    /// event, so once their job is gone they would look busy forever.
    public var parkedIdle: [String: Date] {
        bySession.compactMapValues { $0.parkedJobId == nil ? nil : $0.idleSince }
    }

    func attachedSession(tty: String, in sessions: [Session]) -> Session? {
        guard let target = attached[tty] else { return nil }
        return sessions.first { s in
            guard let p = process(s.id), let job = p.jobId else { return false }
            return job == target || s.id == target || p.name == target
        }
    }
}
