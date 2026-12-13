import Foundation

/// What a collapsed turn says about itself, as data: the numbers, the zones it used, the sentence
/// that sums it up, and the head's lights. A card is recognisable by which parts of the head are
/// lit, so the lights are the same rule the small glyph draws with (radius `44 + 12 x min(n, 4)`
/// design units at opacity `.62 + .1 x min(n, 4)`), and a zone with no steps has no light at all.
///
/// Every word comes from `NeuralReading` and the catalogue; a client decides only how a chip, a
/// light or the edge is painted.
public struct NeuralBrainCard: Sendable, Equatable {
    /// The parts of a card a narrow row may drop. The picture, the headline, Replay and Rows stay.
    public enum Part: Sendable, Hashable, CaseIterable {
        case picture
        case headline
        case zoneStrip
        case digest
        case replay
        case rows
    }

    /// What the left edge of the card wears.
    public enum Edge: Sendable, Equatable {
        case settled
        case failed
        case waiting
        case stopped
        case running
    }

    /// One thing the headline says, in the tone of what it means; a nil tone is the ordinary ink.
    public struct Piece: Sendable, Equatable {
        public enum Kind: Sendable, Equatable {
            case count
            case duration
            case tally
            /// What a failed turn failed on: "1 step failed", in the danger ink.
            case failure
            /// The errors a done turn got past: "4 errors on the way", in the quiet ink.
            case detours
            /// A turn that is waiting on the person or was stopped says so where a failure would.
            case state
            /// Claims of the answer the turn does not back: "1 claim not shown", in attention.
            case claims
        }

        public let kind: Kind
        public let text: String
        public let tone: NeuralTone?
    }

    /// The count as the display number, then duration, tally, and the failure or the detours.
    public struct Headline: Sendable, Equatable {
        /// The tool count, or the step count for a turn that only thought or spoke.
        public let number: Int
        public let pieces: [Piece]

        public var count: String { pieces.first?.text ?? "" }
        public func piece(_ kind: Piece.Kind) -> Piece? { pieces.first { $0.kind == kind } }
    }

    /// How a zone's ring is drawn: none, or solid around the zone a failed turn failed in. An
    /// error the turn got past draws nothing on the head.
    public enum RingStyle: Sendable, Equatable {
        case none
        case failedSolid
    }

    /// A zone the turn used. `tone` is `.zone` unless the zone holds the step a failed turn
    /// failed on, or a step waiting on the person.
    public struct ZoneChip: Sendable, Equatable {
        public let zone: NeuralZone
        public let label: String
        public let count: Int
        public let tone: NeuralNodeTone

        /// A chip sits on the canvas: the corrected palette.
        public var toneSet: NeuralToneSet { NeuralToneSet.set(for: .chip) }
    }

    /// A soft light centred on a zone's well.
    public struct Light: Sendable, Equatable {
        public let zone: NeuralZone
        public let center: NeuralPoint
        public let radius: Double
        public let strength: Double
        public let count: Int
        /// The ring on the zone a failed turn failed in, in the glyph's geometry.
        public let ring: NeuralGlyph.Ring?
        public let ringStyle: RingStyle
        /// The ring's tone: red, because only a failed turn wears one.
        public var ringTone: NeuralTone { ringStyle == .failedSolid ? .danger : .quiet }
        /// The head is dark in every theme: the lights wear the lifted tones.
        public var toneSet: NeuralToneSet { NeuralToneSet.set(for: .cardLight) }
        /// The ring on the zone a failed turn failed in.
        public var failureRing: NeuralGlyph.Ring? { ringStyle == .failedSolid ? ring : nil }

        /// The strength with the pointer on the card: 15 percent more, never past full.
        public func strength(hovered: Bool) -> Double {
            hovered ? min(1, strength * NeuralBrainCard.hoverLift) : strength
        }
    }

    /// The agent's own first words, which are the card's third line when it said anything.
    public struct Quote: Sendable, Equatable {
        /// The model's family name: "Fable".
        public let speaker: String
        /// Its first note on one line, whole: `quoteLine(fittingChars:)` cuts it.
        public let words: String
    }

