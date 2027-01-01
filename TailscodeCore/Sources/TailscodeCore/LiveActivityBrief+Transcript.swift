import CodingAgentKit
import Foundation

/// A step as a card carries it, from the call it was.
extension LiveActivityStep {
    /// A call as a card carries it.
    public init(_ call: ToolCall) {
        id = String(call.id.suffix(Self.idLimit))
        tool = call.name
        var fields = Self.fields(of: call.input)
        if fields["name"] == nil, call.cachedKind == .workflow,
            let name = WorkflowMeta.name(of: call)
        {
            fields["name"] = String(name.prefix(Self.inputLimit))
        }
        input = fields.isEmpty ? nil : fields
        switch call.status {
        case .pending, .running: state = .running
        case .completed: state = .done
        case .error: state = .failed
        case .stopped: state = .stopped
        }
    }
}

/// The brief of a conversation this device is streaming.
extension LiveActivityBrief {
    /// The brief of a conversation this device is streaming, read from the latest turn — and from
    /// the plan, which reaches back at most `window` messages — so a token costs the turn and never
    /// the conversation. `stamps` are the moments this device saw it move.
    ///
    /// A running card carries no words, which only an ending shows; a settled one carries no pulse,
    /// plan or ask, which belong to a turn still going; and a card a server also pushes carries no
    /// context fill, which a server cannot know (`withFill`). Each is left out before the brief is
    /// fitted, so a card written here and one tailscode-server pushes give up the same parts.
    ///
    /// The plan and the context fill reach past the turn — the plan back up to `window` messages,
    /// the fill through the whole conversation when no server reported it — so they are the
    /// caller's to read, on its own schedule (`plan(in:)`, `fill(in:catalog:)`), and handed in.
    public static func read(
        _ state: ConversationState, stamps: [Date], now: Date, effort: String? = nil,
        settled: Bool = false, plan: LiveActivityPlan? = nil, fill: Double? = nil
    ) -> LiveActivityBrief {
        let calls = LiveActivityReading.turnCalls(in: state)
        let steps = calls.suffix(LiveActivityStep.limit).map(LiveActivityStep.init)
        let edits = AgentLine.edits(in: state)
        let added = edits.reduce(0) { $0 + $1.added }
        let removed = edits.reduce(0) { $0 + $1.removed }
        let assistant = state.messages.last { $0.role == .assistant }
        let ultra =
            Ultracode.turnInvoked(state) || (effort ?? assistant?.reasoningEffort) == Ultracode.effortLevel
        let brief = LiveActivityBrief(
            steps: steps.isEmpty ? nil : Array(steps),
            plan: settled ? nil : plan,
            said: settled ? AgentLine.said(in: state, limit: saidLimit) : nil,
            files: edits.isEmpty ? nil : edits.count, added: added > 0 ? added : nil,
            removed: removed > 0 ? removed : nil,
            beat: settled ? nil : beatDigits(stamps: stamps, now: now),
            moved: settled ? nil : stamps.max(), model: assistant?.modelID,
            ultra: ultra && !settled ? true : nil,
            fill: settled ? nil : fill.map { min(max($0, 0), 1) },
            ask: ask(in: state))
        return brief.fitted()
    }

    /// The agent's own plan, folded from the board calls in at most the last `window` messages.
    public static func plan(in state: ConversationState, window: Int = 400) -> LiveActivityPlan? {
        AgentLine.plan(in: state, window: window).flatMap(WallPlan.init(board:)).flatMap(LiveActivityPlan.init)
    }

    /// How full the context window is, `0...1`: the server's own figure where it reported one,
    /// counted from the whole transcript otherwise.
    public static func fill(in state: ConversationState, catalog: [ModelInfo]) -> Double? {
        ContextFill.read(messages: state.messages, catalog: catalog)?.fraction.map { min(max($0, 0), 1) }
    }

    static func ask(in state: ConversationState) -> String? {
        guard let ask = AgentAsk.reading(in: state), let object = ask.object, !object.isEmpty
        else { return nil }
        return cut(object, to: askLimit)
    }
}
