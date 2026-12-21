import CodingAgentKit
import Foundation
import Testing

@testable import TailscodeCore

@Suite struct NeuralLedgerTests {
    typealias NF = NeuralTurnFixtures

    private static let commands = [
        "swift test", "swift build", "git commit -m x", "git push", "git push --tags", "ls", "npm test",
        "cargo build", "make", "swiftlint", "git tag 1.2.3", "rg foo",
    ]

    /// The ledger read straight from the start, as it was read before turns read on from each other.
    private static func oracle(before id: String, in messages: [ChatMessage]) -> NeuralReceipts.Ledger {
        var runs: [NeuralReceipts.Kind: NeuralReceipts.Ledger.Run] = [:]
        for message in messages {
            if message.id == id { break }
            for part in message.parts {
                guard case .tool(let call) = part.kind, call.cachedKind == .shell,
                    call.status == .completed || call.status == .error
                else { continue }
                let command = call.input?["command"]?.stringValue ?? ""
                let found = NeuralReceipts.kinds(of: command)
                guard !found.isEmpty else { continue }
                let run = NeuralReceipts.Ledger.Run(
                    command: NeuralReadoutText.oneLine(command, limit: 160), ok: call.status == .completed,
                    evidence: call.output.flatMap { NeuralReceipts.lastLine(of: $0) })
                for kind in found { runs[kind] = run }
            }
        }
        return NeuralReceipts.Ledger(runs: runs)
    }

    @Test(arguments: 0..<12)
    func turnsAskedInAnyOrderReadWhatAPassFromTheStartReads(seed: Int) {
        var random = SplitMix(state: UInt64(seed + 1))
        let trial = UUID().uuidString
        let messages = (0..<400).map { n -> ChatMessage in
            let parts = (0..<Int.random(in: 0...3, using: &random)).map { _ -> MessagePart.Kind in
                let command = Self.commands.randomElement(using: &random)!
                let statuses: [ToolStatus] = [.completed, .error, .running]
                let status = statuses.randomElement(using: &random)!
                return NF.bash(command, out: ["line \(Int.random(in: 0...9, using: &random))"], status: status)
            }
            let made = NF.message(n, parts)
            return ChatMessage(
                id: "\(trial)-\(n)", role: made.role, agentType: made.agentType, parts: made.parts,
                createdAt: made.createdAt, completedAt: made.completedAt)
        }
        let asked: [String] = (0..<160).map { _ in messages.randomElement(using: &random)!.id }
        for id in asked {
            #expect(NeuralReceipts.ledger(before: id, in: messages) == Self.oracle(before: id, in: messages))
        }
    }

    @Test func aMessageWhoseRunFinishesLaterIsReadAgain() {
        let trial = UUID().uuidString
        func chat(_ status: ToolStatus, next: String) -> [ChatMessage] {
            let made = NF.message(0, [NF.bash("swift test", out: ["ok"], status: status)])
            let ran = ChatMessage(
                id: "\(trial)-ran", role: made.role, agentType: made.agentType, parts: made.parts,
                createdAt: made.createdAt, completedAt: made.completedAt)
            let after = NF.message(1, [])
            return [ran, ChatMessage(
                id: next, role: after.role, agentType: after.agentType, parts: after.parts,
                createdAt: after.createdAt, completedAt: after.completedAt)]
        }
        #expect(NeuralReceipts.ledger(before: "\(trial)-a", in: chat(.running, next: "\(trial)-a")).runs.isEmpty)
        let finished = NeuralReceipts.ledger(before: "\(trial)-b", in: chat(.completed, next: "\(trial)-b"))
        #expect(finished.runs[.tests]?.ok == true)
    }
}

/// A seeded source of random numbers, so a failing order can be asked again.
private struct SplitMix: RandomNumberGenerator {
    var state: UInt64

    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
}
