import CodingAgentKit
import Foundation

/// What the conversation says about a brain besides the turn's own steps: what the machine is
/// doing now, how full the window is, whether a call is open, and who is answering. The turn that
/// is live carries the conversation's activity; an older turn carries none.
public struct NeuralBrainContext: Sendable, Equatable {
    public var activity: ActivityKind?
    public var fill: ContextFill?
    public var call: VoiceCallFace?
    /// A ready face, for a client that already holds the composer's dial. Nil reads the face from
    /// the turn's own model and effort.
    public var face: NeuralFace?
    public var providerID: String?
    /// The levels the answering model lists, which place an effort word the table has not met.
    public var effortOptions: [String]
    /// The level the conversation is on, for a turn whose own messages recorded none: a Claude
    /// transcript does not say what a turn ran at, and a turn drawn as the server's choice when
    /// the chat's pill says otherwise is a head that contradicts the composer. A level the turn
    /// carried itself always wins.
    public var effort: String?

    public init(
        activity: ActivityKind? = nil, fill: ContextFill? = nil, call: VoiceCallFace? = nil,
        face: NeuralFace? = nil, providerID: String? = nil, effortOptions: [String] = [],
        effort: String? = nil
    ) {
        self.activity = activity
        self.fill = fill
        self.call = call
        self.face = face
        self.providerID = providerID
        self.effortOptions = effortOptions
        self.effort = effort
    }

    /// From the facts the chat's status line already holds.
    public init(
        facts: StatusFacts, call: VoiceCallFace? = nil, face: NeuralFace? = nil,
        providerID: String? = nil, effortOptions: [String] = [], effort: String? = nil
    ) {
        self.init(
            activity: facts.activity, fill: facts.context, call: call, face: face,
            providerID: providerID, effortOptions: effortOptions, effort: effort)
    }

    public static let none = NeuralBrainContext()
}

/// How often a client should draw a brain: never, at the activity tempo, or at the display's rate.
public enum NeuralTempo: Sendable, Equatable {
    case stopped
    case activity
    case display
}

/// The one line under an open brain: what the active step is, and where it stands in the turn.
public struct NeuralTicker: Sendable, Equatable {
    public let stepID: String
    public let zone: NeuralZone
    public let status: NeuralStatus
    /// What the step did in a sentence ("Built the project"), or "Thinking" or "Said".
    public let title: String
    /// The tool's own name, or "Thinking" or "Said".
    public let rawTitle: String
    /// The step's verdict in the reader's terms.
    public let verdict: NeuralVerdict.Step
    /// The argument or the words, on one line and shortened.
    public let detail: String
    /// The title and the detail as the line reads.
    public let text: String
    public let statusWord: String
    /// "step 6 of 29".
    public let counter: String
    /// One-based.
    public let number: Int
    public let total: Int
}

/// Everything a client needs to draw and answer one brain except pixels: the layout, the state the
/// head wears, which node is hovered or pinned and what that lights, which answer word is being
/// pointed at, and where a replay is. The clients keep one per open turn, call `update` with the
/// turn each time the transcript is rebuilt, and read what they draw.
///
/// `update` does its work only when the turn's steps changed in a way a layout reads (a step
/// arrived, changed status, tie key or arguments); a streamed word of a thought or an answer
/// costs a fingerprint pass over the steps and nothing else. Time is whatever monotonic clock the
/// client already draws from, in seconds, and the same one is passed to `startReplay`.
/// The census a model last counted, kept by reference so a card read from a copy of the model
/// finds it; a revision it was not counted at is counted again.
final class CensusMemo: @unchecked Sendable {
    private let lock = NSLock()
    private var held: (revision: Int, count: Int, census: NeuralReading.Census)?

    func census(revision: Int, steps: [NeuralStep]) -> NeuralReading.Census {
        lock.lock()
        if let held, held.revision == revision, held.count == steps.count {
            lock.unlock()
            return held.census
        }
        lock.unlock()
        let counted = NeuralReading.Census(steps)
        lock.lock()
        held = (revision, steps.count, counted)
        lock.unlock()
        return counted
    }
}