    /// The lights rise by this much while the pointer is on the card.
    public static let hoverLift = 1.15

    public let turnID: String
    public private(set) var headline: Headline
    public let chips: [ZoneChip]
    /// One clause per thing the work did: "Ran 18 commands", "Read 3 files".
    public let digestClauses: [String]
    public let lights: [Light]
    /// The tone the eye wears: the state's, or `.identity` for a turn that ended well.
    public let eyeTone: NeuralTone
    public let edge: Edge
    /// What the sentence a screen reader says for the whole card.
    public let spoken: String
    /// What the agent said first, nil for a turn that said nothing.
    public private(set) var quote: Quote?
    /// The third line is the turn in short and not the agent's first words; true when a model
    /// wrote it, so a client draws its heading in the model's ink.
    public private(set) var told: Bool?

    public var hasQuote: Bool { quote != nil }

    /// The card with the turn in short as its third line: the telling's title where the
    /// speaker's name stood and its sentence where the first note did. A turn's first words say
    /// how it began; a card is read to learn what the turn is for and what it came to.
    public func telling(_ line: NeuralGistLine?) -> NeuralBrainCard {
        guard let line else { return self }
        var card = self
        card.quote = Quote(speaker: line.heading, words: line.sentence)
        card.told = line.isModelWritten
        card.live = live?.telling(line)
        return card
    }

    /// The card with the answer's doubtful claims in its headline: "2 claims not shown", after
    /// whatever the turn's ending says. A card whose claims all stand says nothing more.
    public func vouched(_ receipts: NeuralReceipts.Reading) -> NeuralBrainCard {
        guard let words = receipts.doubtWords, headline.piece(.claims) == nil else { return self }
        var card = self
        card.headline = Headline(
            number: headline.number,
            pieces: headline.pieces + [Piece(kind: .claims, text: words, tone: .attention)])
        return card
    }

    /// The speaker and the agent's first words, cut at a word to fit `characters`, with an
    /// ellipsis: "Fable: Building it from the existing film rig\u{2026}". Nil for a turn that said
    /// nothing.
    public func quoteLine(fittingChars characters: Int) -> String? {
        guard let quote else { return nil }
        let room = max(characters - quote.speaker.count - 2, 8)
        return Localized.text(
            "%1$@: %2$@", quote.speaker, NeuralAccount.quote(of: quote.words, maxChars: room))
    }

    /// The card's third line: the agent's own words when it said anything, the generated
    /// sentence of what it did otherwise.
    public func thirdLine(fittingChars characters: Int) -> String {
        quoteLine(fittingChars: characters) ?? digest(fitting: characters)
    }

    /// The tone of the 3 pt edge: accent for a done turn however it got there, danger for a
    /// failed one, attention for one waiting on the person, quiet for one that was stopped.
    public var edgeTone: NeuralTone {
        switch edge {
        case .settled, .running: return .live
        case .failed: return .danger
        case .waiting: return .attention
        case .stopped: return .quiet
        }
    }

    /// The zones that carry the danger ring: where a failed turn failed.
    public var ringZones: [NeuralZone] { lights.filter { $0.ringStyle == .failedSolid }.map(\.zone) }

    /// The card's left edge sits on the canvas, the eye on the dark head.
    public var edgeToneSet: NeuralToneSet { NeuralToneSet.set(for: .edge) }
    public var eyeToneSet: NeuralToneSet { NeuralToneSet.set(for: .eye) }

    public var hasFailure: Bool { edge == .failed }

    /// The sentence in full: the clauses joined and closed.
    public var digest: String { digest(fitting: Int.max) }

