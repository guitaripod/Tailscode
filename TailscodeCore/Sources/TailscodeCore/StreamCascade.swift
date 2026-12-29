import Foundation

/// How the pacer spends what it has.
///
/// Text does not leave a model the way it is read. It arrives in lumps — two hundred characters at
/// once, then nothing for four hundred milliseconds, then a single word — so a transcript that
/// paints each lump as it lands reads as a stutter. The answer is the one every media player
/// reached: hold a buffer, and play out of the buffer at a speed that changes slowly. The network
/// fills the buffer; the buffer feeds the eye; the two are never wired to each other directly.
public struct CadenceTuning: Sendable {
    /// How much text the hand tries to keep in front of it, in seconds of the model's own pace.
    /// This is the whole budget the smoothing has to spend: the reveal trails what has arrived by
    /// about this much, and a lump that lands while the buffer holds is absorbed rather than seen.
    public var buffer: Double
    /// How long the hand takes to let the buffer refill once it has dipped below that level. Text
    /// above the level is written off on `buffer`, as fast as a lump deserves; a shortfall is
    /// made up slowly, so a model that hesitates reads as a hand easing rather than one that
    /// sprints to the last word and stops dead.
    public var settle: Double
    /// How long a change of speed takes to take effect. Long on purpose — the point of a buffer is
    /// that the hand does not react to the network, and a rate that chases every arrival is the
    /// stutter with extra steps.
    public var response: Double
    /// The slowest the hand may write while it still has anything to say.
    public var minimumRate: Double
    /// The fastest it may write while the model is slower than this. It is a floor on the
    /// ceiling rather than the ceiling: a model that produces text faster than a hand could write
    /// it is written at the model's own speed — the reveal may never fall behind an arrival rate
    /// for good, because a buffer that only grows ends as a paste, and a paste is the one thing the
    /// pacer exists to prevent.
    public var maximumRate: Double
    /// How much faster than the measured arrival rate the hand may write, so a backlog that built
    /// up while the rate was being learned is worked off rather than carried to the end of the
    /// turn.
    public var headroom: Double
    /// How long a change in the arrival rate takes to be believed. Shorter than `response`, since
    /// the arrival rate is what decides whether the hand can keep up at all.
    public var arrivalResponse: Double
    /// The buffer may never be drained faster than this, whatever the rate says. It is what turns
    /// running out into decelerating: the reveal glides toward empty instead of hitting it, so a
    /// model that pauses to think looks like a hand pausing rather than a frame dropping.
    public var floorTime: Double
    /// Once the turn is over there is nothing left to buffer against, so the tail lands.
    public var sealedBuffer: Double
    public var sealedResponse: Double
    /// Past this much unshown text it is not a stream, it is a paste — history arriving, a tool
    /// dumping a wall of output, a reconnect replaying. Nobody wants to watch that type.
    public var flush: Int
    /// A paste is also measured in time: a backlog past `flush` is still a stream while the hand,
    /// at the speed it is allowed, would clear it within this many seconds. A fast model fills
    /// `flush` in under a second of ordinary writing, and snapping that to the screen every time
    /// the ceiling lagged the model would be the stutter with extra steps.
    public var flushTime: Double
    /// How long the reveal may owe the reader text without moving, and how long the renderer may be
    /// held behind a token that has not closed, before the row is handed over whole.
    ///
    /// Both halves of a paced row assume text keeps arriving, and a turn is full of moments where
    /// it stops: a part ends and the agent goes off to run something for four minutes, a frame
    /// clock stops being served, a socket half-dies while heartbeats keep it looking alive. Every
    /// one of those leaves a paragraph sitting mid-sentence with nothing coming to finish it, which
    /// is a worse lie than an unmatched asterisk or a paste. So the debt is timed: past this, the
    /// row is not being written any more, and the rest of it is owed to the reader now.
    public var patience: Double