public struct NeuralBrainModel: Sendable {
    public enum Mode: Sendable, Equatable {
        case live
        case replaying(start: Double)
        case scrubbing(fraction: Double)
    }

    enum Role: Sendable, Equatable {
        case solo
        case leader(members: Int)
        case member
    }

    struct Replay: Sendable {
        let timeline: NeuralTimeline
        let fire: [TimeInterval]

        init(steps: [NeuralStep], ganglia: [NeuralLayout.Ganglion], indexByID: [String: Int]) {
            let made = NeuralTimeline.make(steps: steps)
            var fire = made.fireTimes
            for ganglion in ganglia {
                let indices = ganglion.members.compactMap { indexByID[$0] }
                guard let earliest = indices.map({ fire[$0] }).min() else { continue }
                for index in indices { fire[index] = earliest }
            }
            timeline = made
            self.fire = fire
        }
    }

    public private(set) var turn: NeuralTurn
    public private(set) var context: NeuralBrainContext
    public private(set) var layout: NeuralLayout
    public private(set) var state: NeuralState
    public private(set) var face: NeuralFace
    public private(set) var meters: NeuralMeters
    public private(set) var mode: Mode = .live
    /// Counts the changes a layout reads; a client keys what it memoises on it.
    public private(set) var revision: Int = 0
    /// The turn's census, counted once per revision of its steps rather than for every card: a
    /// card is worded each second a turn runs and each time its row comes on screen, and counting
    /// a long turn's steps was most of the twenty to thirty milliseconds that cost.
    let censusMemo = CensusMemo()
    public internal(set) var hovered: String?
    public internal(set) var pinned: String?
    /// The member of a ganglion that was asked for when the ganglion was pinned from the zone
    /// list; the readout shows that member while the ganglion is what is pinned.
    var pinnedMember: String?
    public private(set) var hotSteps: [String] = []
    public private(set) var hotRoutes: [NeuralLayout.Route] = []
    public private(set) var provenanceToken: String?
    public private(set) var provenanceSteps: Set<String> = []
    public private(set) var provenanceZones: Set<NeuralZone>?
    /// The client's dive into a node is running; it asks for the display's rate while it does.
    public private(set) var isDiving = false
    /// The zone the head has dived into, which the readout lists; nil when it has surfaced.
    public internal(set) var divedZone: NeuralZone?
    /// The step list, its filters and the keyboard's focus; its cursor is this model's pin. Drive
    /// it through `browse(_:)`. Brought to the turn's steps when it is looked at, never as they
    /// arrive (`NeuralBrowseDue`).
    public internal(set) var browseState: NeuralBrowse.State {
        get { browseShelf.state }
        set { browseShelf = .held(newValue) }
    }
    var browseShelf = NeuralBrowseShelf.held(NeuralBrowse.State(steps: []))
    /// Steps arrived in a running turn since the client last asked what that raised.
    var stepsArrived = false
    /// The last run of each kind of claim in the conversation before this turn, which backs what
    /// the answer says was done earlier (`NeuralReceipts.ledger(before:in:)`). A client sets it
    /// where it holds the messages; empty, an answer is held against its own turn alone.
    public internal(set) var receiptsLedger = NeuralReceipts.Ledger.empty
    /// What the turn's answer claims, as the last `vouch(answer:earlier:)` read it; the card wears
    /// its doubt (`NeuralBrainCard.vouched`). Empty while the turn runs.
    public internal(set) var receiptsReading = NeuralReceipts.Reading(claims: [])
    /// The account this model last read; see `account(now:tz:answer:)`.
    let accountCache = NeuralAccountCache()
    /// The verdicts this model last read; see `verdicts`.
    let verdictCache = NeuralVerdictCache()
    /// How long the pointer has rested on a node and how long ago it left one, for the readout.
    public internal(set) var hoverGrace = NeuralHoverGrace()

    var roles: [Role] = []
    var indexByID: [String: Int] = [:]
    var groupStarts: [Int] = []
    var hotSet: Set<String> = []
    var hotEdges: Set<NeuralLayout.Edge> = []
    var selectionClass: Set<String> = []
    var visibleNodeCount = 0
    var hasAnimatedNode = false
    var replay: Replay?

