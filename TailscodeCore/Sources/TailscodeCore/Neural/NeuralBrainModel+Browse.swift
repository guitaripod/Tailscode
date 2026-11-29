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
        defer { pendingBrowseEffects = [] }
        return pendingBrowseEffects
    }

    /// The account effects the reducer raised (go to the ask, reply with a quote) since the client
    /// last asked.
    public mutating func drainAccountEffects() -> [NeuralBrowse.AccountEffect] {
        defer { browseState.outbox = [] }
        return browseState.outbox
    }

    /// The step list as it stands.
    public var stepList: NeuralStepList { browseState.list }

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

    mutating func syncGanglia() {
        browseState.list.setGanglia(Dictionary(uniqueKeysWithValues: layout.ganglia.map { ($0.leader, $0.members) }))
    }

    mutating func refreshBrowse(previousCount: Int) {
        let live = turn.outcome == .running
        browseState.list.update(steps: turn.steps, live: live)
        syncGanglia()
        browseState.list.cursor = pinnedStep
        if let id = browseState.hovered, indexByID[id] == nil { browseState.hovered = nil }
        if live, turn.steps.count > previousCount {
            let (next, effects) = NeuralBrowse.reduce(state: browseState, action: .liveStepArrived)
            browseState = next
            pendingBrowseEffects += effects
        }
    }
}
