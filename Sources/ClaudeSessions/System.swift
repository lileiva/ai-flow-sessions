import AppKit
import Foundation
import SessionCore
import UserNotifications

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
    // Not waitUntilExit(): it spins the run loop while waiting, so a call made during a
    // SwiftUI update (e.g. an onChange) re-entered SwiftUI and crashed the app (v0.13–v0.15).
    let exited = DispatchSemaphore(value: 0)
    p.terminationHandler = { _ in exited.signal() }
    do { try p.run() } catch { return nil }
    if let stdin { input.fileHandleForWriting.write(Data(stdin.utf8)) }
    try? input.fileHandleForWriting.close()
    let data = out.fileHandleForReading.readDataToEndOfFile()
    exited.wait()
    guard p.terminationStatus == 0 else { return nil }
    return String(decoding: data, as: UTF8.self)
}

enum TerminalJumper {
    /// Terminals with a live claude; nil when ps fails, so nothing is dropped on a guess.
    static func ttysRunningClaude() -> Set<String>? {
        run("/bin/ps", ["-axo", "tty=,comm="]).map(ClaudeCommand.ttysRunning(ps:))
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

extension Notification.Name {
    /// Posted with the session id as `object` when the user clicks a notification.
    static let selectSession = Notification.Name("ClaudeSessions.selectSession")
    /// Posted with the hosted terminal id as `object` on ⌘W in a focused terminal.
    static let closeTerminal = Notification.Name("ClaudeSessions.closeTerminal")
}

enum Notifier {
    /// Native notifications need a real .app bundle; a bare `swift run` binary falls back to osascript.
    static var isBundled: Bool { Bundle.main.bundleIdentifier != nil && Bundle.main.bundlePath.hasSuffix(".app") }

    static func setUp() {
        guard isBundled else { return }
        let center = UNUserNotificationCenter.current()
        center.delegate = NotificationDelegate.shared
        center.requestAuthorization(options: [.alert, .sound, .badge]) { _, _ in }
    }

    static func post(title: String, body: String, sessionId: String) {
        let body = String(body.prefix(180))
        if isBundled {
            let content = UNMutableNotificationContent()
            content.title = title
            content.body = body
            content.sound = .default
            content.userInfo = ["sessionId": sessionId]
            UNUserNotificationCenter.current().add(
                UNNotificationRequest(identifier: UUID().uuidString, content: content, trigger: nil))
            return
        }
        let esc = { (s: String) in s.replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "\"", with: "\\\"") }
        DispatchQueue.global().async {
            run("/usr/bin/osascript", ["-e", "display notification \"\(esc(body))\" with title \"\(esc(title))\""])
        }
    }
}

final class NotificationDelegate: NSObject, UNUserNotificationCenterDelegate {
    static let shared = NotificationDelegate()

    func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification,
                                withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void) {
        completionHandler([.banner, .sound])
    }

    func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse,
                                withCompletionHandler completionHandler: @escaping () -> Void) {
        let id = response.notification.request.content.userInfo["sessionId"] as? String
        DispatchQueue.main.async {
            NSApp.activate(ignoringOtherApps: true)
            NotificationCenter.default.post(name: .selectSession, object: id)
        }
        completionHandler()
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

enum BackgroundAgent {
    /// Ends a background session; Claude keeps its conversation (`claude attach` reopens it).
    static func stop(_ jobId: String) async -> Bool {
        guard let claude = Summarizer.claudePath else { return false }
        return await Task.detached { run(claude, ["stop", jobId]) != nil }.value
    }
}