    private var fingerprints: [Int] = []
    private var waitingZone: NeuralZone?
    private var failureZone: NeuralZone?

    public init(turn: NeuralTurn, context: NeuralBrainContext = .none) {
        self.turn = turn
        self.context = context
        layout = NeuralLayout()
        state = .idle
        face = .unknown
        meters = .none
        _ = syncFingerprints()
        layout.sync(turn.steps)
        refreshStructure(keeping: 0)
        face = Self.makeFace(for: turn, context: context)
        meters = NeuralMeters(fill: context.fill, call: context.call)
        refreshState()
        browseShelf = .due(
            NeuralBrowseDue(
                base: NeuralBrowse.State(steps: []), steps: turn.steps,
                live: turn.outcome == .running, gathered: layout.gathered))
    }

    /// Brings the model to the turn as the transcript now has it.
    public mutating func update(turn newTurn: NeuralTurn, context newContext: NeuralBrainContext) {
        if newTurn.outcome == .running, !receiptsReading.isEmpty {
            receiptsReading = NeuralReceipts.Reading(claims: [])
        }
        let old = turn
        let oldContext = context
        turn = newTurn
        context = newContext
        let untouched = isSameStorage(old.steps, newTurn.steps)
        let structural = !untouched && syncFingerprints()
        if structural {
            let kept = layout.sync(newTurn.steps)
            revision += 1
            refreshStructure(keeping: kept)
            if mode != .live { replay = makeReplay() } else { replay = nil }
            refreshProvenance()
        }
        let identityChanged =
            old.modelID != newTurn.modelID || old.effort != newTurn.effort
            || oldContext.face != newContext.face || oldContext.providerID != newContext.providerID
            || oldContext.effortOptions != newContext.effortOptions || oldContext.effort != newContext.effort
        if identityChanged { face = Self.makeFace(for: newTurn, context: newContext) }
        if oldContext.fill != newContext.fill || oldContext.call != newContext.call {
            meters = NeuralMeters(fill: newContext.fill, call: newContext.call)
        }
        if !structural && old.outcome != newTurn.outcome { refreshAttention() }
        refreshState()
        refreshBrowse(
            previousCount: old.steps.count, untouched: untouched && old.outcome == newTurn.outcome)
    }

    public var steps: [NeuralStep] { turn.steps }

    /// Whether this turn is a brain at all.
    public var isBrain: Bool { NeuralOpenPolicy.isBrain(turn: turn) }

    public func step(id: String) -> NeuralStep? { indexByID[id].map { turn.steps[$0] } }

    /// Where a step is drawn, in design space; a ganglion's members share its leader's point.
    public func point(of id: String) -> NeuralPoint? { layout.placements[id] }

    /// How many nodes are drawn: a ganglion is one.
    public var nodeCount: Int { visibleNodeCount }

    /// Past this many nodes the Apple clients draw them as instanced shapes instead of layers.
    public var useInstancedNodes: Bool { visibleNodeCount > NeuralNodes.instancingThreshold }


    /// The node the pointer rests on; a pinned node outranks it.
    public var selected: String? { pinned ?? hovered }

    public var hasSelection: Bool { selected != nil }

    public var selectedZone: NeuralZone? {
        selected.flatMap { indexByID[$0] }.map { turn.steps[$0].zone }
    }

    /// Hovers a node, or nothing for nil. A member of a ganglion hovers its leader, and an id the
    /// turn does not hold hovers nothing.
    public mutating func setHover(_ id: String?) {
        hovered = id.flatMap(representative)
        refreshSelection()
    }

    /// Pins a node, or lets go of it when it is the one pinned. A member of a ganglion pins the
    /// ganglion and is the step the readout shows; asking for another member of the ganglion
    /// that is pinned moves the readout to it and keeps the pin.
    public mutating func togglePin(_ id: String) {
        guard let node = representative(id) else { return }
        if pinned == node, (pinnedMember ?? node) != id {
            pinnedMember = id == node ? nil : id
        } else if pinned == node {
            pinned = nil
            pinnedMember = nil
        } else {
            pinned = node
            pinnedMember = id == node ? nil : id
        }
        refreshSelection()
    }

