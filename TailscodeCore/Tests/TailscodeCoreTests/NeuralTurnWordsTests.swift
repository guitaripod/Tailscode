import CodingAgentKit
import Foundation
import Testing

@testable import TailscodeCore

@Suite("One Ironwit between a prompt and its result, however often background work reports back")
struct NeuralTurnWordsTests {
    private static let start = Date(timeIntervalSince1970: 1_800_000_000)
    private static let long = Array(repeating: "The build passes on every device I tried it on.", count: 8)
        .joined(separator: " ")

    /// A message told in letters: `c` a call, `s` a call that was stopped, anything longer its words.
    private func message(
        _ id: String, _ parts: [String], role: MessageRole = .assistant, at offset: TimeInterval = 0,
        lasting duration: TimeInterval? = nil
    ) -> ChatMessage {
        ChatMessage(
            id: id, role: role, agentType: .claudeCode,
            parts: parts.enumerated().map { index, part in
                let call = ToolCall(id: "\(id)-\(index)", name: "Bash", status: part == "s" ? .stopped : .completed)
                return MessagePart(id: "p\(index)", kind: part.count == 1 ? .tool(call) : .text(part))
            }, createdAt: Self.start.addingTimeInterval(offset), duration: duration)
    }

    private func report(
        _ id: String, _ outcome: TranscriptNote.Outcome = .completed, at offset: TimeInterval = 0
    ) -> ChatMessage {
        ChatMessage(
            id: id, role: .system, agentType: .claudeCode,
            parts: [MessagePart(id: "n", kind: .note(TranscriptNote(.workFinished("Build", work: .command, outcome: outcome))))],
            createdAt: Self.start.addingTimeInterval(offset))
    }

    private var asked: ChatMessage { message("u", ["Rework the filter."], role: .user) }

    private func read(_ messages: [ChatMessage], running: Bool = false) -> (turn: NeuralTurn, kept: Set<String>) {
        let turns = NeuralTurns.partition(messages: messages, running: running)
        let groups = NeuralTurnCache.groups(of: messages)
        #expect(turns.count == groups.count)
        for (index, group) in groups.enumerated() {
            let outline = NeuralTurns.outline(messages: group, running: running && index == groups.count - 1)
            #expect(OutlineAgreement.agrees(outline, with: turns[index], group: group))
        }
        let last = groups[groups.count - 1]
        let kept = last.flatMap { message in
            message.parts.map { "\(message.id):\($0.id)" }.filter { !turns[turns.count - 1].memberPartIDs.contains($0) }
        }
        return (turns[turns.count - 1], Set(kept))
    }

    private var filterChat: [ChatMessage] {
        [
            asked, message("a", ["c", "c", "The filter code is written. It's building on the Mac now."]), report("n1"),
            message("b", ["c", "The Rust core passes all 819 tests. The Mac is still building."]), report("n2"),
            message("d", ["c"]),
        ]
    }

    @Test("a prompt whose work reports back twice has one Ironwit, the first reply and the newest update")
    func oneIronwit() {
        let working = read(filterChat, running: true)
        #expect(NeuralTurns.partition(messages: filterChat, running: true).count == 1)
        #expect(working.turn.outcome == .running)
        #expect(working.kept == ["a:p2", "b:p1"])
        #expect(working.turn.steps.count == 6)

        let done = read(filterChat.dropLast() + [message("d", ["c", "It's installed on both machines."])])
        #expect(done.kept == ["a:p2", "d:p1"])
        #expect(done.turn.answerPartIDs == ["d:p1"])
        #expect(done.turn.steps.contains { $0.id == "b:p1" && $0.zone == .say && !$0.inChat })
    }

    @Test("a line stays until the next one stands in its place, never leaving a gap while one is written")
    func heldLine() {
        let writing = read(filterChat.dropLast() + [message("d", ["c", "It's inst"])], running: true)
        #expect(writing.kept == ["a:p2", "b:p1"])
    }

