import CodingAgentKit
import Foundation
import Testing

@testable import TailscodeCore

struct StreamRandom {
    var state: UInt64

    init(seed: Int) { state = UInt64(seed) &* 2_654_435_761 &+ 11 }

    mutating func below(_ bound: Int) -> Int {
        state = state &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
        return Int(truncatingIfNeeded: state >> 33) % bound
    }
}

/// A turn as a server sends it: one small change after another. An output that changes changes in
/// length, which is how a call says it moved (`NeuralStepCall`).
struct StreamedTurn {
    private(set) var messages: [ChatMessage]
    private var random: StreamRandom
    private var pool: [MessagePart]
    private var made = 0

    init(seed: Int) {
        random = StreamRandom(seed: seed)
        messages = [NeuralTurnFixtures.user(900)] + OutlineFixtures.random(seed: seed)
        pool = (1...4).flatMap { OutlineFixtures.random(seed: seed + $0 * 10_000).flatMap(\.parts) }
        if pool.isEmpty { pool = [MessagePart(id: "p", kind: .text("words"))] }
    }

    mutating func change() {
        let message = random.below(5) == 0 ? 1 + random.below(messages.count - 1) : messages.count - 1
        switch random.below(16) {
        case 0...5: growWords(in: message)
        case 6...8: messages[message].parts.append(newPart())
        case 9, 10: settleTool(in: message)
        case 11:
            messages.append(
                ChatMessage(
                    id: "n\(messages.count)", role: .assistant, agentType: .claudeCode,
                    parts: [newPart()], createdAt: NeuralTurnFixtures.date(messages.count), isStreaming: true))
        case 12:
            let at = random.below(messages[message].parts.count + 1)
            messages[message].parts.insert(newPart(), at: at)
        case 13:
            if messages[message].parts.count > 1 {
                messages[message].parts.remove(at: random.below(messages[message].parts.count))
            }
        case 14: messages[message].costUSD = Double(random.below(9))
        default:
            messages[message].isStreaming.toggle()
            messages[message].finishReason = messages[message].isStreaming ? nil : "stop"
        }
    }

    private mutating func newPart() -> MessagePart {
        made += 1
        return MessagePart(id: "new\(made)", kind: pool[random.below(pool.count)].kind)
    }

    private mutating func growWords(in message: Int) {
        guard let last = messages[message].parts.indices.last else { return }
        let more = " " + String(repeating: "g", count: random.below(120))
        switch messages[message].parts[last].kind {
        case .text(let words): messages[message].parts[last].kind = .text(words + more)
        case .reasoning(let words): messages[message].parts[last].kind = .reasoning(words + more)
        default: messages[message].parts.append(newPart())
        }
    }

    private mutating func settleTool(in message: Int) {
        for index in messages[message].parts.indices.reversed() {
            guard case .tool(var call) = messages[message].parts[index].kind else { continue }
            call.status = [.running, .completed, .error, .stopped][random.below(4)]
            made += 1
            call.output = random.below(2) == 0 ? String(repeating: "x", count: 100 + made) : nil
            messages[message].parts[index].kind = .tool(call)
            return
        }
    }
}

extension NeuralTurnList {
    fileprivate var lastSlot: NeuralTurnSlot? { isEmpty ? nil : slot(at: count - 1) }
}

@Suite("A turn read again while it is written")
struct NeuralStreamedTurnTests {
    typealias Fixtures = NeuralTurnFixtures