    /// The sentence cut by whole clauses to fit `characters`, never mid-word. The first clause is
    /// always kept, because a line that says nothing is worse than one that overflows and is
    /// ellipsised by the client.
    public func digest(fitting characters: Int) -> String {
        guard !digestClauses.isEmpty else { return "" }
        var kept: [String] = [digestClauses[0]]
        while kept.count < digestClauses.count {
            let next = Self.sentence(kept + [digestClauses[kept.count]])
            guard next.count <= characters else { break }
            kept.append(digestClauses[kept.count])
        }
        return Self.sentence(kept)
    }

    /// Which parts a card shows at this row width: the zone strip goes first, below 460, then the
    /// digest, below 380; a part the card has nothing for is not shown at any width.
    public func fit(width: Double) -> Set<Part> {
        var parts: Set<Part> = [.picture, .headline, .replay, .rows]
        if width >= NeuralStageMetrics.cardZoneStripMinWidth, !chips.isEmpty { parts.insert(.zoneStrip) }
        if width >= NeuralStageMetrics.cardDigestMinWidth, !digestClauses.isEmpty || quote != nil {
            parts.insert(.digest)
        }
        return parts
    }

    /// The turn's verdict this card follows: its edge, its clause, its rings.
    public let verdict: NeuralVerdict.Turn

    /// What a running turn's card says while it happens; nil for a settled turn, whose card is
    /// exactly what it was.
    public private(set) var live: NeuralLiveCard?

    /// How long the card takes to settle when its turn ends.
    public static let settleDuration = NeuralCardSettle.duration

    /// The card's settle at `elapsed` seconds after the turn ended: one 400 ms move. A card that
    /// was never live, or settled off screen, is `NeuralCardSettle.settled`.
    public func settle(elapsed: TimeInterval, reduceMotion: Bool = false) -> NeuralCardSettle {
        NeuralCardSettle.at(elapsed, reduceMotion: reduceMotion)
    }

    public init(
        turn: NeuralTurn, glyph: NeuralGlyph, eyeTone: NeuralTone, now: Date = Date(),
        verdicts: NeuralVerdict.TurnReading? = nil, live: NeuralLiveCard? = nil
    ) {
        self.init(
            turn: turn, glyph: glyph, eyeTone: eyeTone, now: now, verdicts: verdicts, live: live,
            census: NeuralReading.Census(turn.steps))
    }

    /// `census` is the turn's own (`NeuralReading.Census(turn.steps)`), passed by a model that
    /// keeps it between cards of the same steps.
    init(
        turn: NeuralTurn, glyph: NeuralGlyph, eyeTone: NeuralTone, now: Date,
        verdicts: NeuralVerdict.TurnReading?, live: NeuralLiveCard?, census: NeuralReading.Census
    ) {
        let reading = verdicts ?? NeuralVerdict.read(turn)
        self.live = live
        verdict = reading.verdict
        let line = NeuralReading.line(for: turn, now: now, census: census)
        turnID = turn.id
        headline = Self.makeHeadline(
            line, census: census, steps: turn.steps.count, state: Self.stateClause(turn),
            verdict: reading)
        chips = Self.makeChips(turn.steps)
        digestClauses = Self.makeClauses(census, steps: turn.steps.count)
        lights = glyph.dots.map { dot in
            Light(
                zone: dot.zone, center: dot.center, radius: dot.radius, strength: dot.opacity,
                count: dot.count, ring: dot.failureRing,
                ringStyle: dot.failureRing == nil ? .none : .failedSolid)
        }
        self.eyeTone = eyeTone
        edge = Self.makeEdge(turn, verdict: reading.verdict)
        spoken = NeuralReading.spoken(turn, now: now, census: census)
        quote = NeuralAccount.firstSaid(in: turn.steps).map {
            Quote(
                speaker: NeuralAccount.speakerName(modelID: turn.modelID),
                words: NeuralReadoutText.oneLine($0.text, limit: 240))
        }
    }

    private static func sentence(_ clauses: [String]) -> String {
        let joined = clauses.dropFirst().reduce(clauses.first ?? "") {
            Localized.text("%1$@, %2$@", $0, $1)
        }
        return Localized.text("%@.", capitalised(joined))
    }