    public init(
        buffer: Double = 0.42, settle: Double = 1.1, response: Double = 0.55,
        minimumRate: Double = 26, maximumRate: Double = 380,
        headroom: Double = 1.25, arrivalResponse: Double = 0.6,
        floorTime: Double = 0.10,
        sealedBuffer: Double = 0.16, sealedResponse: Double = 0.22,
        flush: Int = 1600, flushTime: Double = 2.5, patience: Double = 1.0
    ) {
        self.buffer = buffer
        self.settle = settle
        self.response = response
        self.minimumRate = minimumRate
        self.maximumRate = maximumRate
        self.headroom = headroom
        self.arrivalResponse = arrivalResponse
        self.floorTime = floorTime
        self.sealedBuffer = sealedBuffer
        self.sealedResponse = sealedResponse
        self.flush = flush
        self.flushTime = flushTime
        self.patience = patience
    }

    public static let standard = CadenceTuning()
}

/// The pacer: arrivals in, a monotone reveal out, at a speed that moves like a hand rather than
/// like a network.
public struct StreamCadence: Sendable {
    public private(set) var revealed: Int = 0
    public private(set) var available: Int = 0
    public private(set) var rate: Double = 0
    public private(set) var sealed: Bool = false
    /// How fast text has been arriving, in characters per second, smoothed over
    /// `arrivalResponse`. The hand's ceiling follows it, so a model faster than the ceiling was
    /// written for is written at its own speed rather than capped and then pasted.
    public private(set) var arrivalRate: Double = 0
    private var arrived = 0
    private var carry: Double = 0
    private var clock: Double?
    /// A finished lump being written on purpose. The flush rule would paste it; it was held until
    /// it was tidied, and it is owed as writing.
    private var suppressPaste = false
    private let tuning: CadenceTuning

    public init(tuning: CadenceTuning = .standard) {
        self.tuning = tuning
    }

    public var backlog: Int { max(0, available - revealed) }
    public var isSettled: Bool { revealed >= available }

    /// Where the edge actually is, sub-character.
    ///
    /// `revealed` is the count a painter can slice a string at, so it is a whole number and it
    /// steps. At the pacer's floor rate that step lands once every four or five frames, which a
    /// renderer that only changes a glyph's colour never shows — but one that moves the edge
    /// itself would draw as a stutter in the one effect whose entire purpose is to not be one. So
    /// the carry is published beside the count: whoever paints characters takes `revealed`, and
    /// whoever draws the edge takes this.
    public var progress: Double { Double(revealed) + (backlog > 0 ? min(carry, 1) : 0) }

    /// What the stream has produced so far. Text only grows during a turn, but a re-render can
    /// hand over a shorter string — a fence closing moves a segment's boundary — and the reveal
    /// clamps rather than pretending to have shown characters that no longer exist.
    public mutating func observe(available count: Int, sealed: Bool) {
        if count > available { arrived += count - available }
        available = count
        self.sealed = sealed
        if revealed > count {
            revealed = count
            carry = 0
        }
    }

    /// Shows everything at once: the row was not written under our eyes, so there is nothing to
    /// animate. History, a chat switch, a reconnect.
    public mutating func adopt(_ count: Int) {
        available = count
        revealed = count
        carry = 0
        rate = 0
        arrivalRate = 0
        arrived = 0
        suppressPaste = false
    }

    /// Starts a finished lump from nothing, to be written at the sealed hand. A backlog this long
    /// is otherwise a paste. This one was held until it was tidied, and the reader is still owed
    /// the writing.
    public mutating func beginSealedWrite(_ count: Int) {
        available = count
        revealed = 0
        carry = 0
        rate = 0
        arrivalRate = 0
        arrived = 0
        sealed = true
        suppressPaste = true
    }

    /// The fastest the hand may write right now: the tuned maximum, or the model's own pace with
    /// headroom when the model is the faster of the two.
    public var ceiling: Double {
        max(tuning.maximumRate, arrivalRate * tuning.headroom)
    }

