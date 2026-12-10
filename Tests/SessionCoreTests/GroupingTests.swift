import Foundation
import Testing
@testable import SessionCore

@Suite struct SessionGroupTests {
    let home = "/Users/ana"

    @Test func groupsByTheFolderThatHoldsTheProject() {
        #expect(SessionGroups.key(cwd: "/Users/ana/keiron/ai-backend", home: home) == "~/keiron")
        #expect(SessionGroups.key(cwd: "/Users/ana/playground/x/claude-terminal", home: home) == "playground/x")
        #expect(SessionGroups.key(cwd: "/Users/ana/web", home: home) == "~")
        #expect(SessionGroups.key(cwd: "/Users/ana", home: home) == "~")
    }

    @Test func worktreesGoWithTheirRepo() {
        let wt = "/Users/ana/plugins/ai-flow/.claude/worktrees/qa-verify/plugins/ai-flow/evals"
        #expect(SessionGroups.key(cwd: wt, home: home) == "~/plugins")
    }

    @Test func groupsAreSortedWithHomeFirst() {
        #expect(SessionGroups.sortedKeys(["~/keiron", "~", "~/demo", "playground/x"])
                == ["~", "~/demo", "~/keiron", "playground/x"])
    }
}

@Suite struct FinishNoticeTests {
    let t0 = Date(timeIntervalSince1970: 1000)

    @Test func noticeWhenRealWorkFinishesWhileAway() {
        #expect(FinishNotice.shouldNotify(from: .working, since: t0, to: .waiting, at: t0 + 45,
                                          enabled: true, appActive: false))
    }

    @Test func quietForShortTurnsWhenDisabledOrWhenLooking() {
        #expect(!FinishNotice.shouldNotify(from: .working, since: t0, to: .waiting, at: t0 + 10,
                                           enabled: true, appActive: false))
        #expect(!FinishNotice.shouldNotify(from: .working, since: t0, to: .waiting, at: t0 + 45,
                                           enabled: false, appActive: false))
        #expect(!FinishNotice.shouldNotify(from: .working, since: t0, to: .waiting, at: t0 + 45,
                                           enabled: true, appActive: true))
    }

    @Test func onlyTheWorkingToWaitingStep() {
        #expect(!FinishNotice.shouldNotify(from: .blocked, since: t0, to: .waiting, at: t0 + 45,
                                           enabled: true, appActive: false))
        #expect(!FinishNotice.shouldNotify(from: nil, since: t0, to: .waiting, at: t0 + 45,
                                           enabled: true, appActive: false))
        #expect(!FinishNotice.shouldNotify(from: .working, since: t0, to: .blocked, at: t0 + 45,
                                           enabled: true, appActive: false))
    }
}
