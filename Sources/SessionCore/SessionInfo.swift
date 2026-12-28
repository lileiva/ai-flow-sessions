import Foundation

/// What Claude Code records about a session besides the conversation: model, effort,
/// how full the context is, and a title set with /rename.
public struct TranscriptStats: Equatable, Sendable {
    public var model: String?
    public var effort: String?
    /// Tokens Claude sent with its last request (input + cache read + cache write).
    public var contextTokens: Int?
    public var customTitle: String?

    public init(model: String? = nil, effort: String? = nil, contextTokens: Int? = nil, customTitle: String? = nil) {
        (self.model, self.effort, self.contextTokens, self.customTitle) = (model, effort, contextTokens, customTitle)
    }
}

extension Transcript {
    public static func stats(fromJSONL jsonl: String) -> TranscriptStats {
        var s = TranscriptStats()
        for line in jsonl.split(separator: "\n") {
            guard let obj = try? JSONSerialization.jsonObject(with: Data(line.utf8)) as? [String: Any],
                  obj["isSidechain"] as? Bool != true else { continue }
            switch obj["type"] as? String {
            case "assistant":
                guard let msg = obj["message"] as? [String: Any],
                      let model = msg["model"] as? String, model != "<synthetic>",
                      let usage = msg["usage"] as? [String: Any] else { continue }
                s.model = model
                s.effort = obj["effort"] as? String ?? s.effort
                s.contextTokens = ["input_tokens", "cache_read_input_tokens", "cache_creation_input_tokens"]
                    .reduce(0) { $0 + (usage[$1] as? Int ?? 0) }
            case "system" where obj["subtype"] as? String == "compact_boundary":
                if let post = (obj["compactMetadata"] as? [String: Any])?["postTokens"] as? Int {
                    s.contextTokens = post
                }
            case "custom-title":
                s.customTitle = obj["customTitle"] as? String ?? s.customTitle
            default:
                continue
            }
        }
        return s
    }

    /// Reads only the tail: the last reply is what matters and transcripts can be many MB.
    public static func stats(path: String) -> TranscriptStats {
        guard let handle = FileHandle(forReadingAtPath: path) else { return TranscriptStats() }
        defer { try? handle.close() }
        let size = (try? handle.seekToEnd()) ?? 0
        try? handle.seek(toOffset: size > 400_000 ? size - 400_000 : 0)
        return stats(fromJSONL: String(decoding: handle.readDataToEndOfFile(), as: UTF8.self))
    }
}

public enum ContextWindow {
    /// The window Claude Code compacts against: `modelSettings.<id>.autoCompactWindow` when set,
    /// 1M for Claude 5 and later, "[1m]" models or when usage already went past 200k, else 200k.
    public static func size(model: String, configured: [String: Int], used: Int) -> Int {
        let id = model.replacingOccurrences(of: "[1m]", with: "")
        if let w = configured[model] ?? configured[id] { return w }
        return isClaude5OrLater(id) || model.hasSuffix("[1m]") || used > 200_000 ? 1_000_000 : 200_000
    }

    /// "claude-opus-5-6" → true. Claude 3 ids put the version first ("claude-3-5-sonnet") → false.
    private static func isClaude5OrLater(_ id: String) -> Bool {
        let parts = id.split(separator: "-")
        guard parts.count >= 3, parts[0] == "claude", Int(parts[1]) == nil, let major = Int(parts[2]) else { return false }
        return major >= 5
    }

    public static func percent(used: Int, window: Int) -> Int {
        guard window > 0 else { return 0 }
        return min(100, Int((Double(used) / Double(window) * 100).rounded()))
    }

    /// Model id → autoCompactWindow from ~/.claude/settings.json.
    public static func configured(fromSettings data: Data) -> [String: Int] {
        guard let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let models = obj["modelSettings"] as? [String: [String: Any]] else { return [:] }
        return models.compactMapValues { $0["autoCompactWindow"] as? Int }
    }
}

public enum ModelName {
    /// "claude-opus-5-5" → "Opus 5.5"; a trailing date or "[1m]" is dropped.
    public static func display(_ id: String) -> String {
        let parts = id.replacingOccurrences(of: "[1m]", with: "").split(separator: "-")
        guard parts.count >= 3, parts[0] == "claude" else { return id }
        let version = parts.dropFirst(2).filter { $0.count < 8 && Int($0) != nil }
        return parts[1].capitalized + (version.isEmpty ? "" : " " + version.joined(separator: "."))
    }
}

public enum PathLabel {
    /// The folder plus its parent ("playground/claude-terminal"), or "~/x" right under home.
    public static func short(_ path: String, home: String) -> String {
        if path == home { return "~" }
        let url = URL(fileURLWithPath: path)
        let parent = url.deletingLastPathComponent().path
        if parent == home { return "~/" + url.lastPathComponent }
        if parent == "/" || path == "/" { return path }
        return URL(fileURLWithPath: parent).lastPathComponent + "/" + url.lastPathComponent
    }
}

/// Names given to sessions in the app, kept in a small JSON file by session id.
public struct SessionNames {
    private let url: URL
    private var names: [String: String]

    public init(url: URL) {
        self.url = url
        names = (try? JSONDecoder().decode([String: String].self, from: Data(contentsOf: url))) ?? [:]
    }

    public func name(for id: String) -> String? { names[id] }

    /// A blank name goes back to the default (Claude's /rename title or the folder).
    public mutating func set(_ name: String, for id: String) {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        names[id] = trimmed.isEmpty ? nil : trimmed
        try? JSONEncoder().encode(names).write(to: url, options: .atomic)
    }
}
