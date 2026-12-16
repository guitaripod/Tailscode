import CodingAgentKit
import Foundation
import Testing

@testable import TailscodeCore

@Suite("Background turn card")
struct BackgroundTurnTests {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)

    @Test("Nothing carried means no card")
    func absent() {
        #expect(BackgroundTurnReading.read(nil, now: now) == nil)
        #expect(BackgroundTurnReading.read(BackgroundWork(tasks: 0), now: now) == nil)
    }

    @Test("One named task leads with the agent's own label and says what happens next")
    func namedTask() throws {
        let started = now.addingTimeInterval(-246)
        let work = BackgroundWork(
            tasks: 1, task: "Building and installing Crucible", since: started, stalled: false)
        let card = try #require(BackgroundTurnReading.read(work, now: now))
        #expect(card.title == "Building and installing Crucible")
        let clock = BackgroundTurnReading.startedClock(started, asOf: now)
        #expect(card.detail == "Started \(clock) · the agent picks this back up when it finishes and reports")
        #expect(card.stalled == nil)
        #expect(card.stalledWork == false)
        #expect(card.drawnGlyph == BackgroundTurn.glyph)
    }

    @Test("A server that did not say when it began still says the agent will report")
    func withoutStart() {
        let card = BackgroundTurnReading.read(
            BackgroundWork(tasks: 1, task: "swift test"), now: now)
        #expect(card?.detail == "The agent picks this back up when it finishes and reports.")
    }

    @Test("Several unnamed tasks read as a count, and stuck work wears the attention face")
    func severalStuck() {
        let work = BackgroundWork(tasks: 2, task: nil, since: now, stalled: true)
        let card = BackgroundTurnReading.read(work, now: now)
        #expect(card?.title == "2 tasks are running in the background")
        #expect(card?.stalledWork == true)
        #expect(card?.stalled == "Looks stuck — nothing has moved for a while.")
        #expect(card?.detail.hasSuffix("the agent is still waiting on it") == true)
        #expect(card?.spoken.contains("Looks stuck") == true)
        #expect(card?.drawnGlyph == BackgroundTurn.stalledGlyph)
        #expect(card?.drawnTone == BackgroundTurn.stalledTone)
    }

    @Test("A label longer than the limit is shortened without losing the fact it is running")
    func longLabel() {
        let long = String(repeating: "a", count: 300)
        let card = BackgroundTurnReading.read(BackgroundWork(tasks: 1, task: long), now: now)
        #expect(card?.title.count == BackgroundTurnReading.titleLimit)
        #expect(card?.title.hasSuffix("…") == true)
    }
}
