import Foundation

/// Sidebar sections: sessions grouped by the folder that holds their project.
public enum SessionGroups {
    /// "~/keiron" for ~/keiron/ai-backend, "~" for folders right under home. Sessions inside
    /// `.claude/worktrees/` belong to the repo that owns the worktree.
    public static func key(cwd: String, home: String) -> String {
        let project = cwd.range(of: "/.claude/worktrees/").map { String(cwd[..<$0.lowerBound]) } ?? cwd
        if project == home { return "~" }
        let parent = URL(fileURLWithPath: project).deletingLastPathComponent().path
        return PathLabel.short(parent, home: home)
    }

    /// Alphabetical like Finder, with home ("~") on top.
    public static func sortedKeys(_ keys: some Sequence<String>) -> [String] {
        Set(keys).sorted { a, b in
            if (a == "~") != (b == "~") { return a == "~" }
            return a.localizedStandardCompare(b) == .orderedAscending
        }
    }
}

/// When to tell you that a session finished its turn.
public enum FinishNotice {
    /// Turns shorter than this are quick answers you were probably waiting for.
    public static let minimumWork: TimeInterval = 30

    /// Only Claude going from working to waiting for you, after real work, while you're in another app.
    public static func shouldNotify(from previous: SessionStatus?, since start: Date, to current: SessionStatus,
                                    at end: Date, enabled: Bool, appActive: Bool) -> Bool {
        enabled && !appActive && previous == .working && current == .waiting
            && end.timeIntervalSince(start) >= minimumWork
    }
}
