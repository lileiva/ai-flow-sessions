import Foundation

public enum SessionOrdering {
    /// The sidebar is alphabetical by the name it shows, so rows stay put while their
    /// status changes (the colored dot tells the status). Compares like Finder:
    /// case and accents ignored, "proyecto 2" before "proyecto 10"; id breaks ties.
    public static func byName(_ sessions: [Session], title: (Session) -> String) -> [Session] {
        sessions.map { ($0, title($0)) }
            .sorted { a, b in
                switch a.1.localizedStandardCompare(b.1) {
                case .orderedAscending: true
                case .orderedDescending: false
                case .orderedSame: a.0.id < b.0.id
                }
            }
            .map(\.0)
    }
}
