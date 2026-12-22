import CodingAgentKit
import Foundation
import Testing

@testable import TailscodeCore

@Suite("A level picked while the agent works reaches the turn under way")
struct RunningEffortTests {
    /// What the courier sent and said, every read and write under its lock.
    private final class Log: @unchecked Sendable {
        private let lock = NSLock()
        private var sent: [String] = []
        private var said: [String] = []

        func send(_ level: String) { lock.withLock { sent.append(level) } }
        func say(_ line: String) { lock.withLock { said.append(line) } }
        var levels: [String] { lock.withLock { sent } }
        var lines: [String] { lock.withLock { said } }
    }

    /// The pause the test ends by hand, its waiters held under its lock.
    private final class Hand: @unchecked Sendable {
        private let lock = NSLock()
        private var waiting: [CheckedContinuation<Void, Never>] = []

        func sleep(_ seconds: TimeInterval) async {
            await withCheckedContinuation { continuation in
                lock.withLock { waiting.append(continuation) }
            }
        }

        var pending: Int { lock.withLock { waiting.count } }

        func turn() {
            let all = lock.withLock { () -> [CheckedContinuation<Void, Never>] in
                defer { waiting = [] }
                return waiting
            }
            for continuation in all { continuation.resume() }
        }
    }

    private struct Refused: Error {}

    private func until(_ condition: @escaping @Sendable () -> Bool) async throws {
        for _ in 0..<2000 {
            if condition() { return }
            try await Task.sleep(nanoseconds: 5_000_000)
        }
        Issue.record("the condition never held")
    }

    private func courier(
        _ log: Log, _ hand: Hand, answer: @escaping @Sendable (String) throws -> LiveEffort = { _ in .nextStep }
    ) -> RunningEffort.Courier {
        RunningEffort.Courier(
            sleeper: { await hand.sleep($0) },
            send: { level in
                log.send(level)
                return try answer(level)
            },
            said: { log.say($0) })
    }

    private func settle(_ hand: Hand, picks: Int) async throws {
        try await until { hand.pending == picks }
        hand.turn()
    }

    @Test("A slide through five rungs is one request, for the rung the hand stopped on")
    func aSlideIsOneRequest() async throws {
        let log = Log(), hand = Hand()
        let courier = courier(log, hand)
        for level in ["medium", "high", "xhigh", "max", "xhigh"] { courier.note(level, turnRunsAt: "low") }
        try await settle(hand, picks: 5)
        try await until { log.lines.count == 1 }
        try await Task.sleep(nanoseconds: 50_000_000)
        #expect(log.levels == ["xhigh"])
        #expect(log.lines == [RunningEffort.said("xhigh", applies: .nextStep)])
    }

    @Test("Coming back to the level the turn runs at sends nothing, and after a change sends the way back")
    func theTurnsOwnLevel() async throws {
        let log = Log(), hand = Hand()
        let courier = courier(log, hand)
        courier.note("high", turnRunsAt: "high")
        try await settle(hand, picks: 1)
        try await Task.sleep(nanoseconds: 50_000_000)
        #expect(log.levels.isEmpty)
        #expect(log.lines.isEmpty)

        courier.note("low", turnRunsAt: "high")
        try await settle(hand, picks: 1)
        try await until { log.lines.count == 1 }
        courier.note("low", turnRunsAt: "high")
        try await settle(hand, picks: 1)
        try await Task.sleep(nanoseconds: 50_000_000)
        #expect(log.levels == ["low"])

        courier.note("high", turnRunsAt: "high")
        try await settle(hand, picks: 1)
        try await until { log.lines.count == 2 }
        #expect(log.levels == ["low", "high"])
    }

    @Test("Ultracode and the server deciding are never sent: they wait for the message that carries them")
    func theNextMessagesLevels() async throws {
        let log = Log(), hand = Hand()
        let courier = courier(log, hand)
        courier.note("ultracode", turnRunsAt: "high")
        try await settle(hand, picks: 1)
        try await until { log.lines.count == 1 }
        courier.note("auto", turnRunsAt: "high")
        try await settle(hand, picks: 1)
        try await until { log.lines.count == 2 }
        #expect(log.levels.isEmpty)
        #expect(log.lines == [
            RunningEffort.said("ultracode", applies: .nextTurn),
            RunningEffort.said("auto", applies: .nextTurn),
        ])
        #expect(log.lines[0].contains(Ultracode.menuTitle))
    }

    @Test("A server that cannot take the level now says it is the next message's")
    func refusedIsTheNextMessages() async throws {
        let log = Log(), hand = Hand()
        let courier = courier(log, hand) { _ in throw Refused() }
        courier.note("max", turnRunsAt: "low")
        try await settle(hand, picks: 1)
        try await until { log.lines.count == 1 }
        #expect(log.lines == [RunningEffort.said("max", applies: .nextTurn)])
        #expect(RunningEffort.said("max", applies: .nextStep) != RunningEffort.said("max", applies: .nextTurn))
    }

    @Test("A turn that ends forgets what it took in and drops a pick still settling")
    func aTurnEnding() async throws {
        let log = Log(), hand = Hand()
        let courier = courier(log, hand)
        courier.note("low", turnRunsAt: "high")
        try await settle(hand, picks: 1)
        try await until { log.lines.count == 1 }

        courier.note("max", turnRunsAt: "high")
        try await until { hand.pending == 1 }
        courier.turnEnded()
        hand.turn()
        try await Task.sleep(nanoseconds: 50_000_000)
        #expect(log.levels == ["low"])

        courier.note("high", turnRunsAt: "high")
        try await settle(hand, picks: 1)
        try await Task.sleep(nanoseconds: 50_000_000)
        #expect(log.levels == ["low"])
    }

    @Test("Only a level of the model's own is sendable")
    func sendable() {
        #expect(RunningEffort.isSendable("xhigh"))
        #expect(RunningEffort.isSendable("budget-8000"))
        #expect(!RunningEffort.isSendable(Ultracode.effortLevel))
        #expect(!RunningEffort.isSendable("auto"))
        #expect(!RunningEffort.isSendable(nil))
        #expect(!RunningEffort.isSendable(""))
    }
}