    private static func capitalised(_ text: String) -> String {
        guard let first = text.first else { return text }
        return first.uppercased() + text.dropFirst()
    }

    /// What a waiting or stopped turn says in the headline's clause, in place of a failure's.
    private static func stateClause(_ turn: NeuralTurn) -> Piece? {
        let waiting = turn.steps.first { $0.status == .waitingApproval || $0.status == .waitingAnswer }
        if waiting != nil {
            return Piece(
                kind: .state, text: NeuralReading.statusWord(.waitingApproval), tone: .attention)
        }
        switch turn.outcome {
        case .answerless:
            return Piece(kind: .state, text: NeuralReading.verdictDidntAnswer, tone: .quiet)
        case .stopped, .interrupted:
            return Piece(kind: .state, text: NeuralReading.statusWord(.stopped), tone: .quiet)
        case .running, .settled, .failed:
            return nil
        }
    }

    private static func makeHeadline(
        _ line: NeuralReading.Line, census: NeuralReading.Census, steps: Int, state: Piece?,
        verdict: NeuralVerdict.TurnReading
    ) -> Headline {
        var pieces = [Piece(kind: .count, text: line.count, tone: nil)]
        if let duration = line.duration {
            pieces.append(Piece(kind: .duration, text: duration, tone: .quiet))
        }
        if let tally = line.tally {
            pieces.append(Piece(kind: .tally, text: tally, tone: .live))
        }
        if let state {
            pieces.append(state)
        } else if let clause = verdict.clause {
            pieces.append(
                Piece(kind: verdict.clauseIsDetours ? .detours : .failure, text: clause, tone: verdict.tone))
        }
        return Headline(number: census.tools > 0 ? census.tools : steps, pieces: pieces)
    }

    static func makeChips(_ steps: [NeuralStep]) -> [ZoneChip] {
        var counts = [Int](repeating: 0, count: NeuralZone.allCases.count)
        var failed = Set<NeuralZone>()
        var waiting = Set<NeuralZone>()
        for step in steps {
            counts[step.zone.rawValue] += 1
            switch step.status {
            case .failed where step.failedTurn: failed.insert(step.zone)
            case .waitingApproval, .waitingAnswer, .stalled: waiting.insert(step.zone)
            default: break
            }
        }
        return NeuralZone.filterOrder.compactMap { zone in
            let count = counts[zone.rawValue]
            guard count > 0 else { return nil }
            let tone: NeuralNodeTone =
                failed.contains(zone) ? .danger : waiting.contains(zone) ? .attention : .zone
            return ZoneChip(zone: zone, label: zone.displayLabel, count: count, tone: tone)
        }
    }

    private static func makeClauses(_ census: NeuralReading.Census, steps: Int) -> [String] {
        NeuralNoticeLine.clauseParts(NeuralNoticeCounts(census, steps: steps))
    }

    /// The edge follows how the turn ended, never how it got there.
    private static func makeEdge(_ turn: NeuralTurn, verdict: NeuralVerdict.Turn) -> Edge {
        let waiting = turn.steps.contains { step in
            switch step.status {
            case .waitingApproval, .waitingAnswer, .stalled: return true
            case .ok, .running, .failed, .stopped: return false
            }
        }
        if waiting { return .waiting }
        switch verdict {
        case .working: return .running
        case .needsYou, .stuck: return .waiting
        case .failed: return .failed
        case .stopped, .didntAnswer: return .stopped
        case .done, .doneAfterErrors: return .settled
        }
    }
}

extension NeuralBrainModel {
    /// The card this turn is drawn as when it is collapsed.
    public func brainCard(now: Date) -> NeuralBrainCard {
        NeuralBrainCard(
            turn: turn, glyph: glyph, eyeTone: state.tone, now: now, verdicts: verdicts, live: liveCard,
            census: censusMemo.census(revision: revision, steps: turn.steps)
        ).vouched(receiptsReading)
    }

    /// The card as of now.
    public var brainCard: NeuralBrainCard { brainCard(now: Date()) }
}
