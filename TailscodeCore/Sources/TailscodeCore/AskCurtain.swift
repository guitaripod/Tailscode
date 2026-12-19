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

    /// The bloom an ask arrives in on the phone, its card settled in under four tenths of a
    /// second: the card's glass forms out of its own question mark, which pops and rings once; the
    /// lines inside rise in one after another; and as the glass sets, a light runs from the mark
    /// both ways round the edge and meets in the far corner. The needs-you cue starts with the
    /// first frame, so its second knock lands as the mark overshoots.
    public enum Bloom {
        /// The card's spring, as a perceptual duration.
        public static let response: Double = 0.36
        /// How far the card's spring overshoots, from 0 (none) to 1.
        public static let bounce: Double = 0.18
        /// How small the card starts, as a scale about its mark.
        public static let seed: Double = 0.9
        /// How far below its place the card starts, in points.
        public static let rise: Double = 10
        /// The mark's spring, as a perceptual duration.
        public static let popResponse: Double = 0.42
        /// How far the mark overshoots: well past its size, so the pop is felt as much as seen.
        public static let popBounce: Double = 0.5
        /// How small the mark starts, as a scale.
        public static let popScale: Double = 0.2
        /// How far the mark is turned as it starts, in radians, so it pops upright.
        public static let popTurn: Double = -0.5
        /// When the ring leaves the mark, after the card starts.
        public static let ringDelay: Double = 0.05
        /// How long the ring takes to spread and fade.
        public static let ring: Double = 0.42
        /// How wide the ring spreads, as a multiple of the mark.
        public static let ringScale: Double = 2.3
        /// When the light leaves the mark, after the card starts: once the glass has all but
        /// formed, because glass catches up with its card a few points late, and a light run on an
        /// edge the glass has not reached yet is drawn in the air beside it.
        public static let traceDelay: Double = 0.2
        /// How long the light takes to run half the edge and fade.
        public static let trace: Double = 0.46
        /// How much of the edge the light covers at once.
        public static let traceLength: Double = 0.22
        /// When the first line inside starts to rise.
        public static let rowLead: Double = 0.04
        /// The beat between one line and the next.
        public static let stagger: Double = 0.026
        /// The latest any line starts, however many there are.
        public static let staggerCap: Double = 0.16
        /// How far below its place a line starts, in points.
        public static let rowRise: Double = 8
        /// A line's spring, as a perceptual duration.
        public static let rowResponse: Double = 0.34

        /// When the line at `index` starts to rise.
        public static func rowDelay(_ index: Int) -> Double {
            rowLead + min(Double(max(0, index)) * stagger, staggerCap)
        }

        /// The whole bloom, from the first frame to the last line settled and the light gone.
        public static var total: Double {
            max(traceDelay + trace, ringDelay + ring, rowLead + staggerCap + rowResponse, response)
        }
    }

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
