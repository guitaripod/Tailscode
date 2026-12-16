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

/// The single row the stream is writing into, paced and painted.
///
/// The reveal is counted in *rendered* characters, not source characters. That is the difference
/// between this and the obvious implementation: rendering a growing prefix of markdown re-parses
/// the paragraph on every frame, changes length unevenly as punctuation is eaten, and flashes the
/// markers of every token as it closes. Rendering the whole safe prefix once and revealing through
/// it costs one parse per arrival, moves at a genuinely constant rate, and can never show a
/// marker — the renderer has already eaten them all.
public struct LiveCascade: Sendable {
    /// A row first seen already this long was not written under our eyes: history, a chat switch,
    /// a reconnect replaying a finished answer. It is adopted whole rather than replayed.
    public static let adoptLimit = 260

    public private(set) var id: String?
    /// How many rendered characters are shown. Everything after them is laid out and drawn at zero
    /// alpha rather than cut off, which is the whole reason this reads as writing: the paragraph
    /// is measured once when it arrives and never again, so no glyph ever moves after it lands and
    /// no line ever re-wraps under the reader. A frame changes colours, never layout.
    public private(set) var revealed = 0
    /// How many rendered characters a client has *proved* are on screen.
    ///
    /// The reveal is arithmetic, and arithmetic paints nothing. Every client hands its live row's
    /// widget to the wave and stops diffing it, so a paint that quietly did not happen — the row is
    /// no longer the last one rendered, its widget was rebuilt between frames, the label is not
    /// where a row of that kind keeps its words — leaves the reader looking at a prefix while the
    /// pacer counts happily up to the end and reports nothing owed. So the debt is counted against
    /// what landed, never against what was computed: a reveal nobody can see is a reveal that never
    /// happened.
    public private(set) var landed = 0
    public private(set) var total = 0
    public private(set) var phase: Double = 0
    /// How many times the rendered text this row is revealing has changed: a new row, or more
    /// words arriving. A client keys the work that depends on the text (rendering it, comparing it
    /// with what a cell already holds) on this number instead of on the text, so a frame in which
    /// only colours moved never reads the answer.
    public private(set) var textRevision = 0
    /// Counts every change a frame can show: the text, the reveal, the band. A client that has
    /// painted a revision has painted this row as it stands.
    public private(set) var paintRevision = 0
    /// The band has left the tail and the reveal has caught up with everything that arrived: the
    /// row is a still picture until more words come, and no frame is owed.
    public private(set) var isResting = false
    private var cadence: StreamCadence
    private let tuning: CadenceTuning
    private var gateCut: Int?
    private var gateSince: Double = 0
    private var gateGaveUp = false
    private var gateMemo: CascadeGate.Memo?
    private var handed = 0
    private var handedRow: String?
    private var owedSince: Double?
    private var owedAt = -1
    private var wrote: [String: Int] = [:]
    private var wroteOrder: [String] = []

    public init(tuning: CadenceTuning = .standard) {
        self.tuning = tuning
        self.cadence = StreamCadence(tuning: tuning)
    }

    public var isActive: Bool { id != nil }
    public var isSettled: Bool { cadence.isSettled }
    public var rate: Double { cadence.rate }

    /// The band's position once it has left the tail: past the end of its reach, where it lights
    /// nothing, so a resting row is exactly a row with the band elsewhere.
    public static let restPhase: Double = 1

    /// How often to draw this row right now. A turn that is open and has nothing more to write
    /// costs no frames at all: the reveal has caught up, the band finishes the pass it is on, and
    /// the row holds still until the next words arrive.
    public var tempo: CascadeTempo {
        guard id != nil, !isResting else { return .stopped }
        return cadence.isSettled ? .activity : .display
    }

    /// The leading edge, sub-character, for a renderer that draws the edge rather than the
    /// characters behind it. Clamped to what has actually landed on screen, because an edge drawn
    /// ahead of a paint that did not happen is a nib hanging over blank paper.
    public var progress: Double { min(cadence.progress, Double(total)) }

