import CodingAgentKit
import Foundation
import Testing

@testable import TailscodeCore

/// A list opened on what it last saved, with a machine that is off, says of each chat only what
/// its own machine has said since.
@Suite("What a list says before and after its machines answer")
struct FleetListingTests {
    private static let now = Date(timeIntervalSince1970: 1_800_000_000)

    private static func busy(_ id: String) -> AgentSession {
        AgentSession(
            id: id, agentType: .claudeCode, title: "Pricing rollout", createdAt: now, updatedAt: now,
            isActive: true, activeAgents: 2, agentTask: "Read the store",
            backgroundWork: BackgroundWork(tasks: 1, task: "Wait for storebot", since: now),
            lastWords: "Shipped.", turnOpen: true, asks: AskedQuestion(id: "q", text: "Which?"),
            workedSeconds: 90, turnStartedAt: now)
    }

    private static func entry(_ id: String, on machine: String, ago: TimeInterval = 0) -> SessionEntry {
        SessionEntry(
            profileID: machine, profileName: machine, host: machine, backendType: .claudeCode,
            session: AgentSession(
                id: id, agentType: .claudeCode, title: id, createdAt: now,
                updatedAt: now.addingTimeInterval(-ago)))
    }

    @Test("No sign of work survives being saved, whichever field carried it")
    func rememberedIsAtRest() {
        let live = Self.busy("a")
        var signs: [AgentSession] = []
        for keep in 0..<4 {
            var session = live.remembered
            if keep == 0 { session.isActive = true }
            if keep == 1 { session.activeAgents = 1 }
            if keep == 2 { session.backgroundWork = live.backgroundWork }
            if keep == 3 { session.asks = live.asks }
            signs.append(session)
        }
        func state(_ session: AgentSession) -> SessionRowState {
            SessionRowModel.resolvedState(
                entry: SessionEntry(
                    profileID: "m", profileName: "m", host: "m", backendType: .claudeCode, session: session),
                unreachable: false, presence: .unobserved)
        }
        #expect(signs.allSatisfy { state($0) != .idle })
        #expect(signs.allSatisfy { state($0.remembered) == .idle })
        #expect(live.remembered.turnStartedAt == nil && live.remembered.turnOpen == nil)
        #expect(live.remembered.workedSeconds == 90 && live.remembered.lastWords == "Shipped.")
    }

    @Test("A list written while everything worked opens with nothing at work")
    func savedListOpensAtRest() throws {
        let entry = SessionEntry(
            profileID: "arch", profileName: "arch", host: "arch", backendType: .claudeCode, session: Self.busy("a"))
        let data = try #require(SessionListCache.written([entry]))
        let opened = try #require(SessionListCache.read(data).first)
        #expect(opened.session == entry.session.remembered)
        #expect(opened.session.title == entry.session.title && opened.session.updatedAt == entry.session.updatedAt)
    }

    @Test("One machine's answer replaces its own chats and nobody else's, newest first")
    func foldingTouchesOneMachine() {
        let shown = [Self.entry("old", on: "arch", ago: 50), Self.entry("gone", on: "mac", ago: 60)]
        let heard = [Self.entry("late", on: "mac", ago: 90), Self.entry("new", on: "mac", ago: 5)]
        let next = FleetListing.folding(heard, from: "mac", into: shown)
        #expect(next.map(\.session.id) == ["new", "old", "late"])
    }

    @Test("A chat just made stays until its own machine lists it")
    func freshChatStays() {
        let fresh = Self.entry("fresh", on: "mac")
        let shown = [fresh, Self.entry("old", on: "arch", ago: 50)]
        let other = FleetListing.folding([Self.entry("old", on: "arch", ago: 50)], from: "arch", into: shown, keeping: fresh)
        #expect(other.filter { $0.session.id == "fresh" }.count == 1)
        let stale = FleetListing.folding([], from: "mac", into: shown, keeping: fresh)
        #expect(stale.map(\.session.id) == ["fresh", "old"])
        let caught = FleetListing.folding([fresh], from: "mac", into: shown, keeping: fresh)
        #expect(caught.filter { $0.session.id == "fresh" }.count == 1)
    }

    /// One pass over a machine that lists after `listing` and says it is there after `health`, a nil
    /// being a refusal at once.
    private static func pass(listing: Duration?, health: Duration?) async -> (FleetListing.Answer, Duration) {
        let began = ContinuousClock.now
        let answer = await FleetListing.answer(
            patience: .milliseconds(300), healthPatience: .milliseconds(300),
            listing: {
                guard let listing else { throw AgentError.unsupported("refused") }
                try await Task.sleep(for: listing)
                return [Self.busy("a")]
            },
            isThere: {
                guard let health else { throw AgentError.unsupported("refused") }
                try await Task.sleep(for: health)
                return true
            })
        return (answer, ContinuousClock.now - began)
    }

    @Test("A machine that never answers is given up on, a slow one is busy, a refusal is not waited for")
    func silenceIsBounded() async {
        #expect(await Self.pass(listing: .zero, health: nil).0 == .chats([Self.busy("a")]))
        #expect(await Self.pass(listing: .seconds(60), health: .zero).0 == .busy)
        #expect(await Self.pass(listing: .seconds(60), health: nil).0 == .silent)
        let asleep = await Self.pass(listing: .seconds(60), health: .seconds(60))
        #expect(asleep.0 == .silent && asleep.1 < .seconds(10))
        let refused = await Self.pass(listing: nil, health: .seconds(60))
        #expect(refused.0 == .silent && refused.1 < .seconds(10))
    }

    @Test("An answer counts only from a machine still listed, and never after a newer one")
    func olderAnswersAreNoNews() {
        var passes = FleetPasses()
        let first = passes.begin()
        let second = passes.begin()
        let both = ["mac", "demo"]
        let answers = [
            passes.takes("mac", from: first, listed: both), passes.takes("mac", from: second, listed: both),
            passes.takes("mac", from: first, listed: both), passes.takes("demo", from: first, listed: both),
            passes.takes("demo", from: second, listed: ["mac"]),
            passes.takes("demo", from: passes.begin(), listed: both),
        ]
        #expect(answers == [true, true, false, true, false, true])
    }
}