    @Test("whatever arrives, the turn read from the last one is the turn read from nothing")
    func sameAsFromNothing() {
        for seed in 0..<400 {
            let cache = NeuralTurnCache()
            var stream = StreamedTurn(seed: seed)
            for step in 0..<24 {
                stream.change()
                let running = step % 9 != 8
                let list = cache.partitionList(messages: stream.messages, running: running)
                let fresh = NeuralTurns.partition(messages: stream.messages, running: running)
                #expect(Array(list) == fresh, "seed \(seed) step \(step)")
                let group = NeuralTurnCache.groups(of: stream.messages).last ?? []
                guard let turn = fresh.last, let slot = list.lastSlot else { continue }
                #expect(
                    OutlineAgreement.agrees(slot.outline, with: turn, group: group),
                    "seed \(seed) step \(step)")
                #expect(
                    slot.outline == NeuralTurns.outline(messages: group, running: running, awaiting: .none),
                    "seed \(seed) step \(step)")
            }
        }
    }

    /// Three turns for a hundred words: the one read cold, the one whose readings are kept, and the
    /// one the words become an answer in.
    @Test("the words of an answer keep the turn they end until they are long enough to be shown")
    func answerWords() throws {
        let cache = NeuralTurnCache()
        let read = Fixtures.read("src/A.swift", out: ["x"])
        var words = "W"
        var generations: [Int: Int] = [:]
        while words.utf8.count < NeuralTurns.heldAnswerBytes * 2 {
            words += " word"
            let messages = [
                Fixtures.user(0), Fixtures.message(1, [read]),
                Fixtures.message(2, [.text(words)], streaming: true),
            ]
            let list = cache.partitionList(messages: messages, running: true)
            let slot = try #require(list.lastSlot)
            #expect(Array(list) == NeuralTurns.partition(messages: messages, running: true))
            #expect(slot.messages.last?.parts == messages[2].parts)
            generations[slot.generation, default: 0] += 1
        }
        #expect(generations.count == 3 && generations.values.min() == 1)
    }

    @Test("a word in a message of two thousand calls compares the message once and reads that word alone")
    func wordInALongMessage() {
        let cache = NeuralTurnCache()
        let calls = (0..<2_000).map { MessagePart(id: "p\($0)", kind: Fixtures.bash("make \($0)", out: ["ok"])) }
        func messages(_ words: String) -> [ChatMessage] {
            [
                Fixtures.user(0),
                ChatMessage(
                    id: "a", role: .assistant, agentType: .claudeCode,
                    parts: calls + [MessagePart(id: "last", kind: .reasoning(words))],
                    createdAt: Fixtures.date(1), isStreaming: true),
            ]
        }
        var words = "w"
        for _ in 0..<2 {
            words += " and"
            _ = cache.partitionList(messages: messages(words), running: true)
        }
        let opened = cache.partVisits
        for _ in 0..<20 {
            words += " more"
            let streamed = messages(words)
            let turns = cache.partitionList(messages: streamed, running: true)
            #expect(turns.lastSlot?.outline.stepCount == 2_001)
        }
        let compared = 2 * messages(words).reduce(0) { $0 + $1.parts.count }
        #expect(cache.partVisits - opened == 20 * (compared + 1))
        #expect(cache.partition(messages: messages(words), running: true).last?.steps.last?.text == words)
    }

    @Test("a copy of a step changes alone")
    func stepCopies() throws {
        let turn = try #require(NeuralTurns.partition(messages: Fixtures.turn(), running: false).first)
        let step = try #require(turn.steps.first { $0.call != nil })
        var copy = step
        #expect(copy == step && copy.hashValue == step.hashValue)
        copy.detail = "changed"
        copy.tieKey = "elsewhere"
        copy.index += 1
        #expect(copy != step && step.detail != "changed" && step.tieKey != "elsewhere")
        #expect(copy.id == step.id && copy.call == step.call)
        copy.detail = step.detail
        copy.tieKey = step.tieKey
        copy.index = step.index
        #expect(copy == step)
    }

    @Test("a model brought from turn to turn lists the steps a new one does")
    func modelKeptAndNew() {
        for seed in 0..<120 {
            var stream = StreamedTurn(seed: seed + 5_000)
            var kept: NeuralBrainModel?
            for step in 0..<16 {
                stream.change()
                guard let turn = NeuralTurns.partition(messages: stream.messages, running: true).last,
                    !turn.steps.isEmpty
                else { continue }
                if kept == nil { kept = NeuralBrainModel(turn: turn) }
                kept?.update(turn: turn, context: .none)
                let new = NeuralBrainModel(turn: turn)
                let place: Comment = "seed \(seed) step \(step)"
                #expect(kept?.indexByID == new.indexByID, place)
                #expect(kept?.pendingAskID == new.pendingAskID, place)
                if step % 3 == 0 {
                    #expect(kept?.stepList.rows.map(\.id) == new.stepList.rows.map(\.id), place)
                    #expect(kept?.stepList.steps == new.stepList.steps, place)
                }
            }
        }
    }

    @Test("a list that was closed while steps came asks once to be scrolled to the newest")
    func arrivals() throws {
        func turn(_ count: Int) throws -> NeuralTurn {
            let kinds = (0..<count).map { Fixtures.bash("make \($0)", status: .completed) }
            return try #require(
                NeuralTurns.partition(
                    messages: [Fixtures.user(0), Fixtures.message(1, kinds, streaming: true)], running: true
                ).last)
        }
        var model = NeuralBrainModel(turn: try turn(3))
        #expect(model.drainBrowseEffects().isEmpty)
        for count in 4...7 { model.update(turn: try turn(count), context: .none) }
        #expect(model.stepList.steps.count == 7)
        let effects = model.drainBrowseEffects()
        #expect(effects.contains(.scrollTo("m1:p6")))
        #expect(model.drainBrowseEffects().isEmpty)
    }

    @Test("a node fires when its step starts or passes, wherever it stands")
    func firing() throws {
        func steps(_ statuses: [ToolStatus]) throws -> [NeuralStep] {
            let kinds = statuses.enumerated().map { Fixtures.bash("make \($0.offset)", status: $0.element) }
            return try #require(
                NeuralTurns.partition(
                    messages: [Fixtures.user(0), Fixtures.message(1, kinds, streaming: true)], running: true
                ).last
            ).steps
        }
        let before = try steps([.completed, .running])
        #expect(!NeuralFiring.hasFired(before, since: before))
        #expect(!NeuralFiring.hasFired(try steps([.completed, .running]), since: before))
        #expect(NeuralFiring.hasFired(try steps([.completed, .completed]), since: before))
        #expect(NeuralFiring.hasFired(try steps([.completed, .running, .running]), since: before))
        #expect(!NeuralFiring.hasFired(try steps([.completed]), since: before))
        #expect(!NeuralFiring.hasFired(Array(before.dropFirst()), since: before))
        #expect(NeuralFiring.hasFired(before, since: []))
    }
}