    /// Whether the reader is still owed words: fewer characters are on screen than the row has, or
    /// the renderer is being held behind a markdown token that has not closed yet. The second half
    /// is the one a settled reveal hides — a row can have caught up with every character it was
    /// given and still be a sentence short, because the gate never handed the last clause over.
    ///
    /// Measured against `landed` rather than `revealed`, so the one failure a pacer cannot see —
    /// a frame that painted nothing — reads as the debt it is instead of as a finished row.
    public var owes: Bool { landed < total || (gateCut != nil && !gateGaveUp) }

    /// Whether the debt has gone unpaid long enough that nothing is going to pay it.
    ///
    /// Asked *at* a time rather than remembered from the last frame, because the failure this
    /// exists to catch is the frame never coming: a clock that stopped cannot notice that it
    /// stopped. A client that keeps its own slow second hand can ask this from there and know,
    /// without watching the reveal move, whether the row is still being written.
    public func stalled(at time: Double) -> Bool {
        guard owes, let owedSince else { return false }
        return time - owedSince >= tuning.patience
    }

    /// What the client should render: the markdown-safe prefix of the source. Held at the last
    /// position where no inline token is half-open, so the renderer never sees `**bold` without
    /// its closer and no answer ever flashes its punctuation.
    ///
    /// `markdown` is false for content that is not prose. The gate reads inline markdown, and code
    /// is full of characters that are markdown's punctuation and the language's syntax at the same
    /// time — `**kwargs`, `*ptr`, `self._value`, an odd number of backticks in a comment. Judged as
    /// markdown they are unclosed tokens, so a streaming code block does not type: it freezes
    /// behind the first one, dumps when the gate gives up, and freezes again. Code has no inline
    /// tokens to protect, so it has nothing to be held back for.
    public static func renderable(_ source: String, sealed: Bool, markdown: Bool = true) -> String {
        guard !sealed, markdown else { return source }
        let count = source.count
        let cut = CascadeGate.safeCut(source, at: count)
        guard cut < count else { return source }
        return String(source.prefix(cut))
    }

    /// The same gate, asked by the row that is being written, which is the only one that can tell
    /// waiting from stopping.
    ///
    /// The gate holds the renderer at a half-open token because the closer is a few characters
    /// behind — a wait the buffer is there to absorb. But a part ends where it ends: the agent
    /// stops writing and goes off to run something, and a marker that was going to close never
    /// does. `CascadeGate`'s window can only forgive a marker once enough *further* text arrives to
    /// push it out, and no further text is coming, so the clause behind it would sit unwritten for
    /// the rest of the turn. So the hold is timed from the cut rather than counted in characters:
    /// a cut that has not moved for `patience` is not a token waiting for its partner, it is the
    /// end of what the agent had to say, and the rest of the row is handed over as it stands.
    ///
    /// Given up is remembered against the cut it was given up at, and that is not bookkeeping: a
    /// gate that forgot would re-hold the same marker on the very next arrival, and the tail of the
    /// paragraph would appear and disappear once a second for the rest of the turn. The marker has
    /// been judged literal; it stays judged until the cut moves somewhere else.
    ///
    /// And whatever the gate decides, the row never hands back less than it has already handed
    /// over. The cut is not monotone — a marker ages out of the window while a later one is still
    /// open, a give-up is forgotten when the cut moves — and every one of those is text that was on
    /// screen leaving it again, which re-measures the paragraph and jumps the transcript under the
    /// reader. What has been shown has been shown: `handed` is the floor, and only a shorter source
    /// or a different row may lower it.
    ///
    /// Which is why the row has to be named here rather than left to `focus`. Every client asks
    /// what to render before it points the wave at the row — it has to, since the length it hands
    /// to `focus` is the length of what came back — so a floor and a give-up learned from the
    /// previous row are still standing when the next row asks its first question. A short new row
    /// against a tall old floor is handed over whole, unsafe punctuation and all, and then shrinks
    /// on its second arrival. The gate is per-row, so the row is an argument.
    public mutating func renderable(
        row: String, _ source: String, sealed: Bool, markdown: Bool = true, at time: Double
    ) -> String {
        if row != handedRow {
            handedRow = row
            handed = 0
            gateMemo = nil
            openGate()
        }
        let reading = CascadeGate.read(source, sealed: sealed || !markdown, memo: &gateMemo)
        let count = reading.count
        guard !sealed, markdown else { return handOver(source, count: count) }
        let cut = reading.cut
        guard cut < count else { return handOver(source, count: count) }
        if gateCut != cut {
            gateCut = cut
            gateSince = time
            gateGaveUp = false
        }
        if !gateGaveUp, time - gateSince < tuning.patience {
            let shown = max(cut, min(handed, count))
            guard shown < count else {
                handed = count
                return source
            }
            handed = shown
            return Self.prefix(source, count: count, keeping: shown)
        }
        gateGaveUp = true
        handed = count
        return source
    }

