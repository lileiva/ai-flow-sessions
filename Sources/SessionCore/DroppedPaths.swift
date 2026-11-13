import Foundation

/// What gets typed into the terminal when files are dropped on it — same as Terminal.app/iTerm2:
/// backslash-escaped paths separated by spaces, plus a trailing space to keep typing.
public enum DroppedPaths {
    private static let special = Set(#" '"\()[]{}<>&;|$`!*?#~=%^,"#)

    public static func escape(_ path: String) -> String {
        path.map { special.contains($0) ? "\\\($0)" : String($0) }.joined()
    }

    public static func text(for paths: [String]) -> String {
        paths.map(escape).joined(separator: " ") + " "
    }
}
