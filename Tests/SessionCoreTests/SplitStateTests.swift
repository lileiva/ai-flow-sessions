import Testing
@testable import SessionCore

@Suite struct SplitStateTests {
    @Test func healthyLayoutIsKept() {
        #expect(!SplitState.isBroken(["0.000000, 0.000000, 308.000000, 902.000000, NO, NO",
                                      "0.000000, 0.000000, 1512.000000, 902.000000, NO, NO"]))
    }

    @Test func collapsedOrHiddenDetailIsBroken() {
        #expect(SplitState.isBroken(["0, 0, 735, 800, NO, NO", "736, 0, 0, 800, NO, NO"]))
        #expect(SplitState.isBroken(["0, 0, 600, 800, NO, NO", "601, 0, 120, 800, NO, NO"]))
        #expect(SplitState.isBroken(["0, 0, 300, 800, NO, NO", "301, 0, 700, 800, YES, NO"]))
    }

    @Test func unknownShapesAreLeftAlone() {
        #expect(!SplitState.isBroken([]))
        #expect(!SplitState.isBroken(["garbage"]))
    }
}
