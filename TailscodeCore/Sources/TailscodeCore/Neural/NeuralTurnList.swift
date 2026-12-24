import CodingAgentKit
import Foundation

/// One turn of a conversation, held as its outline and read into steps only when somebody asks.
/// Opening a chat needs only the outline of every turn (is it a brain, where does its row go,
/// what does it consume), and the steps of the few turns that are looked at; a turn that nobody
/// looks at is never read into steps.
public final class NeuralTurnSlot: @unchecked Sendable {
    struct Source {
        let messages: [ChatMessage]
        let running: Bool
        let awaiting: NeuralAwaiting
        let counter: NeuralTurnCounter?
    }

    private static let lock = NSLock()

    public let outline: NeuralTurnOutline
    /// A number that is the same for as long as the turn is the same turn.
    public let generation: Int
    /// The messages the turn is read from, and the message of the person's that began it, so a
    /// client can find the turn's words and the question it answered without the conversation.
    public let messages: [ChatMessage]
    public let asked: ChatMessage?
    private var held: NeuralTurn?
    private var source: Source?
    private var found: String?

    init(outline: NeuralTurnOutline, generation: Int, asked: ChatMessage?, source: Source) {
        self.outline = outline
        self.generation = generation
        messages = source.messages
        self.asked = asked
        self.source = source
    }

    /// A slot for a turn already read.
    public init(
        turn: NeuralTurn, generation: Int, messages: [ChatMessage] = [], asked: ChatMessage? = nil
    ) {
        outline =
            messages.isEmpty
            ? turn.outline : NeuralTurns.outline(messages: messages, outcome: turn.outcome)
        self.generation = generation
        self.messages = messages
        self.asked = asked
        held = turn
    }

    init(
        outline: NeuralTurnOutline, generation: Int, messages: [ChatMessage], asked: ChatMessage?,
        held: NeuralTurn
    ) {
        self.outline = outline
        self.generation = generation
        self.messages = messages
        self.asked = asked
        self.held = held
    }

    /// The same turn after words of its answer arrived: the messages are the new ones and the turn
    /// read from them is the one this slot holds. Nil for a turn not read yet.
    func carrying(messages: [ChatMessage], asked: ChatMessage?) -> NeuralTurnSlot? {
        guard let held = Self.lock.withLock({ held }) else { return nil }
        return NeuralTurnSlot(
            outline: outline, generation: generation, messages: messages, asked: asked, held: held)
    }

    /// Whether the turn has been read into steps.
    public var isRead: Bool { Self.lock.withLock { held != nil } }

    /// The turn read into steps, which reads them now if nothing has. The reading is done
    /// outside the lock every slot shares, so a turn read off the main thread never holds up the
    /// main thread asking for another; two threads reading the same turn at once keep the first.
    public var turn: NeuralTurn {
        let pending: Source? = Self.lock.withLock {
            if held != nil { return nil }
            return source
        }
        guard let pending else {
            return Self.lock.withLock { held } ?? NeuralTurn(id: outline.id)
        }
        let read =
            NeuralTurns.partition(
                messages: pending.messages, running: pending.running, awaiting: pending.awaiting
            ).first ?? NeuralTurn(id: outline.id)
        return Self.lock.withLock {
            if let held { return held }
            pending.counter?.noteRead()
            held = read
            source = nil
            return read
        }
    }

    /// The words Find looks through in this turn: every step's name, argument and words, and the
    /// first lines of what it printed. Put together once, and reads the turn if nothing has, so a
    /// caller on the main thread asks `findWordsIfRead`.
    public var findWords: String {
        if let found = Self.lock.withLock({ found }) { return found }
        let words = turn.findWords
        return Self.lock.withLock {
            found = words
            return words
        }
    }

    /// The words Find looks through, and nil for a turn not read into steps yet.
    public var findWordsIfRead: String? { isRead ? findWords : nil }
}

extension NeuralTurn {
    /// Every step's name, argument and words, and the first lines of what it printed.
    public var findWords: String {
        var parts: [String] = []
        parts.reserveCapacity(steps.count * 3)
        for step in steps {
            for words in [step.title, step.detail, step.text] + step.outputLines where !words.isEmpty {
                parts.append(words)
            }
        }
        return parts.joined(separator: " ")
    }

    /// The first step whose name, argument, words or printed lines hold `needle`: where Find lands
    /// inside a turn.
    public func firstStep(holding needle: TextNeedle) -> NeuralStep? {
        steps.first { step in
            needle.isIn(step.title) || needle.isIn(step.detail) || needle.isIn(step.text)
                || step.outputLines.contains(where: needle.isIn)
        }
    }
}

