import Foundation

/// One line written by hooks/claude-sessions-hook.sh: the Claude Code hook payload plus tty and timestamp.
public struct HookEvent: Equatable, Sendable {
    public var event: String
    public var sessionId: String
    public var cwd: String
    public var transcriptPath: String
    public var tty: String
    public var timestamp: Date
    public var notificationType: String?
    public var message: String?

    public init(event: String, sessionId: String, cwd: String, transcriptPath: String, tty: String,
                timestamp: Date, notificationType: String? = nil, message: String? = nil) {
        self.event = event
        self.sessionId = sessionId
        self.cwd = cwd
        self.transcriptPath = transcriptPath
        self.tty = tty
        self.timestamp = timestamp
        self.notificationType = notificationType
        self.message = message
    }

    private struct Raw: Decodable {
        let event: String
        let session_id: String
        let cwd: String?
        let transcript_path: String?
        let tty: String?
        let ts: Double
        let notification_type: String?
        let message: String?
    }

    public static func parse(line: String) -> HookEvent? {
        guard let data = line.data(using: .utf8),
              let raw = try? JSONDecoder().decode(Raw.self, from: data) else { return nil }
        return HookEvent(event: raw.event, sessionId: raw.session_id, cwd: raw.cwd ?? "",
                         transcriptPath: raw.transcript_path ?? "", tty: raw.tty ?? "",
                         timestamp: Date(timeIntervalSince1970: raw.ts),
                         notificationType: raw.notification_type, message: raw.message)
    }

    /// Permission prompts block Claude mid-task; idle reminders do not change anything.
    var isPermissionRequest: Bool {
        if let type = notificationType { return type == "permission_prompt" }
        return message?.localizedCaseInsensitiveContains("permission") ?? false
    }
}
