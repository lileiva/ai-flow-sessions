import Foundation

/// A terminal running inside the app. `tty` is empty until the process has started.
public struct HostedRef: Equatable, Sendable {
    public let id: String
    public let tty: String
    public init(id: String, tty: String) { self.id = id; self.tty = tty }
}

/// One row of the sidebar: an external session (iTerm/Terminal), a hosted terminal, or both.
public struct ListItem: Identifiable, Equatable, Sendable {
    public let id: String
    public let session: Session?
    public let hostedId: String?
}

public enum SessionList {
    /// Keeps the order of `sessions`; hosted terminals with no session yet go last.
    /// Hosted rows use a stable "host:" id so selection survives the session appearing.
    public static func items(sessions: [Session], hosted: [HostedRef]) -> [ListItem] {
        var unmatched = hosted
        var items = sessions.map { s -> ListItem in
            if let i = unmatched.firstIndex(where: { !$0.tty.isEmpty && $0.tty == s.tty }) {
                let h = unmatched.remove(at: i)
                return ListItem(id: "host:\(h.id)", session: s, hostedId: h.id)
            }
            return ListItem(id: s.id, session: s, hostedId: nil)
        }
        items += unmatched.map { ListItem(id: "host:\($0.id)", session: nil, hostedId: $0.id) }
        return items
    }
}

/// A terminal that was open inside the app and comes back on the next launch: a Claude session
/// (`claude --resume`) or Claude's agent view (`claude agents`, `claude attach …`), whose
/// background agents keep running while the app is closed.
public struct Restorable: Codable, Equatable, Sendable {
    public let sessionId: String?
    public let command: String?
    public let cwd: String
    /// The tmux session it ran in, if any: reattached when still alive, else rerun.
    public let tmuxSession: String?

    public init(sessionId: String, cwd: String, tmuxSession: String? = nil) {
        (self.sessionId, self.command, self.cwd, self.tmuxSession) = (sessionId, nil, cwd, tmuxSession)
    }
    public init(command: String, cwd: String, tmuxSession: String? = nil) {
        (self.sessionId, self.command, self.cwd, self.tmuxSession) = (nil, command, cwd, tmuxSession)
    }

    /// What the restored terminal runs before dropping back to the shell.
    public var shellCommand: String? { command ?? sessionId.map { "claude --resume \($0)" } }
}

extension SessionList {
    /// `commands` and `cwds` are keyed by hosted terminal id: the agent-view command each
    /// terminal without a session is running, and the folder it was opened in.
    /// `tmuxBacked`: hosted ids whose terminal runs inside the app's tmux server.
    public static func restorable(_ items: [ListItem], commands: [String: String] = [:],
                                  cwds: [String: String] = [:], tmuxBacked: Set<String> = []) -> [Restorable] {
        items.compactMap { item in
            guard let hosted = item.hostedId else { return nil }
            let tmux = tmuxBacked.contains(hosted) ? Tmux.sessionName(hostedId: hosted) : nil
            if let s = item.session { return Restorable(sessionId: s.id, cwd: s.cwd, tmuxSession: tmux) }
            guard let command = commands[hosted], let cwd = cwds[hosted] else { return nil }
            return Restorable(command: command, cwd: cwd, tmuxSession: tmux)
        }
    }
}

public enum ClaudeCommand {
    /// The shell line that reopens Claude's agent view, from a process's `ps -o args=` text;
    /// nil for anything else (a plain `claude` is already restored through its session).
    public static func restorable(psArgs: String) -> String? {
        let words = psArgs.split(separator: " ").map(String.init)
        guard let i = words.firstIndex(where: { ($0 as NSString).lastPathComponent == "claude" }),
              i + 1 < words.count else { return nil }
        let rest = Array(words[(i + 2)...])
        switch words[i + 1] {
        case "agents":
            return (["claude agents"] + rest.map(quote)).joined(separator: " ")
        case "attach" where !rest.isEmpty:
            // Takes a single id or name; ps has dropped the quotes around a name with spaces.
            return "claude attach " + quote(rest.joined(separator: " "))
        default:
            return nil
        }
    }

    private static func quote(_ s: String) -> String {
        "'" + s.replacingOccurrences(of: "'", with: #"'\''"#) + "'"
    }
}
