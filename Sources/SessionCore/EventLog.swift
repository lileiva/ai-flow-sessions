import Foundation

public enum EventLog {
    /// Drops events of sessions that no longer exist so the log doesn't grow forever.
    public static func compact(lines: [String], keeping ids: Set<String>) -> [String] {
        lines.filter { HookEvent.parse(line: $0).map { ids.contains($0.sessionId) } ?? false }
    }
}
