import Foundation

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
    private var standing: Set<String> = []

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
        if standing.contains(row) { return handOver(source, count: source.count) }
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
    /// A row that was already there when the page opened is refused the same way (`found`).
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
            if standing.remove(id) != nil, !write { remember(id, length: length) }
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
        if let id, total > 0 { remember(id, length: total) }
        self.id = nil
        revealed = 0
        landed = 0
        total = 0
        isResting = false
        cadence = StreamCadence(tuning: tuning)
        owedSince = nil
        owedAt = -1
    }

    /// Notes that `length` characters of a row are on screen whole.
    private mutating func remember(_ id: String, length: Int) {
        let seen = max(length, wrote[id] ?? 0)
        guard wrote.updateValue(seen, forKey: id) == nil else { return }
        wroteOrder.append(id)
        guard wroteOrder.count > Self.memory else { return }
        wrote.removeValue(forKey: wroteOrder.removeFirst())
    }

    /// Names the rows that were already there: what a chat was holding when its screen opened, and
    /// what a read brought after the stream had been away (`StandingRows` says when).
    ///
    /// A length cannot tell a finished row from a new one. `adoptLimit` took anything short for a
    /// row born under our eyes, so a chat whose last words were a sentence, left open by work the
    /// agent had put in the background, had that sentence written out again every time it was
    /// entered. A row named here is shown whole and refused, gate and all, and only the words that
    /// are added to it afterwards are written. The row being written now is left to finish.
    ///
    /// Only the end of the page can ever be written, so only the end of `ids` is kept.
    public mutating func found(_ ids: some BidirectionalCollection<String>) {
        standing = Set(ids.suffix(Self.memory))
        if let id { standing.remove(id) }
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