    /// Moves the reveal to where it should be at `time`. Returns true when the visible prefix
    /// actually changed, so a caller can skip re-laying-out text on a frame that would paint the
    /// same glyphs.
    @discardableResult
    public mutating func advance(to time: Double) -> Bool {
        defer { clock = time }
        guard let previous = clock else { return false }
        let elapsed = min(max(time - previous, 0), 0.1)
        guard elapsed > 0 else { return false }
        let ceiling = self.ceiling
        if !suppressPaste, backlog > tuning.flush, Double(backlog) > ceiling * tuning.flushTime {
            revealed = available
            carry = 0
            rate = 0
            arrived = 0
            return true
        }
        arrivalRate +=
            (Double(arrived) / elapsed - arrivalRate) * (1 - exp(-elapsed / tuning.arrivalResponse))
        arrived = 0
        guard backlog > 0 else {
            carry = 0
            return false
        }
        let want: Double
        if sealed {
            want = Double(backlog) / tuning.sealedBuffer
        } else {
            let excess = Double(backlog) - arrivalRate * tuning.buffer
            want = arrivalRate + excess / (excess >= 0 ? tuning.buffer : tuning.settle)
        }
        let goal = min(max(want, tuning.minimumRate), ceiling)
        let tau = sealed ? tuning.sealedResponse : tuning.response
        rate += (goal - rate) * (1 - exp(-elapsed / tau))
        let spendable = Double(backlog) / max(tuning.floorTime, 0.001)
        carry += min(rate, spendable) * elapsed
        let step = Int(carry)
        guard step > 0 else { return false }
        carry -= Double(step)
        let before = revealed
        revealed = min(available, revealed + step)
        return revealed != before
    }
}

/// How far the renderer is allowed to get ahead of the closing half of a markdown token.
///
/// Markdown is punctuation that disappears. Render `**bold` while its closer is still in flight
/// and the asterisks show for a few frames and are then swallowed — the sentence twitches as it is
/// written. So the *renderer* is held at the last position where nothing is half-open. The reveal
/// is not held: it keeps playing out of the buffer, and merely stops being topped up until the
/// token closes, which the buffer is there to absorb.
///
/// Parity is counted from the start of the text and only *honoured* within a window. Both halves
/// matter. Counting from the start is not an optimisation to skip: a scan that begins in the
/// middle assumes nothing is open, so the first closer it meets reads as an opener and every
/// marker after it is inverted. Honouring only recent markers is what keeps one unmatched asterisk
/// from stalling an entire answer — a marker that has gone this long without a partner is
/// arithmetic or a bullet, and showing it beats freezing the paragraph behind it.
///
/// A marker is read together with the character after it, and at the end of an unsealed buffer
/// there is no character after it: a trailing `*` reads as literal punctuation and a trailing `]`
/// reads as the end of a bracket, and the very next token can reverse both. A reversed verdict
/// moves the cut backwards, which is text leaving the screen. So a final character whose meaning
/// the next arrival decides is simply not offered yet — one glyph held for one arrival, against a
/// buffer that is four hundred milliseconds deep.
public enum CascadeGate {
    public static let window = 168

    /// The largest cut at or below `index` that leaves no inline token open. `sealed` means the
    /// turn is over and nothing more is coming — a marker that never found its partner is literal
    /// after all, so the gate stops holding it back.
    public static func safeCut(_ characters: [Character], at index: Int, sealed: Bool = false)
        -> Int
    {
        scan(characters, count: characters.count, at: index, sealed: sealed)
    }

    /// The same gate asked of the text itself.
    ///
    /// The gate runs once per arrival, on the whole answer so far, and an answer arrives a
    /// thousand times. Turning that answer into `[Character]` to read it costs sixteen bytes a
    /// character every time — an answer's worth of garbage per token, which is what a heap that
    /// only ever grows is made of. The walk needs the current character, the one after it and the
    /// one before, and a string can give all three without being taken apart first.
    public static func safeCut(_ source: String, at index: Int, sealed: Bool = false) -> Int {
        scan(source, count: source.count, at: index, sealed: sealed)
    }

    /// Where the last reading of a growing text stood: the walk's state just before a character
    /// that was not the last one, and the text it was read from.
    ///
    /// Parity is counted from the start of the text, and the walk that counts it is a left-to-right
    /// state machine, so everything it learned up to a point is still true of the same text grown
    /// longer. Only the last character can change under an append (a combining mark or a joiner
    /// arriving makes it a different cluster), and every decision reads the character after it,
    /// which is why the memo stops one character short of where the text ended.
    public struct Memo: Sendable {
        fileprivate let source: String
        fileprivate let offset: Int
        fileprivate let walk: Walk
    }

