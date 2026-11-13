import Foundation

public enum SessionOrdering {
    /// Order of the list: what needs you most goes on top.
    /// blocked (permission prompt) → waiting & unseen → waiting & seen → working;
    /// inside each group, the one in that state longest goes first; id breaks ties so rows never jump.
    ///
    /// Open decisions (yours to tweak):
    ///  - Among `working` sessions: longest-running first (current) or most recently started?
    ///  - Should a session waiting 40 min outrank one blocked for 1 min?
    public static func ordered(_ sessions: [Session]) -> [Session] {
        sessions.sorted {
            let (a, b) = (rank($0), rank($1))
            if a != b { return a < b }
            if $0.statusSince != $1.statusSince { return $0.statusSince < $1.statusSince }
            return $0.id < $1.id
        }
    }

    private static func rank(_ s: Session) -> Int {
        switch s.status {
        case .blocked: 0
        case .waiting: s.seen ? 2 : 1
        case .working: 3
        }
    }
}
