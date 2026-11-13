import Foundation
import Testing
@testable import SessionCore

private func event(_ name: String, _ id: String = "s1", at ts: Double, tty: String = "ttys001",
                   notificationType: String? = nil, message: String? = nil) -> HookEvent {
    HookEvent(event: name, sessionId: id, cwd: "/Users/me/code/api-pagos", transcriptPath: "/t/\(id).jsonl",
              tty: tty, timestamp: Date(timeIntervalSince1970: ts),
              notificationType: notificationType, message: message)
}

@Suite struct EventParsingTests {
    @Test func parsesHookLine() throws {
        let line = #"{"event":"Stop","session_id":"abc","cwd":"/x/landing","transcript_path":"/t.jsonl","tty":"ttys004","ts":1700000000,"notification_type":null}"#
        let e = try #require(HookEvent.parse(line: line))
        #expect(e.event == "Stop")
        #expect(e.sessionId == "abc")
        #expect(e.tty == "ttys004")
        #expect(e.timestamp == Date(timeIntervalSince1970: 1_700_000_000))
    }

    @Test func ignoresGarbageLines() {
        #expect(HookEvent.parse(line: "not json") == nil)
        #expect(HookEvent.parse(line: "") == nil)
    }
}

@Suite struct SessionStoreTests {
    @Test func tracerBullet_sessionStartRegistersWaitingSession() throws {
        var store = SessionStore()
        store.apply(event("SessionStart", at: 100))
        let s = try #require(store.sessions["s1"])
        #expect(s.status == .waiting)
        #expect(s.projectName == "api-pagos")
        #expect(s.tty == "ttys001")
    }

    @Test func promptSubmitMeansWorking_stopMeansWaiting() {
        var store = SessionStore()
        store.apply(event("UserPromptSubmit", at: 100))
        #expect(store.sessions["s1"]?.status == .working)
        store.apply(event("Stop", at: 160))
        #expect(store.sessions["s1"]?.status == .waiting)
        #expect(store.sessions["s1"]?.statusSince == Date(timeIntervalSince1970: 160))
    }

    @Test func permissionNotificationBlocks_thenToolUseResumesWork() {
        var store = SessionStore()
        store.apply(event("UserPromptSubmit", at: 100))
        store.apply(event("Notification", at: 120, notificationType: "permission_prompt"))
        #expect(store.sessions["s1"]?.status == .blocked)
        store.apply(event("PostToolUse", at: 130))
        #expect(store.sessions["s1"]?.status == .working)
    }

    @Test func permissionDetectedFromMessageWhenTypeMissing() {
        var store = SessionStore()
        store.apply(event("UserPromptSubmit", at: 100))
        store.apply(event("Notification", at: 120, message: "Claude needs your permission to use Bash"))
        #expect(store.sessions["s1"]?.status == .blocked)
    }

    @Test func idleNotificationDoesNotResetTheWaitingClock() {
        var store = SessionStore()
        store.apply(event("Stop", at: 100))
        store.apply(event("Notification", at: 160, notificationType: "idle_prompt",
                          message: "Claude is waiting for your input"))
        #expect(store.sessions["s1"]?.status == .waiting)
        #expect(store.sessions["s1"]?.statusSince == Date(timeIntervalSince1970: 100))
    }

    @Test func repeatedToolUseKeepsOriginalWorkingStart() {
        var store = SessionStore()
        store.apply(event("UserPromptSubmit", at: 100))
        store.apply(event("PostToolUse", at: 110))
        store.apply(event("PostToolUse", at: 120))
        #expect(store.sessions["s1"]?.statusSince == Date(timeIntervalSince1970: 100))
    }

    @Test func sessionEndRemovesSession() {
        var store = SessionStore()
        store.apply(event("SessionStart", at: 100))
        store.apply(event("SessionEnd", at: 200))
        #expect(store.sessions["s1"] == nil)
    }

    @Test func newSessionOnSameTtyReplacesOldOne() {
        // /clear or restarting claude in the same tab creates a new session id.
        var store = SessionStore()
        store.apply(event("SessionStart", "old", at: 100))
        store.apply(event("SessionStart", "new", at: 200))
        #expect(store.sessions["old"] == nil)
        #expect(store.sessions["new"] != nil)
    }

    @Test func minutesIdle() {
        let s = Session(id: "x", cwd: "/a", tty: "t", transcriptPath: "", status: .waiting,
                        statusSince: Date(timeIntervalSince1970: 0))
        #expect(s.minutes(at: Date(timeIntervalSince1970: 610)) == 10)
    }
}

@Suite struct SeenTests {
    @Test func finishedSessionStartsUnseen_markSeenClearsIt() {
        var store = SessionStore()
        store.apply(event("Stop", at: 100))
        #expect(store.sessions["s1"]?.seen == false)
        store.markSeen("s1")
        #expect(store.sessions["s1"]?.seen == true)
    }

    @Test func newStatusMakesItUnseenAgain() {
        var store = SessionStore()
        store.apply(event("Stop", at: 100))
        store.markSeen("s1")
        store.apply(event("UserPromptSubmit", at: 200))
        store.apply(event("Stop", at: 300))
        #expect(store.sessions["s1"]?.seen == false)
    }

    @Test func needsYouCountsBlockedAndUnseenWaitingOnly() {
        var store = SessionStore()
        store.apply(event("Stop", "a", at: 100, tty: "t1"))
        store.apply(event("Stop", "b", at: 100, tty: "t2"))
        store.apply(event("UserPromptSubmit", "c", at: 100, tty: "t3"))
        store.apply(event("Notification", "c", at: 110, tty: "t3", notificationType: "permission_prompt"))
        store.markSeen("b")
        store.markSeen("c")
        #expect(store.needsYouCount == 2) // a (unseen waiting) + c (blocked, even if seen)
    }
}