/// How many turns were read into steps, for the test hook that proves a streamed token reads one
/// turn and not the conversation.
final class NeuralTurnCounter: @unchecked Sendable {
    private let lock = NSLock()
    private var reads = 0

    var value: Int { lock.withLock { reads } }

    func noteRead() { lock.withLock { reads += 1 } }

    func reset() { lock.withLock { reads = 0 } }
}

/// The turns of a conversation as a persistent list: a streamed token replaces the last turn
/// without copying the others. Turns live in chunks of 64; changing the tail copies the chunk it
/// lands in and the array of chunk references (a few dozen at 2,400 turns) and shares every other
/// chunk with the list it came from, so the cost of a change is independent of how long the
/// conversation is. It is an ordinary random-access collection of `NeuralTurn`.
///
/// A list a cache made when a chat opened holds the outline of each turn and reads a turn into
/// steps the first time it is indexed: `outline(at:)` never does, and asking only for outlines
/// leaves every turn unread. The turns are the same either way.
public struct NeuralTurnList: RandomAccessCollection, Sendable, Equatable {
    static let chunkSize = 64

    private var chunks: [[NeuralTurnSlot]]
    public private(set) var count: Int

    public init() {
        chunks = []
        count = 0
    }

    public init(_ turns: [NeuralTurn]) {
        chunks = []
        count = 0
        append(turns.enumerated().map { NeuralTurnSlot(turn: $1, generation: -$0 - 1) }[...])
    }

    init(slots: [NeuralTurnSlot]) {
        chunks = []
        count = 0
        append(slots[...])
    }

    public var startIndex: Int { 0 }
    public var endIndex: Int { count }

    public subscript(position: Int) -> NeuralTurn { slot(at: position).turn }

    public func slot(at position: Int) -> NeuralTurnSlot {
        chunks[position / Self.chunkSize][position % Self.chunkSize]
    }

    /// The outline of a turn, which reads none of its steps.
    public func outline(at position: Int) -> NeuralTurnOutline { slot(at: position).outline }

    /// A number that is the same for as long as the turn is the same turn: a list made from a
    /// conversation hands back the very turn it held for every message that did not change, and a
    /// new number for one that did.
    public func generation(at position: Int) -> Int { slot(at: position).generation }

    /// Whether the turn at `position` has been read into steps.
    public func isRead(at position: Int) -> Bool { slot(at: position).isRead }

    /// Every turn as one array: a copy of the whole list, for a caller that needs one.
    public var array: [NeuralTurn] {
        var out: [NeuralTurn] = []
        out.reserveCapacity(count)
        for chunk in chunks { for slot in chunk { out.append(slot.turn) } }
        return out
    }

    public static func == (left: NeuralTurnList, right: NeuralTurnList) -> Bool {
        guard left.count == right.count else { return false }
        for index in 0..<left.count {
            let a = left.slot(at: index)
            let b = right.slot(at: index)
            if a === b { continue }
            if a.turn != b.turn { return false }
        }
        return true
    }

    /// The list with only its first `kept` turns, followed by `turns`. The kept turns are shared,
    /// not copied, apart from the chunk the cut falls in.
    public func replacingTail(keeping kept: Int, with turns: [NeuralTurn]) -> NeuralTurnList {
        replacingTail(
            keeping: kept,
            slots: turns.enumerated().map { NeuralTurnSlot(turn: $1, generation: -$0 - 1) })
    }

    func replacingTail(keeping kept: Int, slots: [NeuralTurnSlot]) -> NeuralTurnList {
        let kept = Swift.max(0, Swift.min(kept, count))
        var next = NeuralTurnList()
        let whole = kept / Self.chunkSize
        next.chunks = Array(chunks[0..<whole])
        next.count = whole * Self.chunkSize
        let partial = kept % Self.chunkSize
        if partial > 0 { next.append(chunks[whole][0..<partial]) }
        next.append(slots[...])
        return next
    }

    private mutating func append(_ slots: ArraySlice<NeuralTurnSlot>) {
        for slot in slots {
            if count % Self.chunkSize == 0 {
                var chunk: [NeuralTurnSlot] = []
                chunk.reserveCapacity(Self.chunkSize)
                chunks.append(chunk)
            }
            chunks[chunks.count - 1].append(slot)
            count += 1
        }
    }
}
