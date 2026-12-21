import Foundation
import Testing

@testable import TailscodeCore

/// The agent wears the effort its last message went out at, and powers up only when a send climbs.
@Suite struct SentEffortTests {
    private static func key() -> String { SentEffort.key(profileID: "test", sessionID: UUID().uuidString) }

    @Test("a send that climbs past the last one transforms the agent, and one that holds or falls does not")
    func climbsOnlyOnSend() {
        let key = Self.key()
        #expect(SentEffort.record("medium", forKey: key)?.move.form == .gold)
        #expect(SentEffort.record("medium", forKey: key) == nil)
        #expect(SentEffort.record("low", forKey: key) == nil)
        #expect(SentEffort.record("max", forKey: key)?.from == .plain)
        #expect(SentEffort.effort(forKey: key) == "max")
    }

    @Test("a conversation this device never sent to climbs from what the server recorded")
    func climbsFromTheServersRecord() {
        #expect(SentEffort.record("high", forKey: Self.key(), fallback: "high") == nil)
        #expect(SentEffort.record("max", forKey: Self.key(), fallback: "high")?.move.form == .crimson)
    }

    @Test("words that summon ultracode carry it whatever the control says")
    func summonedUltracode() {
        #expect(SentEffort.carried(by: "ultracode: ship it", at: "low") == Ultracode.effortLevel)
        #expect(SentEffort.carried(by: "ship it", at: "low") == "low")
        #expect(AuraForm.read(effort: SentEffort.carried(by: "ultracode: go", at: nil)) == .azure)
    }
}
