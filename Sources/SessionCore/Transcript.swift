import Foundation

public struct Turn: Equatable, Sendable {
    public enum Role: Sendable { case user, assistant }
    public let role: Role
    public let text: String
}

/// Reads Claude Code's transcript .jsonl and keeps only what a human would read.
public enum Transcript {
    public static func turns(fromJSONL jsonl: String) -> [Turn] {
        jsonl.split(separator: "\n").compactMap { turn(from: String($0)) }
    }

    public static func lastTurns(path: String, limit: Int) -> [Turn] {
        guard let handle = FileHandle(forReadingAtPath: path) else { return [] }
        defer { try? handle.close() }
        // Only the tail matters; transcripts can be many MB.
        let size = (try? handle.seekToEnd()) ?? 0
        try? handle.seek(toOffset: size > 400_000 ? size - 400_000 : 0)
        let text = String(decoding: handle.readDataToEndOfFile(), as: UTF8.self)
        return Array(turns(fromJSONL: text).suffix(limit))
    }

    private static func turn(from line: String) -> Turn? {
        guard let data = line.data(using: .utf8),
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let type = obj["type"] as? String, type == "user" || type == "assistant",
              let message = obj["message"] as? [String: Any] else { return nil }

        let text: String
        if let s = message["content"] as? String {
            text = s
        } else if let blocks = message["content"] as? [[String: Any]] {
            text = blocks.filter { $0["type"] as? String == "text" }
                .compactMap { $0["text"] as? String }
                .joined(separator: "\n")
        } else {
            return nil
        }
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, !trimmed.hasPrefix("<") else { return nil }
        return Turn(role: type == "user" ? .user : .assistant, text: trimmed)
    }
}
