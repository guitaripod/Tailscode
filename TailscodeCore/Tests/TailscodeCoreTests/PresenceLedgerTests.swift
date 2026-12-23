import CodingAgentKit
import Foundation
import Testing

@testable import TailscodeCore

/// Handing a chat from the background watcher to the pane that just opened it replaces one witness
/// with another, and the new one starts knowing nothing. What must not happen in that gap is a row
/// settling: LIVE NOW, RECENT, LIVE NOW again is the app claiming a turn ended and then unclaiming
/// it, inside one round trip.
@Suite struct PresenceLedgerTests {
    private let key = "server/chat"

    @Test func aWatcherWithNothingToSayYetLeavesTheMemoryStanding() {
        var ledger = PresenceLedger()
        ledger.absorb([key: .running(nil)])
        ledger.absorb([:])

        #expect(ledger.presence(for: key) == .running(nil))
    }

    @Test func aWitnessThatHeardTheServerSettlesTheRow() {
        var ledger = PresenceLedger()
        ledger.absorb([key: .running(nil)])
        ledger.absorb([key: .unobserved])

        #expect(ledger.presence(for: key) == .unobserved)
    }

    /// A watcher that never arrives must not pin a row live all afternoon.
    @Test func aTurnRememberedOnSilenceAloneIsGivenUp() {
        let start = Date()
        var ledger = PresenceLedger()
        ledger.absorb([key: .running(nil)], at: start)
        ledger.absorb([:], at: start)

        #expect(ledger.presence(for: key, at: start.addingTimeInterval(5)) == .running(nil))
        #expect(
            ledger.presence(for: key, at: start.addingTimeInterval(PresenceLedger.patience + 1))
                == .unobserved)
    }

    /// A first fetch that failed on a blip knows less about the server than the watcher it
    /// replaced, not more.
    @Test func aFirstReadThatFailedDoesNotEraseARememberedTurn() {
        var unheard = ConversationState(status: .unknown)
        unheard.lastFailure = BackendFailure(message: "no route to host")
        var ledger = PresenceLedger()
        ledger.absorb([key: .running(nil)])
        ledger.absorb([key: SessionPresence.reading(unheard, step: nil)])

        #expect(ledger.presence(for: key) == .running(nil))
    }

    /// A turn that failed says nothing more, so a row that did not believe it said Working, or
    /// went on asking for an answer it had been given, for as long as the chat stayed open.
    @Test func aTurnThatFailedIsNoLongerWorkingOrWaiting() {
        var failed = ConversationState(status: .idle)
        failed.lastFailure = BackendFailure(message: "Could not start Claude")
        for before in [SessionPresence.running("Bash"), .awaitingApproval, .background(tasks: 1)] {
            var ledger = PresenceLedger()
            ledger.absorb([key: before])
            ledger.absorb([key: SessionPresence.reading(failed, step: nil)])
            #expect(ledger.presence(for: key) == .failed)
        }
    }

    @Test func aFailureIsRememberedWhenNothingWasRunning() {
        var ledger = PresenceLedger()
        ledger.absorb([key: .failed])

        #expect(ledger.presence(for: key) == .failed)
    }

    @Test func aSettledReadingOutranksOneWithNothingToSay() {
        #expect(SessionPresence.unobserved.rank > SessionPresence.unsettled.rank)
        #expect(SessionPresence.running(nil).rank > SessionPresence.unobserved.rank)
        #expect(SessionPresence.awaitingApproval.rank > SessionPresence.running(nil).rank)
        #expect(!SessionPresence.unsettled.isInFlight)
    }

    @Test func aConversationNobodyHasToldAnythingReadsUnsettled() {
        #expect(
            SessionPresence.reading(ConversationState(status: .unknown), step: nil) == .unsettled)
        #expect(
            SessionPresence.reading(ConversationState(status: .idle), step: nil) == .unobserved)
    }

    @Test func aTurnInFlightOutranksAFailureHeldFromBefore() {
        var state = ConversationState(status: .running)
        state.lastFailure = BackendFailure(message: "earlier turn")
        #expect(SessionPresence.reading(state, step: "Bash") == .running("Bash"))
        state.status = .idle
        #expect(SessionPresence.reading(state, step: nil) == .failed)
    }

    @Test func aListingThatSeesATurnWorkingOutranksAHeldFailure() {
        let now = Date()
        var session = AgentSession(
            id: "c", agentType: .claudeCode, title: "c", createdAt: now, updatedAt: now,
            isActive: true)
        let working = SessionEntry(
            profileID: "p", profileName: "arch", host: "arch", backendType: .claudeCode,
            session: session)
        #expect(
            SessionRowModel.resolvedState(entry: working, unreachable: false, presence: .failed)
                == .live)
        session.isActive = false
        let settled = SessionEntry(
            profileID: "p", profileName: "arch", host: "arch", backendType: .claudeCode,
            session: session)
        #expect(
            SessionRowModel.resolvedState(entry: settled, unreachable: false, presence: .failed)
                == .failed)
    }
}
