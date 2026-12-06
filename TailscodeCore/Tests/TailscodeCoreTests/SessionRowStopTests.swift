import Testing

@testable import TailscodeCore

@Suite("Which rows can be stopped from the list")
struct SessionRowStopTests {
    @Test("Only a row with a turn open offers Stop; work between turns has its own end")
    func openTurnOnly() {
        #expect(SessionRowState.live.hasOpenTurn)
        #expect(SessionRowState.awaitingApproval.hasOpenTurn)
        #expect(!SessionRowState.background(tasks: 1).hasOpenTurn)
        #expect(!SessionRowState.stalled(tasks: 1).hasOpenTurn)
        #expect(!SessionRowState.idle.hasOpenTurn)
        #expect(!SessionRowState.offline.hasOpenTurn)
        #expect(!SessionRowState.failed.hasOpenTurn)
    }
}
