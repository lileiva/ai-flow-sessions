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
