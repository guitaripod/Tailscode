import Foundation

/// When a question or an approval the agent is waiting on may come onto the page.
///
/// An agent that writes a sentence and then asks sends both at once, but the sentence is still
/// being written on screen when the ask lands, and a card under half a sentence reads as the app
/// interrupting the agent. So an ask that arrives while the hand still owes words is held until
/// the words are written, the last of them is given a beat to settle, and only then does the card
/// come in, with the needs-you cue as it lands. Words that land whole (a row the hand does not
/// write, or Clean's narration put down at once) get the same beat: the card never arrives in the
/// frame its words do. An ask already drawn is never taken back, one let through is never held
/// again, and nothing is held past `patience`, whatever the hand is doing.
///
/// Every client keeps one per transcript and asks it on each pass that lays out the end of the
/// conversation, then lays out the asks it did not hold and comes back at `wakeAt`.
public struct AskCurtain: Sendable {
    /// The stillness between the last written word and the card.
    public static let beat: Double = 0.22
    /// The longest an ask is held, should the hand never finish.
    public static let patience: Double = 6
    /// How long the card's spring takes to settle.
    public static let fall: Double = 0.56
    /// How springy the fall is, as a damping ratio.
    public static let damping: Double = 0.74
    /// When, after the card starts to move, it first reaches its place: where the cue is given.
    public static let landing: Double = 0.17
    /// How far below its place the card starts, in points.
    public static let rise: Double = 28
    /// How small the card starts, as a scale.
    public static let shrink: Double = 0.96

    public struct Pass: Equatable, Sendable {
        /// The asks to keep off the page this pass.
        public var held: Set<String>
        /// When to lay the end of the conversation out again, if anything is held.
        public var wakeAt: Double?
    }

    public private(set) var held: Set<String> = []
    private var lifted: Set<String> = []
    private var heldSince: Double?
    private var writtenAt: Double?

    public init() {}

    public var isHolding: Bool { !held.isEmpty }

    /// Holding an ask for words the hand has not finished: the client asks again the moment the
    /// hand has nothing left to write, which starts the beat.
    public var isWaitingOnWords: Bool { !held.isEmpty && writtenAt == nil }

    /// Whether this id names a card that waits on the person.
    public static func isAsk(_ id: String) -> Bool {
        id.hasPrefix("question:") || id.hasPrefix("permission:")
    }

    /// The ids every client gives its asks, in the order they are laid out.
    public static func ids(permissions: [String], questions: [String]) -> [String] {
        permissions.map { "permission:\($0)" } + questions.map { "question:\($0)" }
    }

    /// - Parameters:
    ///   - asks: the asks waiting now, by id.
    ///   - shown: the asks already on the page.
    ///   - opened: whether the conversation has been shown to the person yet; asks in a chat being
    ///     opened are part of what it opens on and are never held.
    ///   - writing: whether the hand still owes the reader words.
    ///   - now: the client's clock, in seconds.
    public mutating func pass(
        asks: [String], shown: Set<String>, opened: Bool, writing: Bool, at now: Double
    ) -> Pass {
        let fresh = Set(asks.filter { !shown.contains($0) && !lifted.contains($0) })
        guard opened, !fresh.isEmpty else { return lift() }
        held = fresh
        writtenAt = writing ? nil : (writtenAt ?? now)
        let since = heldSince ?? now
        heldSince = since
        let deadline = since + Self.patience
        let wake = writtenAt.map { min($0 + Self.beat, deadline) } ?? deadline
        guard now < wake else { return lift() }
        return Pass(held: held, wakeAt: wake)
    }

    private mutating func lift() -> Pass {
        lifted.formUnion(held)
        held = []
        heldSince = nil
        writtenAt = nil
        return Pass(held: [], wakeAt: nil)
    }
}
