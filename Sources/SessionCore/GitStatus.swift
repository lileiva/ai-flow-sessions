import Foundation

/// Branch and uncommitted line changes of a session's working directory.
public struct GitStatus: Equatable, Sendable {
    public let branch: String
    public let added: Int
    public let removed: Int

    /// - Parameters: raw output of `git rev-parse --abbrev-ref HEAD` and `git diff --shortstat HEAD`.
    public init(branch: String, shortstat: String) {
        self.branch = branch.trimmingCharacters(in: .whitespacesAndNewlines)
        func count(_ suffix: String) -> Int {
            shortstat.components(separatedBy: ",")
                .first { $0.contains(suffix) }
                .flatMap { Int($0.trimmingCharacters(in: .whitespaces).components(separatedBy: " ")[0]) } ?? 0
        }
        added = count("insertion")
        removed = count("deletion")
    }

    public var label: String {
        added + removed == 0 ? branch : "\(branch) · +\(added) −\(removed)"
    }
}