    /// The step a pin is about: the ganglion member that was asked for, or the pinned node.
    public var pinnedStep: String? {
        guard let node = pinned else { return nil }
        if let member = pinnedMember, indexByID[member] != nil, representative(member) == node {
            return member
        }
        return node
    }

    public mutating func clearSelection() {
        hovered = nil
        pinned = nil
        pinnedMember = nil
        refreshSelection()
    }

    /// The node under a point of the design space, within a node's radius and `slop` of its
    /// centre; the nearest wins, a ganglion's member resolves to its leader, and a point no node
    /// reaches answers nil.
    public func hit(at point: NeuralPoint, slop: Double = 0) -> String? {
        let extra = max(0, slop)
        var best: (index: Int, distance: Double)?
        for (index, step) in turn.steps.enumerated() {
            let radius: Double
            switch roles[index] {
            case .member: continue
            case .solo: radius = NeuralDesign.nodeRadius
            case .leader: radius = NeuralDesign.nodeRadius * NeuralNodes.ganglionScale
            }
            guard let center = layout.placements[step.id] else { continue }
            let dx = point.x - center.x
            let dy = point.y - center.y
            let distance = dx * dx + dy * dy
            let reach = radius + extra
            guard distance <= reach * reach else { continue }
            if best == nil || distance < best!.distance { best = (index, distance) }
        }
        guard let found = best else { return nil }
        let step = turn.steps[found.index]
        guard let center = layout.placements[step.id], isInsideHead(center, zone: step.zone) else {
            return nil
        }
        return step.id
    }

    /// The words of the selected node's card: a ganglion's own card for a ganglion.
    public var card: NeuralReading.Card? {
        guard let id = selected, let index = indexByID[id] else { return nil }
        if case .leader = roles[index], let members = ganglionMembers(of: id) {
            let steps = members.compactMap { indexByID[$0] }.map { turn.steps[$0] }
            return NeuralReading.ganglion(zone: turn.steps[index].zone, members: steps)
        }
        return NeuralReading.card(for: turn.steps[index], in: turn.steps)
    }

    /// The steps a node stands for: its ganglion's members, or itself.
    public func members(of id: String) -> [String] {
        guard let node = representative(id) else { return [] }
        return ganglionMembers(of: node) ?? [node]
    }

    /// The steps behind a "+7" node, its leader first; nil for any other node.
    func ganglionMembers(of node: String) -> [String]? {
        guard let index = indexByID[node], case .leader = roles[index] else { return nil }
        return layout.gathered.first { $0[0] == index }.map { $0.map { turn.steps[$0].id } }
    }


    /// Points at one literal word of the answer, or lets go of it for nil. The steps that carry
    /// the word light, and the zones they sit in; a word no step carries lights nothing.
    public mutating func setProvenance(token: String?) {
        provenanceToken = token.flatMap { $0.isEmpty ? nil : $0 }
        refreshProvenance()
    }

    /// Whether an answer word is lighting anything.
    public var isProvenanceActive: Bool { !provenanceSteps.isEmpty }

    /// The path-like words of an answer that at least one step carries literally, which are the
    /// only ones worth underlining.
    public func answerTokens(in text: String) -> [NeuralProvenance.Token] {
        NeuralProvenance.tokens(in: text).filter { token in
            turn.steps.contains { step in
                step.detail.contains(token.text)
                    || step.outputLines.contains { $0.contains(token.text) }
            }
        }
    }


    /// The replay's own length and the second each step fires at.
    public var timeline: NeuralTimeline { (replay ?? makeReplay()).timeline }

    public var isReplaying: Bool { mode != .live }

    /// Plays the turn from its first step, `now` being the client's clock at this moment.
    public mutating func startReplay(now: Double) {
        replay = makeReplay()
        mode = .replaying(start: now)
    }

