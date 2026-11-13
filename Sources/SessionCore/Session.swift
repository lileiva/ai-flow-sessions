import Foundation

public enum SessionStatus: String, Sendable {
    case blocked   // waiting on a permission prompt mid-task
    case waiting   // turn finished, waiting for the user's reply
    case working
}

public struct Session: Identifiable, Equatable, Sendable {
    public let id: String
    public var cwd: String
    public var tty: String
    public var transcriptPath: String
    public var status: SessionStatus
    /// When the current status began; drives the minutes counter.
    public var statusSince: Date
    public var summary: String?
    /// You looked at it since it entered its current status (like a read email).
    public var seen = false

    public init(id: String, cwd: String, tty: String, transcriptPath: String,
                status: SessionStatus, statusSince: Date, summary: String? = nil) {
        self.id = id
        self.cwd = cwd
        self.tty = tty
        self.transcriptPath = transcriptPath
        self.status = status
        self.statusSince = statusSince
        self.summary = summary
    }

    /// Blocked always needs you; a finished turn only until you've looked at it.
    public var needsYou: Bool { status == .blocked || (status == .waiting && !seen) }

    public var projectName: String { URL(fileURLWithPath: cwd).lastPathComponent }

    public func minutes(at now: Date) -> Int {
        max(0, Int(now.timeIntervalSince(statusSince) / 60))
    }
}