    /// What the whole of a text reads as: how many characters it has, and how far a renderer may
    /// go into it without meeting a half-open token.
    public struct Reading: Sendable, Equatable {
        public let count: Int
        public let cut: Int
    }

    /// The gate over the whole of a text that grows at its end, picking up where the reading of
    /// the same text, shorter, left off.
    ///
    /// A row being written is gated on every arrival, and counting from the start each time made an
    /// answer's gate cost the square of its length: milliseconds per token for a long paragraph,
    /// on the main thread of every client. With the memo each arrival reads only what arrived. A
    /// text that is not the last one grown longer (rewritten, shortened, a different row) is read
    /// from the start, so the answer is always the one a full reading gives.
    public static func read(_ source: String, sealed: Bool = false, memo: inout Memo?) -> Reading {
        var walk = Walk()
        var cursor = source.startIndex
        if let held = memo, extends(source, held.source) {
            walk = held.walk
            cursor = source.utf8.index(source.utf8.startIndex, offsetBy: held.offset)
        }
        var resume: (index: String.Index, walk: Walk)?
        while cursor < source.endIndex {
            let after = source.index(after: cursor)
            let next: Character? = after < source.endIndex ? source[after] : nil
            if next != nil { resume = (cursor, walk) }
            let step = walk.read(source[cursor], next: next)
            walk.previous = source[cursor]
            walk.position += 1
            cursor = after
            if step == 2, cursor < source.endIndex {
                walk.previous = source[cursor]
                walk.position += 1
                cursor = source.index(after: cursor)
            }
        }
        if let resume {
            memo = Memo(
                source: source,
                offset: source.utf8.distance(from: source.utf8.startIndex, to: resume.index),
                walk: resume.walk)
        } else {
            memo = nil
        }
        let count = walk.position
        guard count > 0, !sealed else { return Reading(count: count, cut: count) }
        return Reading(count: count, cut: walk.cut(limit: count))
    }

    /// Whether `text` is `prefix` with more written after it, compared as bytes.
    private static func extends(_ text: String, _ prefix: String) -> Bool {
        let length = prefix.utf8.count
        guard text.utf8.count >= length else { return false }
        let compared = text.utf8.withContiguousStorageIfAvailable { whole in
            prefix.utf8.withContiguousStorageIfAvailable { start in
                length == 0 || memcmp(whole.baseAddress!, start.baseAddress!, length) == 0
            }
        }
        if case let same?? = compared { return same }
        return text.utf8.starts(with: prefix.utf8)
    }

    /// A marker is a slot, not a string: seven of them exist, and naming one by building a
    /// `String` at every asterisk is an allocation for a fact the type system already holds.
    fileprivate enum Marker: Int {
        case backtick, star, underscore, doubleStar, doubleUnderscore, doubleTilde, bracket
    }

    /// The seven open markers as seven plain fields, so a walk can be copied to remember where it
    /// stood without a heap allocation for every character it remembers.
    fileprivate struct Pending: Sendable {
        var backtick: Int?
        var star: Int?
        var underscore: Int?
        var doubleStar: Int?
        var doubleUnderscore: Int?
        var doubleTilde: Int?
        var bracket: Int?

        subscript(marker: Marker) -> Int? {
            get {
                switch marker {
                case .backtick: return backtick
                case .star: return star
                case .underscore: return underscore
                case .doubleStar: return doubleStar
                case .doubleUnderscore: return doubleUnderscore
                case .doubleTilde: return doubleTilde
                case .bracket: return bracket
                }
            }
            set {
                switch marker {
                case .backtick: backtick = newValue
                case .star: star = newValue
                case .underscore: underscore = newValue
                case .doubleStar: doubleStar = newValue
                case .doubleUnderscore: doubleUnderscore = newValue
                case .doubleTilde: doubleTilde = newValue
                case .bracket: bracket = newValue
                }
            }
        }

        var all: [Int?] {
            [backtick, star, underscore, doubleStar, doubleUnderscore, doubleTilde, bracket]
        }
    }