    /// Ends a replay or a scrub and shows the turn as it stands.
    public mutating func stopReplay() {
        mode = .live
        replay = nil
    }

    /// Puts the playhead at a fraction of the replay.
    public mutating func scrub(to fraction: Double) {
        if replay == nil { replay = makeReplay() }
        mode = .scrubbing(fraction: min(max(fraction, 0), 1))
    }

    /// Lifts the finger from the scrubber: at the end the turn is shown as it stands, anywhere
    /// else the playhead stays.
    public mutating func endScrub() {
        if case .scrubbing(let fraction) = mode, fraction >= NeuralBrainModel.scrubEnd {
            stopReplay()
        }
    }

    /// The fraction of the replay that scrubbing counts as having reached its end.
    public static let scrubEnd = 0.995

    /// Where the playhead is, in replay seconds; nil when the turn is not being replayed.
    public func replayTime(now: Double) -> TimeInterval? {
        switch mode {
        case .live: return nil
        case .replaying(let start):
            return min(max(now - start, 0), timeline.duration)
        case .scrubbing(let fraction): return timeline.time(forFraction: fraction)
        }
    }

    /// Where the playhead is, from nothing to one; nil when the turn is not being replayed.
    public func replayFraction(now: Double) -> Double? {
        replayTime(now: now).map { timeline.fraction(forTime: $0) }
    }

    /// Whether a replay that is playing has reached its end and the client should stop it.
    public func replayDone(now: Double) -> Bool {
        guard case .replaying(let start) = mode else { return false }
        return now >= start + timeline.duration
    }


    public mutating func setDiving(_ diving: Bool) { isDiving = diving }


    /// The one line under an open brain while the turn is being written: the latest step. A replay
    /// that is playing needs `ticker(now:)`, because only the clock knows where its playhead is.
    public var ticker: NeuralTicker? { ticker(now: 0) }

    /// The ticker at `now`: while the turn is being written its latest step; during a replay the
    /// last step that has fired; nothing for a turn at rest.
    public func ticker(now: Double) -> NeuralTicker? {
        let index: Int?
        switch mode {
        case .live:
            index = turn.outcome == .running && !turn.steps.isEmpty ? turn.steps.count - 1 : nil
        case .replaying, .scrubbing:
            index = replayTime(now: now).flatMap { timeline.activeStep(at: $0) }
        }
        return index.map(makeTicker)
    }

    /// What a collapsed turn says beside its glyph.
    public func line(now: Date = Date()) -> NeuralReading.Line {
        NeuralReading.line(
            for: turn, now: now, census: censusMemo.census(revision: revision, steps: turn.steps))
    }

    public var line: NeuralReading.Line { line(now: Date()) }

    /// The sentence a screen reader says for the whole turn.
    public func spoken(now: Date = Date()) -> String {
        NeuralReading.spoken(
            turn, now: now, census: censusMemo.census(revision: revision, steps: turn.steps))
    }

    public var spoken: String { spoken(now: Date()) }

    /// The head as data for the 28 to 46 pt glyph: the eye wears the state's tone and the lit zone
    /// carries a ring.
    public var glyph: NeuralGlyph { glyph(dim: false) }

    /// `dim` is a glyph in a row that is not the turn being looked at.
    public func glyph(dim: Bool) -> NeuralGlyph {
        NeuralGlyph(
            steps: turn.steps, eyeTone: state.tone, activeZone: state.zone,
            live: turn.outcome == .running, dim: dim)
    }


    /// Every number a renderer reads for this instant: the state (the turn's own, or the replay's
    /// working state at the playhead), the face and meters, the zone of the selected node as the
    /// hover, and the zones an answer word points at.
    public func frame(time: Double, reduceMotion: Bool) -> NeuralFrame {
        NeuralFrame.at(
            time: time, state: shownState(now: time), face: face, meters: meters,
            reduceMotion: reduceMotion, hover: selectedZone, provenance: provenanceZones)
    }

    /// Whether anything on screen will change by itself: the frame, a node, a replay or a dive.
    /// A settled turn answers false and the client stops its tick.
    public var needsClock: Bool { needsClock(reduceMotion: false) }