    @Test("a question, code and a report outlast the lines after them")
    func whatStays() {
        for words in ["Which of the two should I keep?", "Run this:\n```\nmake\n```", Self.long] {
            let messages = [
                asked, message("a", ["c", "It's building."]), report("n1"), message("b", ["c", words]), report("n2"),
                message("d", ["c", "Still building."]), report("n3"), message("e", ["c", "It's done."]),
            ]
            #expect(read(messages).kept == ["a:p1", "b:p1", "e:p1"])
            #expect(read(messages + [report("n4"), message("f", ["c", Self.long])]).kept == ["a:p1", "f:p1"])
        }
    }

    @Test("the first answer is never folded, whether or not work came before it")
    func directAnswer() {
        for first in [["Here are the tweets."], ["c", Self.long]] {
            let messages = [asked, message("a", first), report("n1"), message("b", ["c", Self.long])]
            #expect(read(messages).kept == ["a:p\(first.count - 1)", "b:p1"])
        }
    }

    @Test("a turn without a step keeps every word, since nothing would hold them")
    func noSteps() {
        let messages = [
            asked, message("a", ["It's building."]), report("n1"), message("b", ["Still building."]), report("n2"),
            message("d", ["It's done."]),
        ]
        #expect(read(messages).kept == ["a:p0", "b:p0", "d:p0"])
        #expect(read(messages).turn.steps.isEmpty)
    }

    @Test("work that failed keeps its row, and a step stopped before a wake does not stop the turn")
    func endings() {
        let messages = [
            asked, message("a", ["s", "It's building."]), report("n1", .failed), message("b", ["c", "Fixed and built."]),
        ]
        let reading = read(messages)
        #expect(reading.kept == ["a:p1", "n1:n", "b:p1"])
        #expect(reading.turn.outcome == .settled)
        #expect(read(Array(messages.prefix(2))).turn.outcome == .stopped)
        #expect(read(Array(messages.prefix(3))).turn.outcome == .stopped)
    }

    @Test("its clock counts the work and not the wait for a report")
    func clock() {
        let messages = [
            asked, message("a", ["c", "It's building."], at: 10, lasting: 60), report("n1", at: 1_000),
            message("b", ["c", "It's done."], at: 1_005, lasting: 30),
        ]
        let settled = read(messages).turn
        #expect(settled.startedAt == Self.start.addingTimeInterval(10))
        #expect(NeuralReading.elapsed(settled, now: Self.start.addingTimeInterval(9_000)) == 95)
        let running = read(messages, running: true).turn
        #expect(NeuralReading.elapsed(running, now: Self.start.addingTimeInterval(1_020)) == 80)
    }

    @Test("streamed a part at a time it reads as it does whole, and its outline agrees")
    func streamed() {
        var random = SeededWords(state: 7)
        for _ in 0..<60 {
            let cache = NeuralTurnCache()
            var messages = [asked]
            for index in 0..<Int.random(in: 2...7, using: &random) {
                if index > 0, Bool.random(using: &random) {
                    messages.append(report("n\(index)", Bool.random(using: &random) ? .completed : .failed))
                }
                var parts: [String] = []
                for _ in 0..<Int.random(in: 1...4, using: &random) {
                    let part = ["c", "s", "A line on the way.", "Shall I?", Self.long].randomElement(using: &random) ?? "c"
                    let begun = part.count > 1 ? [String(part.prefix(9)), part] : [part]
                    for words in begun {
                        let now = messages + [message("m\(index)", parts + [words])]
                        let whole = NeuralTurns.partition(messages: now, running: true)
                        #expect(cache.partitionList(messages: now, running: true).array == whole)
                        _ = read(now, running: true)
                    }
                    parts.append(part)
                }
                messages.append(message("m\(index)", parts))
                #expect(
                    cache.partitionList(messages: messages, running: false).array
                        == NeuralTurns.partition(messages: messages, running: false))
                _ = read(messages)
            }
        }
    }
}

private struct SeededWords: RandomNumberGenerator {
    var state: UInt64

    mutating func next() -> UInt64 {
        state = state &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
        return state ^ (state >> 29)
    }
}