    /// The gate's reading of a text so far, one character at a time. The caller moves `previous`
    /// and `position` along; `read` decides what the character means and how many it consumed.
    fileprivate struct Walk: Sendable {
        var pending = Pending()
        var previous: Character?
        var position = 0
        var undecidedTail = false

        private mutating func toggle(_ marker: Marker) {
            pending[marker] = pending[marker] == nil ? position : nil
        }

        /// Reads the character at `position` with the one after it (nil at the end of what may be
        /// read) and answers how many characters that took: two for a doubled marker, else one.
        mutating func read(_ character: Character, next: Character?) -> Int {
            switch character {
            case "`":
                toggle(.backtick)
            case "*", "_":
                let doubled = next == character
                if !doubled, character == "_",
                    previous?.isLetter == true || previous?.isNumber == true
                {
                    return 1
                }
                if !doubled, next == " " { return 1 }
                if !doubled, next == nil {
                    undecidedTail = true
                    return 1
                }
                let marker: Marker
                switch (character, doubled) {
                case ("*", false): marker = .star
                case ("*", true): marker = .doubleStar
                case (_, false): marker = .underscore
                default: marker = .doubleUnderscore
                }
                toggle(marker)
                return doubled ? 2 : 1
            case "~":
                guard next == "~" else {
                    if next == nil { undecidedTail = true }
                    return 1
                }
                toggle(.doubleTilde)
                return 2
            case "[":
                pending[.bracket] = position
            case "]":
                if next == nil { undecidedTail = true }
                if next != "(" { pending[.bracket] = nil }
            case ")":
                pending[.bracket] = nil
            default:
                break
            }
            return 1
        }

        func cut(limit: Int) -> Int {
            var earliest: Int?
            for open in pending.all {
                guard let open, open >= limit - window else { continue }
                if earliest == nil || open < earliest! { earliest = open }
            }
            return min(earliest ?? limit, undecidedTail ? limit - 1 : limit)
        }
    }

    private static func scan<C: Collection>(
        _ characters: C, count: Int, at index: Int, sealed: Bool
    ) -> Int where C.Element == Character {
        let limit = min(index, count)
        guard limit > 0, !sealed else { return max(0, limit) }
        var walk = Walk()
        var cursor = characters.startIndex
        while walk.position < limit {
            let next: Character? =
                walk.position + 1 < limit ? characters[characters.index(after: cursor)] : nil
            let step = walk.read(characters[cursor], next: next)
            for _ in 0..<step {
                walk.previous = characters[cursor]
                cursor = characters.index(after: cursor)
                walk.position += 1
                if walk.position >= limit { break }
            }
        }
        return walk.cut(limit: limit)
    }
}

/// One frame of the wave, at one character's distance behind the leading edge.
public struct CascadeSample: Sendable, Equatable {
    /// How hot this glyph still is: 1 at the edge, 0 once the wave has passed. Clients spend it as
    /// a blend from the settled text colour toward the theme's leading-edge colour.
    public let heat: Double
    /// The travelling specular band, independent of the reveal, so a turn that stalls on a tool
    /// still breathes instead of freezing mid-sentence.
    public let shimmer: Double
    /// Glyph entry: a character arrives faint and lands within a few positions, so the edge
    /// dissolves into the page rather than ending in a hard chop.
    public let alpha: Double

    public init(heat: Double, shimmer: Double, alpha: Double) {
        self.heat = heat
        self.shimmer = shimmer
        self.alpha = alpha
    }

    /// How far toward the leading-edge colour this glyph should be pulled, heat and shimmer
    /// resolved into the single number every client blends with. One effect, three toolkits: the
    /// arithmetic lives here so a phone and two desktops cannot drift apart on what it looks like.
    public var pull: Double { min(1, heat * 0.86 + shimmer * 0.55) }

    public static let settled = CascadeSample(heat: 0, shimmer: 0, alpha: 1)
}