    public func needsClock(reduceMotion: Bool) -> Bool {
        if isDiving { return true }
        if case .replaying = mode { return true }
        if shownState(now: 0).isAnimated(reduceMotion: reduceMotion) { return true }
        guard !reduceMotion else { return false }
        if let call = meters.call, call.motion.isAnimated { return true }
        return mode == .live && hasAnimatedNode
    }

    /// How often to draw: not at all at rest, at the activity tempo while something moves, at the
    /// display's rate for a dive or a scrub.
    public var tempo: NeuralTempo { tempo(reduceMotion: false) }

    public func tempo(reduceMotion: Bool) -> NeuralTempo {
        guard needsClock(reduceMotion: reduceMotion) else { return .stopped }
        if isDiving { return .display }
        if case .scrubbing = mode { return .display }
        return .activity
    }

    /// The state the head wears at `now`.
    public func shownState(now: Double) -> NeuralState {
        switch mode {
        case .live:
            return state
        case .replaying, .scrubbing:
            let time = replayTime(now: now) ?? 0
            let zone = timeline.activeStep(at: time).map { turn.steps[$0].zone } ?? .think
            return NeuralState.make(activity: Self.activity(replaying: zone))
        }
    }


    private func representative(_ id: String) -> String? {
        indexByID[id] == nil ? nil : layout.representative(of: id)
    }

    private func makeReplay() -> Replay {
        Replay(steps: turn.steps, ganglia: layout.ganglia, indexByID: indexByID)
    }

    private func isInsideHead(_ point: NeuralPoint, zone: NeuralZone) -> Bool {
        zone == .say
            ? NeuralDome.jawContains(point, margin: 0)
            : NeuralDome.contains(point, margin: NeuralDesign.nodeRadius)
    }

    private func makeTicker(_ index: Int) -> NeuralTicker {
        let step = turn.steps[index]
        let raw = NeuralReading.title(of: step)
        let title = NeuralHuman.title(at: index, in: turn.steps).text
        let verdict = verdicts.steps[index].verdict
        let said = NeuralReading.isThought(step) || NeuralReading.isNote(step) ? step.text : step.detail
        let detail = Self.oneLine(said, limit: NeuralBrainModel.tickerLimit)
        return NeuralTicker(
            stepID: step.id, zone: step.zone, status: step.status, title: title, rawTitle: raw,
            verdict: verdict, detail: detail,
            text: detail.isEmpty ? title : Localized.text("%1$@ %2$@", title, detail),
            statusWord: verdict == .done
                ? NeuralReading.statusWord(of: step) : verdict.word.lowercased(),
            counter: Localized.text("step %1$lld of %2$lld", index + 1, turn.steps.count),
            number: index + 1, total: turn.steps.count)
    }

    /// The longest a ticker's detail runs before it is cut.
    public static let tickerLimit = 120

    private static func oneLine(_ text: String, limit: Int) -> String {
        var out = ""
        var pendingSpace = false
        var count = 0
        for character in text {
            if character.isWhitespace {
                pendingSpace = !out.isEmpty
                continue
            }
            if pendingSpace {
                out.append(" ")
                count += 1
                pendingSpace = false
            }
            out.append(character)
            count += 1
            if count >= limit { break }
        }
        return String(out.prefix(limit))
    }

    /// The activity a replay shows at a step in `zone`: the head working there, in the table's own
    /// words, so a replay reads like the live turn it was.
    private static func activity(replaying zone: NeuralZone) -> ActivityKind {
        switch zone {
        case .think: return .thinking
        case .say: return .writing
        case .sense: return .usingTool(name: "", kind: .fileRead)
        case .act: return .usingTool(name: "", kind: .fileEdit)
        case .shell: return .usingTool(name: "", kind: .shell)
        case .delegate: return .delegating(active: 1)
        }
    }

    private static func makeFace(for turn: NeuralTurn, context: NeuralBrainContext) -> NeuralFace {
        context.face
            ?? NeuralFace(
                model: turn.modelID, providerID: context.providerID,
                effort: turn.effort ?? context.effort, options: context.effortOptions)
    }

