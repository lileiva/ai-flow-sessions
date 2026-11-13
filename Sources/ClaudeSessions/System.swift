import Foundation
import SessionCore

@discardableResult
func run(_ path: String, _ args: [String], stdin: String? = nil, env: [String: String] = [:],
         cwd: URL? = nil) -> String? {
    let p = Process()
    p.executableURL = URL(fileURLWithPath: path)
    p.arguments = args
    p.environment = ProcessInfo.processInfo.environment.merging(env) { $1 }
    if let cwd { p.currentDirectoryURL = cwd }
    let out = Pipe()
    p.standardOutput = out
    p.standardError = FileHandle.nullDevice
    let input = Pipe()
    p.standardInput = input
    do { try p.run() } catch { return nil }
    if let stdin { input.fileHandleForWriting.write(Data(stdin.utf8)) }
    try? input.fileHandleForWriting.close()
    let data = out.fileHandleForReading.readDataToEndOfFile()
    p.waitUntilExit()
    guard p.terminationStatus == 0 else { return nil }
    return String(decoding: data, as: UTF8.self)
}

enum TerminalJumper {
    static func ttyRunsClaude(_ tty: String) -> Bool {
        guard let out = run("/bin/ps", ["-t", tty, "-o", "comm="]) else { return true } // unsure → keep
        return out.split(separator: "\n").contains { $0.hasSuffix("claude") }
    }

    /// Brings the iTerm2 or Terminal.app tab that owns this tty to the front.
    static func jump(to tty: String) {
        let dev = "/dev/\(tty)"
        let iterm = """
        if application "iTerm2" is running then
          tell application "iTerm2"
            repeat with w in windows
              repeat with t in tabs of w
                repeat with s in sessions of t
                  if tty of s is "\(dev)" then
                    select w
                    tell t to select
                    tell s to select
                    activate
                    return "ok"
                  end if
                end repeat
              end repeat
            end repeat
          end tell
        end if
        """
        let terminal = """
        if application "Terminal" is running then
          tell application "Terminal"
            repeat with w in windows
              repeat with t in tabs of w
                if tty of t is "\(dev)" then
                  set selected of t to true
                  set index of w to 1
                  activate
                  return "ok"
                end if
              end repeat
            end repeat
          end tell
        end if
        """
        DispatchQueue.global().async {
            if run("/usr/bin/osascript", ["-e", iterm])?.contains("ok") != true {
                run("/usr/bin/osascript", ["-e", terminal])
            }
        }
    }
}

enum Notifier {
    /// osascript works from a bare SwiftPM executable; UNUserNotificationCenter needs a signed .app bundle.
    static func post(title: String, body: String) {
        let esc = { (s: String) in s.replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "\"", with: "\\\"").prefix(180) }
        DispatchQueue.global().async {
            run("/usr/bin/osascript", ["-e", "display notification \"\(esc(body))\" with title \"\(esc(title))\""])
        }
    }
}

enum Summarizer {
    static let claudePath: String? = {
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        return ["\(home)/.local/bin/claude", "/opt/homebrew/bin/claude", "/usr/local/bin/claude"]
            .first { FileManager.default.isExecutableFile(atPath: $0) }
    }()

    static func summarize(transcriptPath: String) async -> String? {
        let turns = Transcript.lastTurns(path: transcriptPath, limit: 8)
        guard !turns.isEmpty, let claude = claudePath else { return nil }
        let convo = turns.map { "\($0.role == .user ? "USUARIO" : "CLAUDE"): \($0.text.prefix(800))" }
            .joined(separator: "\n\n")
        let prompt = """
        Resume esta conversación de Claude Code en UNA sola línea en español, con el formato \
        "<qué estaba haciendo> → <en qué quedó>". Máximo 90 caracteres. Sin comillas ni explicaciones.

        \(convo)
        """
        // Isolated run: no user hooks/plugins/MCP, no saved session, and our own hook ignores it.
        let out = run(claude, ["-p", "--model", "haiku", "--setting-sources", "local",
                               "--strict-mcp-config", "--no-session-persistence"],
                      stdin: prompt, env: ["CLAUDE_SESSIONS_SKIP": "1"],
                      cwd: FileManager.default.temporaryDirectory)
        let line = out?.trimmingCharacters(in: .whitespacesAndNewlines)
            .components(separatedBy: "\n").first
        return (line?.isEmpty == false) ? line : nil
    }
}
