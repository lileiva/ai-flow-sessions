import Foundation

/// The sidebar/detail layout AppKit saves under "NSSplitView Subview Frames …": one
/// "x, y, width, height, hidden, …" string per pane. Older builds let the sidebar be
/// dragged over the whole window, and that layout came back on every launch.
public enum SplitState {
    public static let defaultsKey = "NSSplitView Subview Frames main, SidebarNavigationSplitView"
    /// Narrower than this the detail pane (and its toolbar buttons) is unusable.
    public static let minDetailWidth = 300.0

    /// True when the saved detail pane is hidden or too narrow, so the layout should be dropped.
    public static func isBroken(_ frames: [String]) -> Bool {
        guard frames.count >= 2 else { return false }
        let detail = frames[1].split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }
        guard detail.count >= 5, let width = Double(detail[2]) else { return false }
        return width < minDetailWidth || detail[4] == "YES"
    }
}
