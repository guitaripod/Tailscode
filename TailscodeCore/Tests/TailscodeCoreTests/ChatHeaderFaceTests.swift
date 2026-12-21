import Foundation
import Testing

@testable import TailscodeCore

private func facts(_ phase: StatusFacts.Phase, _ activity: ActivityKind? = nil) -> StatusFacts {
    var facts = StatusFacts()
    facts.phase = phase
    facts.activity = activity
    return facts
}

@Suite struct ChatHeaderFaceTests {
    private let now = Date(timeIntervalSince1970: 1_000_000)

    @Test func aChatOpenedAtRestNeverCelebratesATurnItDidNotWatchEnd() {
        var face = ChatHeaderFace()
        face.read(facts(.idle), now: now)
        #expect(face.icon == nil)
        #expect(!face.settled)
        #expect(face.finishedAt == nil)
    }

    @Test func aTurnActsOutItsStepThenCelebratesItsEndUntilTheNextBegins() {
        var face = ChatHeaderFace()
        face.read(facts(.working, .thinking), now: now)
        #expect(face.icon == ActivityKind.thinking.icon)
        face.read(facts(.working), now: now)
        #expect(face.icon == ActivityKind.working.icon)
        face.read(facts(.awaitingApproval, .needsApproval), now: now)
        #expect(face.icon == ActivityKind.needsApproval.icon)
        let end = now.addingTimeInterval(30)
        face.read(facts(.idle), now: end)
        #expect(face.icon == .finished)
        #expect(face.finishedAt == end)
        face.read(facts(.idle), now: end.addingTimeInterval(60))
        #expect(face.icon == .finished)
        #expect(face.finishedAt == end)
        face.read(facts(.working, .writing), now: end.addingTimeInterval(90))
        #expect(face.icon == ActivityKind.writing.icon)
        #expect(face.finishedAt == nil)
    }

    @Test func aFailureHoldsUntilTheNextTurnAndAnAbsentServerDozes() {
        var face = ChatHeaderFace()
        face.read(facts(.working), now: now)
        face.read(facts(.failed("boom")), now: now)
        #expect(face.icon == .failed)
        face.read(facts(.idle), now: now)
        #expect(face.icon == .failed)
        face.read(facts(.offline), now: now)
        #expect(face.icon == nil)
        #expect(face.settled)
        face.read(facts(.idle), now: now)
        #expect(!face.settled)
    }

    @Test func aReconnectMidTurnKeepsWorkingAndAConnectAtRestShowsNothing() {
        var face = ChatHeaderFace()
        face.read(facts(.connecting), now: now)
        #expect(face.icon == nil)
        face.read(facts(.working), now: now)
        face.read(facts(.connecting), now: now)
        #expect(face.icon == ActivityKind.working.icon)
        face.read(facts(.reconnecting, .reconnecting), now: now)
        #expect(face.icon == ActivityKind.reconnecting.icon)
        face.read(facts(.background(tasks: 1)), now: now)
        #expect(face.icon == ActivityKind.working.icon)
    }

    @Test func everyStateItReadsIsAPoseTheFaceActsOut() {
        var face = ChatHeaderFace()
        face.read(facts(.working, .thinking), now: now)
        #expect(FacePose.read(face.icon, settled: face.settled) == .thinking)
        face.read(facts(.idle), now: now)
        #expect(FacePose.read(face.icon, settled: face.settled) == .done)
        face.read(facts(.offline), now: now)
        #expect(FacePose.read(face.icon, settled: face.settled) == .asleep)
    }
}
