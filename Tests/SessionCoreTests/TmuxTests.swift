import Foundation
import Testing
@testable import SessionCore

@Suite struct TmuxTests {
    @Test func sessionNamesRoundTripToHostedIds() {
        #expect(Tmux.sessionName(hostedId: "ABC-1") == "afs-ABC-1")
        #expect(Tmux.hostedId(session: "afs-ABC-1") == "ABC-1")
        #expect(Tmux.hostedId(session: "work") == nil)
    }

    @Test func newSessionCreatesOrAttachesOnTheAppsOwnServer() {
        let args = Tmux.newSessionArgs(config: "/c.conf", session: "afs-1", cwd: "/p", command: nil)
        #expect(args == ["-L", "ai-flow-sessions", "-f", "/c.conf", "new-session", "-A", "-s", "afs-1",
                         "-c", "/p", "--", "/bin/zsh", "-l"])
        let resume = Tmux.newSessionArgs(config: "/c.conf", session: "afs-1", cwd: "/p", command: "claude --resume x")
        #expect(resume.suffix(5) == ["/bin/zsh", "-l", "-i", "-c", "claude --resume x; exec zsh -l"])
    }

    /// `claude` often lives in a PATH entry only ~/.zshrc adds (e.g. ~/.local/bin), and a
    /// non-interactive `zsh -l -c` never reads it: "command not found: claude".
    @Test func resumeCommandRunsInAnInteractiveShellSoZshrcLoads() {
        #expect(Tmux.shellArgs(command: "claude --resume x") == ["-l", "-i", "-c", "claude --resume x; exec zsh -l"])
        #expect(Tmux.shellArgs(command: nil) == ["-l"])
    }

    /// Without a UTF-8 locale (app opened from Finder) tmux prints a tab in -F as "_", so a
    /// second field would glue onto the name and a ghost "afs-…_/path" session got created.
    @Test func listSessionsAsksOnlyForTheName() {
        #expect(Tmux.listSessionsArgs == ["list-sessions", "-F", "#{session_name}"])
    }

    @Test func configStaysOutOfTheWay() {
        for line in ["set -g prefix None", "set -g status off", "set -sg escape-time 0",
                     "set -g mouse off", "smcup@:rmcup@"] {
            #expect(Tmux.config.contains(line), "missing \(line)")
        }
    }

    /// Without the "hyperlinks" feature tmux drops the URL behind Claude's markdown links, so
    /// ⌘-click had nothing to open. A server that outlived an update needs it set too, at a
    /// fixed index so relaunching doesn't pile up copies.
    @Test func hyperlinksReachTheTerminalOnNewAndLiveServers() {
        #expect(Tmux.config.contains("set -s terminal-features[100] \"xterm-256color:hyperlinks\""))
        #expect(Tmux.enableHyperlinksArgs == ["set", "-s", "terminal-features[100]", "xterm-256color:hyperlinks"])
    }

    @Test func listsOnlyTheAppsSessions() {
        let out = "afs-1\t/Users/ana/web\nmine\t/tmp\nafs-2\t/Users/ana/api\n"
        #expect(Tmux.parseSessions(out) == ["afs-1", "afs-2"])
        #expect(Tmux.parseSessions("") == [])
    }
}

@Suite struct RestorePlanTests {
    @Test func liveSessionsReattachInSavedOrderAndTheRestWait() {
        let saved = [Restorable(sessionId: "s1", cwd: "/a", tmuxSession: "afs-2"),
                     Restorable(sessionId: "s2", cwd: "/b", tmuxSession: "afs-9"),
                     Restorable(sessionId: "s3", cwd: "/c")]
        let plan = RestorePlan.make(saved: saved, live: ["afs-1", "afs-2"])
        #expect(plan.attach == ["afs-2", "afs-1"])
        #expect(plan.pending.map(\.sessionId) == ["s2", "s3"])
    }

    @Test func restoreFilesWithoutTmuxStillLoad() throws {
        let json = #"[{"cwd":"/p","sessionId":"abc"}]"#
        let list = try JSONDecoder().decode([Restorable].self, from: Data(json.utf8))
        #expect(list.first?.tmuxSession == nil)
    }

    @Test func tmuxBackedTerminalsRememberTheirSession() {
        let items = SessionList.items(sessions: [], hosted: [HostedRef(id: "h1", tty: "t1")])
        let list = SessionList.restorable(items, commands: ["h1": "claude agents"], cwds: ["h1": "/p"],
                                          tmuxBacked: ["h1"])
        #expect(list.first?.tmuxSession == "afs-h1")
    }
}