    /// The first `kept` characters of a text `count` long, found by stepping back from its end: the
    /// gate holds back a few characters of a long row, so walking the short way costs a clause
    /// rather than the whole answer on every arrival.
    private static func prefix(_ source: String, count: Int, keeping kept: Int) -> String {
        let end = source.index(source.endIndex, offsetBy: kept - count)
        return String(source[..<end])
    }

    /// The row has nothing half-open, so the gate has nothing to remember about it.
    private mutating func handOver(_ source: String, count: Int) -> String {
        openGate()
        handed = count
        return source
    }

    private mutating func openGate() {
        gateCut = nil
        gateGaveUp = false
    }

    /// Points the wave at the row the stream is writing into, with that row's rendered text.
    /// Passing nil lets go of it.
    /// Points the wave at a row whose length the client has measured in the units its own painter
    /// indexes by.
    ///
    /// "How long is this text" has three answers and every client needs a different one: UIKit and
    /// AppKit slice an `NSAttributedString` by UTF-16 code unit, Pango walks UTF-8 by code point,
    /// and Swift's `String.count` is grapheme clusters — which is none of them. A single emoji is
    /// one cluster, two UTF-16 units and one code point, so a reveal counted in clusters and
    /// painted in UTF-16 saturates before the end of the paragraph and leaves the last characters
    /// painted at zero alpha for good, reporting a settled row all the while. The count belongs to
    /// whoever does the indexing.
    ///
    /// The wave can refuse the row, and every client has to read `id` back rather than assume it
    /// took. A row is refused when it has already been written to that length: the last row of a
    /// finished answer is still the last row of the transcript when the next turn begins, and the
    /// server's account does not grow until it does, so the pacer is handed a completed paragraph
    /// and told a turn is running. Writing it out again is a lie about what is being written — the
    /// reader watches the previous answer typed a second time, and where a send goes busy at the
    /// keystroke that happens before the new turn has said a word. A row that genuinely grew while
    /// the wave was off it is taken up and resumes where the reader was left, because what is new
    /// about it is the tail and only the tail.
    ///
    /// `write` is a lump that landed whole under our eyes: a reply held until it was tidied. It is
    /// longer than `adoptLimit` and already sealed, which is what history looks like, and it is
    /// written from the start anyway. The paste rule does not apply. The reader waited for this text.
    public mutating func focus(
        _ id: String?, length: Int, sealed: Bool, at time: Double, write: Bool = false
    ) {
        focus(id, rendered: nil, length: length, sealed: sealed, at: time, write: write)
    }

    public mutating func focus(
        _ id: String?, rendered: String, sealed: Bool, at time: Double, write: Bool = false
    ) {
        focus(id, rendered: rendered, length: rendered.count, sealed: sealed, at: time, write: write)
    }