/// The look of the reveal: a wave of the theme's own colour trailing the last written character,
/// with a specular band running back through it.
///
/// The wave is defined in characters behind the edge rather than in seconds since a glyph landed.
/// That is deliberate: the cadence already smooths speed, so distance is proportional to age, and
/// a distance-based wave needs no per-character timestamps, survives a re-render, and looks
/// identical at 60 and 120 Hz.
public enum StreamCascade {
    /// How many characters the colour wave covers.
    public static let span = 26
    /// How many characters a glyph takes to go from faint to solid. Short: a long fade is a
    /// paragraph with a blurry edge, which reads as bad rendering rather than as motion.
    public static let entry = 2.2
    /// How faint a glyph is allowed to be on arrival. Never zero — a character that appears from
    /// nothing pops, one that appears from a whisper is written.
    public static let entryFloor = 0.28
    /// The specular band's width, in characters.
    public static let shimmerWidth = 8.5
    /// How far back the band travels before it starts again.
    public static let shimmerReach = 78.0
    /// How long one pass of the band takes.
    public static let shimmerPeriod = 2.4
    /// How brightly the band burns at its centre.
    public static let shimmerPeak = 0.5

    /// The band's position within its pass, from a monotonic clock. Clients hand over their own
    /// frame time; the phase is the only thing that has to agree between them.
    public static func phase(at time: Double) -> Double {
        let cycle = time.truncatingRemainder(dividingBy: shimmerPeriod)
        return (cycle < 0 ? cycle + shimmerPeriod : cycle) / shimmerPeriod
    }

    public static func sample(distance: Int, phase: Double, span: Int = span) -> CascadeSample {
        guard distance >= 0 else { return .settled }
        let reach = max(1, span)
        let normalized = min(1, Double(distance) / Double(reach))
        let heat = pow(1 - normalized, 2.2)
        let centre = shimmerReach * phase
        let offset = (Double(distance) - centre) / shimmerWidth
        let band = exp(-0.5 * offset * offset)
        let fade = 1 - min(1, Double(distance) / shimmerReach)
        let shimmer = band * fade * fade * shimmerPeak
        let entered = min(1, pow((Double(distance) + 0.6) / entry, 0.8))
        return CascadeSample(
            heat: heat, shimmer: shimmer, alpha: entryFloor + (1 - entryFloor) * entered)
    }

    /// The leading edge's colour while ultracode is on: the shared rainbow, sampled by phase, so
    /// the special powers are legible in the writing and not only around the prompt box.
    public static func rainbow(at phase: Double) -> (red: Double, green: Double, blue: Double) {
        let stops = Ultracode.rainbowStops
        let span = Double(stops.count - 1)
        let position = min(max(phase, 0), 1) * span
        let index = min(stops.count - 2, Int(position))
        let mix = position - Double(index)
        let start = stops[index]
        let end = stops[index + 1]
        return (
            start.red + (end.red - start.red) * mix,
            start.green + (end.green - start.green) * mix,
            start.blue + (end.blue - start.blue) * mix
        )
    }

    /// The beat between two rows arriving, and the furthest into the future any row may be pushed.
    ///
    /// A client that queues entrances against a clock of its own rather than against a position in
    /// one batch needs both numbers, not the delay for an index — a batch that restarts its stagger
    /// at zero is what lets a later row become readable while the gap above it is still blank. The
    /// ceiling is what keeps a burst of forty rows from staggering for two seconds.
    public static let entranceStep = 0.045
    public static let entranceCeiling = 0.34

    /// A row's share of the entrance stagger. New rows do not all appear at once — a tool row, its
    /// picture and the prose after it arrive as a run — so they land in order, a beat apart, and
    /// the transcript grows in one direction instead of blinking.
    public static func entranceDelay(index: Int, of count: Int, step: Double = entranceStep)
        -> Double
    {
        guard count > 1 else { return 0 }
        return min(entranceCeiling, Double(max(0, index)) * step)
    }

    /// Ease-out for entrances and for the empty-to-first-row handoff, shared so the whole product
    /// moves with one curve.
    public static func ease(_ t: Double) -> Double {
        let clamped = min(max(t, 0), 1)
        return 1 - pow(1 - clamped, 3)
    }
}

/// How often a client should draw the row the stream is writing into: not at all while the row
/// holds still, at the activity tempo (`ActivityTuning.frameRate`) while only the shimmer band is
/// moving, and at the display's own rate while characters are being revealed, because that is a
/// renderer putting words on screen and not a mark stating a fact.
public enum CascadeTempo: Sendable, Equatable {
    case stopped
    case activity
    case display
}
