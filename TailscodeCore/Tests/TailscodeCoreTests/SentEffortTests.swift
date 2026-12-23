import CodingAgentKit
import Foundation
import Testing

@testable import TailscodeCore

/// The agent wears the effort its last message went out at, and powers up only when a send climbs.
@Suite(.serialized) struct SentEffortTests {
    private static func key() -> String { SentEffort.key(profileID: "test", sessionID: UUID().uuidString) }

    @Test("a send that climbs past the last one transforms the agent, and one that holds or falls does not")
    func climbsOnlyOnSend() {
        let key = Self.key()
        #expect(SentEffort.record("medium", forKey: key)?.move.tier == .one)
        #expect(SentEffort.record("medium", forKey: key) == nil)
        #expect(SentEffort.record("low", forKey: key) == nil)
        #expect(SentEffort.record("max", forKey: key)?.from == .rest)
        #expect(SentEffort.effort(forKey: key) == "max")
    }

    @Test("a conversation this device never sent to climbs from what the server recorded")
    func climbsFromTheServersRecord() {
        #expect(SentEffort.record("high", forKey: Self.key(), fallback: "high") == nil)
        #expect(SentEffort.record("max", forKey: Self.key(), fallback: "high")?.move.tier == .four)
    }

    @Test("words that summon ultracode carry it whatever the control says")
    func summonedUltracode() {
        #expect(SentEffort.carried(by: "ultracode: ship it", at: "low") == Ultracode.effortLevel)
        #expect(SentEffort.carried(by: "ship it", at: "low") == "low")
        #expect(PowerTier.read(effort: SentEffort.carried(by: "ultracode: go", at: nil)) == .five)
    }

    @Test("A chat whose latest turn ran at ultracode wears Blue where this device holds no record of its own")
    func servedUltracode() {
        var session = AgentSession(
            id: "u", agentType: .claudeCode, title: "t", createdAt: .distantPast, updatedAt: .distantPast,
            reasoningEffort: "max")
        #expect(SentEffort.served(by: session) == "max")
        session.ranUltracode = true
        #expect(SentEffort.served(by: session) == Ultracode.effortLevel)
        #expect(PowerTier.read(effort: SentEffort.served(by: session)) == .five)
        let entry = SessionEntry(
            profileID: "p-served-ultracode", profileName: "p", host: "h", backendType: .claudeCode, session: session)
        #expect(PowerTier.read(effort: AgentCrest.effort(of: entry)) == .five)
    }

    @Test("a chat's first message brings its agent in from its base form, whatever the server recorded for it")
    func beginsFromRest() {
        let id = UUID().uuidString, key = SentEffort.key(profileID: "test", sessionID: id)
        SentEffort.made(id)
        let first = SentEffort.record("max", forKey: key, fallback: "max")
        #expect(first?.begins == true && first?.from == .rest && first?.move.tier == .four)
        #expect(SentEffort.record("max", forKey: key) == nil)
        #expect(SentEffort.record("ultracode", forKey: key)?.begins == false)
        let opened = SentEffort.record("high", forKey: Self.key(), fallback: "high", begins: true)
        #expect(opened?.begins == true && opened?.from == .rest)
    }

    @Test("a chat just made wears its base form until its first message goes, whatever level it was made to start at")
    func unspokenWearsBase() {
        func session(_ id: String, active: Bool? = nil) -> AgentSession {
            AgentSession(
                id: id, agentType: .claudeCode, title: "New chat", createdAt: .now, updatedAt: .now, isActive: active,
                reasoningEffort: "max")
        }
        let here = UUID().uuidString, elsewhere = UUID().uuidString
        #expect(SentEffort.served(by: session(here)) == "max", "a chat this device did not make says what the server says")
        SentEffort.made(here)
        #expect(SentEffort.served(by: session(here)) == nil)
        SentEffort.record(nil, forKey: SentEffort.key(profileID: "test", sessionID: here))
        #expect(SentEffort.served(by: session(here)) == "max")
        SentEffort.made(elsewhere)
        #expect(SentEffort.served(by: session(elsewhere, active: true)) == "max")
        #expect(SentEffort.served(by: session(elsewhere)) == "max", "a turn begun on another device is remembered")
    }

    @Test("a chat begun at rest still sees its agent in, sooner and without a blow, and one with the show off sees nothing")
    func beginsAtRest() {
        let up = SentEffort.record("low", forKey: Self.key(), begins: true)
        #expect(up?.move.tier == .rest && up?.move.lifts == true && up?.move.sound == nil)
        #expect((up?.move.duration ?? 9) < 1.3)
        for tier in PowerTier.lit {
            let arrival = Power.standard.arrival(at: tier), climb = Power.standard.moment(from: .rest, to: tier)
            #expect(arrival?.duration == climb?.duration && arrival?.impact == climb?.impact, "a new chat waits no longer")
            #expect(arrival?.beats(strength: 1).last?.start == arrival?.duration, "the landing is felt")
        }
        var off = PowerSetting.standard
        off[.send].isOn = false
        #expect(Power(off).arrival(at: .rest) == nil && Power(off).arrival(at: .two)?.lifts == false)
        off.isOn = false
        #expect(PowerTier.allCases.allSatisfy { Power(off).arrival(at: $0) == nil })
    }
}