    private mutating func focus(
        _ id: String?, rendered _: String?, length: Int, sealed: Bool, at time: Double, write: Bool
    ) {
        guard let id else {
            letGo()
            return
        }
        if id != self.id {
            let shown = wrote[id] ?? 0
            guard length > shown else {
                letGo()
                return
            }
            letGo()
            self.id = id
            total = length
            cadence = StreamCadence(tuning: tuning)
            if write {
                cadence.beginSealedWrite(total)
            } else if total > Self.adoptLimit || sealed {
                cadence.adopt(total)
            } else {
                if shown > 0 { cadence.adopt(shown) }
                cadence.observe(available: total, sealed: sealed)
            }
            revealed = cadence.revealed
            landed = min(shown, revealed)
            phase = StreamCascade.phase(at: time)
            isResting = false
            textRevision += 1
            paintRevision += 1
            markDebt(at: time)
            return
        }
        let grew = length != total
        total = length
        cadence.observe(available: total, sealed: sealed || write)
        revealed = min(revealed, total)
        landed = min(landed, total)
        if grew {
            textRevision += 1
            paintRevision += 1
        }
        if !cadence.isSettled { isResting = false }
        markDebt(at: time)
    }

    /// Lets go of whatever row is focused, remembering that it was written.
    ///
    /// Letting go is the moment a row becomes whole: every client renders the full text the instant
    /// the wave is off it — that is what settling, handing over and giving up all do — so what the
    /// reader has seen of that row is its length, not the reveal's last count. Remembering it is
    /// what makes taking the row up again answerable, and forgetting it is the whole of the
    /// rewind: a finished answer pointed at a fresh cadence starts from nothing and is written out
    /// a second time under a reader who already read it.
    private mutating func letGo() {
        if let id, total > 0 {
            let seen = max(total, wrote[id] ?? 0)
            if wrote.updateValue(seen, forKey: id) == nil {
                wroteOrder.append(id)
                if wroteOrder.count > Self.memory {
                    let dropped = wroteOrder.removeFirst()
                    wrote.removeValue(forKey: dropped)
                }
            }
        }
        self.id = nil
        revealed = 0
        landed = 0
        total = 0
        isResting = false
        cadence = StreamCadence(tuning: tuning)
        owedSince = nil
        owedAt = -1
    }

    /// How many rows back the wave remembers having written. A transcript is unbounded and this is
    /// not a cache of anything — it only has to outlive the few rows at the end of a conversation
    /// that a new turn can still be pointed at.
    private static let memory = 64

    /// What the client just proved it put on screen, which is the only number the debt is timed
    /// against. A client that painted nothing says nothing, and the clock keeps running.
    public mutating func lands(_ shown: Int, at time: Double) {
        guard id != nil else { return }
        landed = min(max(shown, 0), total)
        markDebt(at: time)
    }

    /// When the reader was last paid. The clock restarts every time a character actually reaches
    /// the screen and every time the debt is cleared; it keeps running while the same characters
    /// stay owed, which is the only state that means nothing is writing this row any more.
    private mutating func markDebt(at time: Double) {
        guard owes else {
            owedSince = nil
            owedAt = -1
            return
        }
        if owedSince == nil || landed != owedAt {
            owedSince = time
            owedAt = landed
        }
    }

    /// Advances one frame. Returns true when the row needs repainting — either the reveal moved,
    /// or the band did.
    ///
    /// A row whose reveal has caught up lets the band finish the pass it is on and then rests: the
    /// band is parked at `restPhase`, that last frame is reported once, and every later call
    /// answers false until the cadence has something to reveal again. A client reads `tempo` to
    /// stop its clock while the row rests; a client that keeps ticking is merely told, correctly,
    /// that there is nothing to paint.
    @discardableResult
    public mutating func advance(to time: Double) -> Bool {
        guard id != nil else { return false }
        let moved = cadence.advance(to: time)
        if moved { revealed = cadence.revealed }
        markDebt(at: time)
        if isResting {
            if cadence.isSettled { return false }
            isResting = false
        }
        let previous = phase
        let absolute = StreamCascade.phase(at: time)
        if cadence.isSettled, !moved, absolute < previous {
            phase = Self.restPhase
            isResting = true
            paintRevision += 1
            return true
        }
        phase = absolute
        let changed = moved || abs(phase - previous) > 0.002 || phase < previous
        if changed { paintRevision += 1 }
        return changed
    }

    /// The wave over the rendered tail, measured back from the last visible glyph.
    public func sample(distance: Int) -> CascadeSample {
        StreamCascade.sample(distance: distance, phase: phase)
    }
}