    private static func fingerprint(of step: NeuralStep) -> Int {
        var hasher = Hasher()
        hasher.combine(step.id)
        hasher.combine(step.status)
        hasher.combine(step.zone)
        hasher.combine(step.group)
        hasher.combine(step.tie)
        hasher.combine(step.detail.utf8.count)
        hasher.combine(step.outputLines.count)
        hasher.combine(step.recovered)
        hasher.combine(step.fate)
        hasher.combine(step.isCard)
        return hasher.finalize()
    }

    /// Reads the steps against what was last seen, in place, and says whether anything a layout
    /// reads has changed.
    private mutating func syncFingerprints() -> Bool {
        let steps = turn.steps
        var changed = steps.count != fingerprints.count
        if fingerprints.count > steps.count {
            fingerprints.removeLast(fingerprints.count - steps.count)
        }
        for (index, step) in steps.enumerated() {
            let stamp = Self.fingerprint(of: step)
            if index < fingerprints.count {
                if fingerprints[index] != stamp {
                    fingerprints[index] = stamp
                    changed = true
                }
            } else {
                fingerprints.append(stamp)
            }
        }
        return changed
    }

    /// Reads the turn's steps into the tables a client asks. The first `kept` of them stand where
    /// they stood, so they are in the table by their id already.
    private mutating func refreshStructure(keeping kept: Int) {
        let steps = turn.steps
        if kept == 0 || indexByID.count != kept { indexByID = [:] }
        for index in indexByID.count..<steps.count { indexByID[steps[index].id] = index }
        groupStarts = []
        hasAnimatedNode = false
        for (index, step) in steps.enumerated() {
            if index == 0 || steps[index - 1].group != step.group { groupStarts.append(index) }
            switch step.status {
            case .running, .waitingApproval, .waitingAnswer: hasAnimatedNode = true
            case .ok, .failed, .stopped, .stalled: break
            }
        }
        roles = Array(repeating: .solo, count: steps.count)
        var hidden = 0
        for members in layout.gathered {
            for index in members { roles[index] = .member }
            roles[members[0]] = .leader(members: members.count)
            hidden += members.count - 1
        }
        visibleNodeCount = steps.count - hidden
        refreshAttention()
        if let id = hovered, indexByID[id] == nil { hovered = nil }
        if let id = pinned, indexByID[id] == nil {
            pinned = nil
            pinnedMember = nil
        }
        refreshSelection()
    }

    private mutating func refreshAttention() {
        let steps = turn.steps
        waitingZone = steps.first { step in
            switch step.status {
            case .waitingApproval, .waitingAnswer, .stalled: return true
            case .ok, .running, .failed, .stopped: return false
            }
        }?.zone
        failureZone =
            steps.last { $0.failedTurn }?.zone ?? steps.last?.zone
    }

    private mutating func refreshState() {
        let ended = turn.reportedOutcome
        let failing = ended == .failed || context.activity == .failed
        state = NeuralState.make(
            activity: context.activity, outcome: ended,
            waitingZone: waitingZone ?? (failing ? failureZone : nil))
    }

    mutating func refreshSelection() {
        guard let id = selected, indexByID[id] != nil else {
            hotSteps = []
            hotRoutes = []
            hotSet = []
            hotEdges = []
            selectionClass = []
            return
        }
        hotSteps = layout.hotSet(for: id)
        hotRoutes = layout.hotRoutes(for: id)
        hotSet = Set(hotSteps)
        hotEdges = Set(hotRoutes.map(\.edge))
        selectionClass = Set(ganglionMembers(of: id) ?? [id])
    }

    private mutating func refreshProvenance() {
        guard let token = provenanceToken else {
            provenanceSteps = []
            provenanceZones = nil
            return
        }
        let ids = NeuralProvenance.steps(touching: token, in: turn.steps)
        provenanceSteps = Set(ids)
        provenanceZones = ids.isEmpty ? nil : Set(ids.compactMap { step(id: $0)?.zone })
    }
}
