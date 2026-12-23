import Foundation

extension NeuralBrainModel {
    /// Does what a key or a pointer event asks of the step list and returns the effects the
    /// client draws. The list's cursor is this model's pin: it is set from the pin before the
    /// reducer runs and written back to it after, so the head's ring, the leader and the readout
    /// follow the list. A hover is a preview: it rings its node and leaves the cursor alone.
    @discardableResult
    public mutating func browse(_ action: NeuralBrowse.Action) -> [NeuralBrowse.Effect] {
        var state = browseState
        state.list.cursor = pinnedStep
        let (next, effects) = NeuralBrowse.reduce(state: state, action: action)
        browseState = next
        if case .zoneChip = action { NeuralListStart.note(next.list.filter) }
        applyCursor(next.cursor)
        hovered = next.hovered.flatMap { indexByID[$0] == nil ? nil : layout.representative(of: $0) }
        refreshSelection()
        return effects
    }

    /// Whether a hand on the list or the account changes anything in the model: a running turn
    /// that is still being followed stops being followed, and nothing else does. A client asks
    /// before it reports a scroll (`NeuralBrowse.Action.scrolled`), so a wheel turned over a
    /// settled turn, or over one that has already been let go, runs no action and draws nothing
    /// again: reported for every notch, each one brought the readout, the head and the row's
    /// layout to a model that had not changed.
    public var scrollStopsFollowing: Bool { browseState.list.isFollowing }

    /// The effects the model itself raised since the client last asked, such as scrolling a list
    /// that follows a running turn to its newest step.
    public mutating func drainBrowseEffects() -> [NeuralBrowse.Effect] {
        guard stepsArrived else { return [] }
        stepsArrived = false
        let (next, effects) = NeuralBrowse.reduce(state: browseState, action: .liveStepArrived)
        browseState = next
        return effects
    }

    /// The account effects the reducer raised (go to the ask, reply with a quote) since the client
    /// last asked.
    public mutating func drainAccountEffects() -> [NeuralBrowse.AccountEffect] {
        defer { browseState.outbox = [] }
        return browseState.outbox
    }

    /// The step list as it stands.
    public var stepList: NeuralStepList { browseState.list }

    /// The step waiting on the person, if one is, without making the step list to ask it.
    public var pendingAskID: String? {
        turn.steps.first { $0.status == .waitingApproval || $0.status == .waitingAnswer }?.id
    }

    /// The step the readout previews: the hovered row, or the cursor when the hover ends.
    public var previewedStep: String? { browseState.hovered ?? pinnedStep }

    mutating func applyCursor(_ id: String?) {
        guard id != pinnedStep else { return }
        guard let id, indexByID[id] != nil else {
            pinned = nil
            pinnedMember = nil
            return
        }
        let node = layout.representative(of: id)
        pinned = node
        pinnedMember = id == node ? nil : id
    }

    /// Notes what the step list has to be brought to, and brings its cursor and its hover there.
    /// `untouched` says the steps and whether they are still coming are what they were.
    mutating func refreshBrowse(previousCount: Int, untouched: Bool) {
        let live = turn.outcome == .running
        var state = browseShelf.latest
        state.list.cursor = pinnedStep
        if let id = state.hovered, indexByID[id] == nil { state.hovered = nil }
        browseShelf =
            untouched && browseShelf.isCurrent
            ? .held(state)
            : .due(NeuralBrowseDue(base: state, steps: turn.steps, live: live, gathered: layout.gathered))
        if live, turn.steps.count > previousCount { stepsArrived = true }
    }
}

/// A step list, as it stands or as it is owed.
enum NeuralBrowseShelf: Sendable {
    case held(NeuralBrowse.State)
    case due(NeuralBrowseDue)

    var state: NeuralBrowse.State {
        switch self {
        case .held(let state): return state
        case .due(let due): return due.state
        }
    }

    /// The newest list anybody has made, which the next one is made from.
    var latest: NeuralBrowse.State {
        switch self {
        case .held(let state): return state
        case .due(let due): return due.latest
        }
    }

    /// Whether the newest list made is the one the turn wants.
    var isCurrent: Bool {
        switch self {
        case .held: return true
        case .due(let due): return due.isMade
        }
    }
}

/// A step list a model owes its turn. A row for every step of a long turn was placed again for each
/// one that arrived, whether or not anybody had the list open, and in a chat nobody has: the list
/// is made from the last one the moment something asks for it, however many steps came between.
final class NeuralBrowseDue: @unchecked Sendable {
    private let base: NeuralBrowse.State
    private let steps: [NeuralStep]
    private let live: Bool
    private let gathered: [[Int]]
    private let lock = NSLock()
    private var made: NeuralBrowse.State?

    init(base: NeuralBrowse.State, steps: [NeuralStep], live: Bool, gathered: [[Int]]) {
        self.base = base
        self.steps = steps
        self.live = live
        self.gathered = gathered
    }

    var state: NeuralBrowse.State {
        lock.withLock {
            if let made { return made }
            var state = base
            state.list.update(steps: steps, live: live)
            state.list.setGanglia(
                Dictionary(
                    gathered.map { members in (steps[members[0]].id, members.map { steps[$0].id }) },
                    uniquingKeysWith: { first, _ in first }))
            made = state
            return state
        }
    }

    var latest: NeuralBrowse.State { lock.withLock { made ?? base } }

    var isMade: Bool { lock.withLock { made != nil } }
}
