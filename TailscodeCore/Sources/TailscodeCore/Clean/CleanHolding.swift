import Foundation

/// A reply held back until it is tidied (`CleanTranscript.shown`), drawn in its place so the wait
/// reads as the reply on its way rather than an empty transcript: one quiet line counting the words
/// held and saying who tidies them, over ghost lines shaped like the version to come. The ghost
/// grows with the words while they arrive and stops at the stop's ceiling, so it says how long the
/// reply will read before it is written, and the words land where the ghost stood.
///
/// Every client draws it from here. It fades in only once the hold has lasted `appearsAfter`, so a
/// version that lands at once never flashes it, and everything that moves is read from the clock
/// against `since`, so a row rebuilt on every streamed token carries on where it was.
public struct CleanHolding: Sendable, Equatable, Hashable {
    public enum Phase: Sendable, Hashable {
        /// The agent is still writing the reply.
        case arriving
        /// The reply is written and a model is tidying it.
        case tidying
    }

    public let key: String
    public let phase: Phase
    /// The stop's name as the person calls it.
    public let name: String
    public let level: CleanLevel
    /// The words held so far.
    public let words: Int
    /// The model that tidies it.
    public let writer: String?
    /// When the hold began, which every motion is measured from.
    public let since: Date

    public init(
        key: String, phase: Phase, name: String, level: CleanLevel, words: Int, writer: String?, since: Date
    ) {
        self.key = key
        self.phase = phase
        self.name = name
        self.level = level
        self.words = words
        self.writer = writer
        self.since = since
    }

    /// `TAILSCODE_CLEAN_HOLDING=arriving|tidying` ends a transcript with a held Briefing reply, so
    /// the row can be photographed on any client without a model to tidy anything.
    public static let staged: CleanHolding? = {
        guard let pose = ProcessInfo.processInfo.environment["TAILSCODE_CLEAN_HOLDING"] else { return nil }
        let tidying = pose == "tidying"
        return CleanHolding(
            key: "staged:holding", phase: tidying ? .tidying : .arriving, name: CleanLevel.briefing.title,
            level: .briefing, words: tidying ? 412 : 187, writer: tidying ? "Apple Intelligence" : nil, since: Date())
    }()

    public static let appearsAfter: TimeInterval = 0.35
    public static let fadeIn: TimeInterval = 0.45
    /// One pass of light across the ghost, and how far each line lags the one above it.
    public static let sweepPeriod: TimeInterval = 1.9
    public static let lineLag: TimeInterval = 0.14
    /// The light's width as a share of a line.
    public static let sweepBand = 0.38
    public static let wordsPerLine = 11
    public static let mostLines = 4

    /// "Telegram · 212 words so far" while the agent writes, "✦ Telegram · tidying 412 words" while
    /// a model tidies.
    public var line: String {
        switch phase {
        case .arriving:
            return "\(name) · " + (words == 1 ? Localized.text("1 word so far") : Localized.text("%ld words so far", words))
        case .tidying:
            return "\u{2726} \(name) · " + Localized.text("tidying %ld words", words)
        }
    }

    /// The whole of it for a reader who cannot see the ghost, and as a tooltip.
    public var spoken: String {
        switch phase {
        case .arriving:
            return Localized.text("Reply on its way, %ld words so far. It shows at %@ once it is tidied.", words, name)
        case .tidying:
            guard let writer else { return Localized.text("Tidying %ld words to %@.", words, name) }
            return Localized.text("%@ is tidying %ld words to %@.", writer, words, name)
        }
    }

    /// Whether the ghost is in the model's ink: only once a model has the words.
    public var isTidying: Bool { phase == .tidying }

    /// The ghost's own fill, and the light's brightest, as alphas over the ink: the label's ink
    /// while the agent writes, the model's once it tidies.
    public var baseAlpha: Double { isTidying ? 0.10 : 0.07 }
    public var lightAlpha: Double { isTidying ? 0.38 : 0.16 }

    /// How many words the tidied version is expected to keep: the stop's ceiling, or about four in
    /// five at a stop that only takes sentences out.
    public var expectedWords: Int {
        guard let ceiling = level.wordCeiling else { return max(1, words * 4 / 5) }
        return max(1, min(words, ceiling))
    }

    /// Each ghost line's length as a share of the column: full lines a little ragged, as prose is,
    /// and the last as long as the words left over. The same key always draws the same ghost.
    public var lineWidths: [Double] {
        let count = min(Self.mostLines, max(1, (expectedWords + Self.wordsPerLine - 1) / Self.wordsPerLine))
        let seed = Self.seed(key)
        return (0..<count).map { index in
            let ragged = 0.86 + 0.14 * Self.unit(seed, index)
            guard index == count - 1 else { return ragged }
            let left = expectedWords - index * Self.wordsPerLine
            guard left < Self.wordsPerLine else { return 0.48 + 0.24 * Self.unit(seed, count + 7) }
            let share = Double(max(1, left)) / Double(Self.wordsPerLine)
            return max(0.22, min(ragged, 0.18 + 0.72 * share))
        }
    }

    /// How lit the row is at `now`, 0 before `appearsAfter` and 1 once it has faded in.
    public func opacity(at now: Date) -> Double {
        let into = now.timeIntervalSince(since) - Self.appearsAfter
        guard into > 0 else { return 0 }
        let t = min(1, into / Self.fadeIn)
        return 1 - pow(1 - t, 3)
    }

    /// How long until the row starts to appear, 0 once it has.
    public func delay(at now: Date) -> TimeInterval {
        max(0, Self.appearsAfter - now.timeIntervalSince(since))
    }

    /// Where line `index`'s pass of light is at `now`, 0 to 1 through its period.
    public func sweepPhase(line index: Int, at now: Date) -> Double {
        let elapsed = now.timeIntervalSince(since) - Double(index) * Self.lineLag
        let turns = elapsed / Self.sweepPeriod
        return turns - floor(turns)
    }

    /// The centre of the light, as a share of the line, for a phase: it enters and leaves fully
    /// off the line so a pass never starts or ends lit.
    public static func sweepCentre(_ phase: Double) -> Double {
        -sweepBand + phase * (1 + 2 * sweepBand)
    }

    private static func seed(_ key: String) -> UInt64 {
        key.utf8.reduce(UInt64(0xcbf2_9ce4_8422_2325)) { ($0 ^ UInt64($1)) &* 0x100_0000_01b3 }
    }

    private static func unit(_ seed: UInt64, _ index: Int) -> Double {
        var mixed = seed &+ UInt64(index + 1) &* 0x9e37_79b9_7f4a_7c15
        mixed = (mixed ^ (mixed >> 30)) &* 0xbf58_476d_1ce4_e5b9
        mixed = (mixed ^ (mixed >> 27)) &* 0x94d0_49bb_1331_11eb
        mixed ^= mixed >> 31
        return Double(mixed % 10_000) / 10_000
    }
}
