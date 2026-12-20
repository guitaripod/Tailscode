import CodingAgentKit
import Foundation

/// What an agent is waiting on a person for, with the words to answer it in place.
public struct AgentAsk: Sendable, Equatable {
    public enum Kind: Sendable, Equatable {
        /// A tool the agent will not run until it is allowed: approve or deny it.
        case approval(PermissionRequest)
        /// A question the agent put to the person, with the options it offered.
        case question(QuestionRequest)
    }

    /// What the waiting tool would do, by its family: what a decision made on words heard rather than read is sorted by
    /// (`CommandRisk`).
    public enum Action: Sendable, Equatable {
        case question
        case run
        case edit
        case read
        case use
    }

    public let kind: Kind
    public let lead: String
    public let object: String?
    public let options: [String]
    public let since: Date?
    public let action: Action

    public init(
        kind: Kind, lead: String, object: String?, options: [String], since: Date?, action: Action? = nil
    ) {
        self.kind = kind
        self.lead = lead
        self.object = object
        self.options = options
        self.since = since
        if let action {
            self.action = action
        } else if case .question = kind {
            self.action = .question
        } else {
            self.action = .use
        }
    }

    public var id: String {
        switch kind {
        case .approval(let request): return request.id
        case .question(let request): return request.id
        }
    }

    public var isApproval: Bool {
        if case .approval = kind { return true }
        return false
    }

    /// The ask a conversation holds, if it holds one: a question outranks an approval the way the
    /// status band's own order says.
    public static func reading(in state: ConversationState, since: Date? = nil) -> AgentAsk? {
        guard let said = ApprovalAsk.reading(in: state, whole: true) else { return nil }
        if let question = state.pendingQuestions.first {
            let options = question.questions.first?.options.map(\.label) ?? []
            return AgentAsk(
                kind: .question(question), lead: said.lead, object: said.object, options: options,
                since: since)
        }
        guard let permission = state.pendingPermissions.first else { return nil }
        return AgentAsk(
            kind: .approval(permission), lead: said.lead, object: said.object, options: [],
            since: since, action: action(in: state))
    }

    /// The family of the tool a permission waits on, from its name alone. A server's tool (`mcp__…`) is always used,
    /// whatever its name says it does.
    static func action(in state: ConversationState) -> Action {
        let calls = LiveActivityReading.turnCalls(in: state)
        guard let call = calls.first(where: { $0.status == .pending || $0.status == .running }) ?? calls.first,
            !call.name.lowercased().hasPrefix("mcp__")
        else { return .use }
        switch call.summaryKind {
        case .shell: return .run
        case .fileEdit, .fileWrite: return .edit
        case .fileRead, .fileSearch, .webSearch, .webFetch: return .read
        default: return .use
        }
    }
}

/// One agent working for a session: a subagent, or the work the process is carrying on its own.
public struct AgentChild: Sendable, Equatable, Identifiable {
    public enum Kind: Sendable, Equatable {
        case agent
        case background
    }

    public let id: String
    public let kind: Kind
    public let title: String
    public let line: String
    public let todos: (done: Int, total: Int)?
    public let startedAt: Date?
    public let isActive: Bool
    /// What it is doing in a few words and no clock: its todo, or the tool it has out.
    public let doing: String?
    public let toolCount: Int?
    /// When the listing last saw it move; nil for the work the process carries itself.
    public let updatedAt: Date?

    public init(
        id: String, kind: Kind, title: String, line: String, todos: (done: Int, total: Int)?,
        startedAt: Date?, isActive: Bool, doing: String? = nil, toolCount: Int? = nil,
        updatedAt: Date? = nil
    ) {
        self.id = id
        self.kind = kind
        self.title = title
        self.line = line
        self.todos = todos
        self.startedAt = startedAt
        self.isActive = isActive
        self.doing = doing
        self.toolCount = toolCount
        self.updatedAt = updatedAt
    }

    public static func == (lhs: AgentChild, rhs: AgentChild) -> Bool {
        lhs.id == rhs.id && lhs.kind == rhs.kind && lhs.title == rhs.title && lhs.line == rhs.line
            && lhs.todos?.done == rhs.todos?.done && lhs.todos?.total == rhs.todos?.total
            && lhs.startedAt == rhs.startedAt && lhs.isActive == rhs.isActive
            && lhs.doing == rhs.doing && lhs.toolCount == rhs.toolCount
            && lhs.updatedAt == rhs.updatedAt
    }
}

/// What a session this device is watching first-hand says right now, distilled once from its
/// conversation so a board, its peek and its hour read the same facts.
public struct AgentFacts: Sendable, Equatable {
    public enum Phase: Sendable, Equatable {
        case working
        case needsYou
        case retrying(attempt: Int)
        case background(tasks: Int, stalled: Bool)
        case idle
    }

    public let phase: Phase
    public let detail: LiveActivityDetail
    public let doing: String?
    /// What it is doing in words anyone can read, with the raw words a model could say better
    /// when no rule knew them.
    public let plain: PlainLine?
    public let object: AgentObject?
    public let tool: String?
    public let steps: [AgentStep]
    public let touched: [String]
    public let toolCount: Int
    public let startedAt: Date?
    public let endedAt: Date?
    public let ask: AgentAsk?
    public let children: [AgentChild]
    public let fill: ContextFill?
    public let tokens: Int?
    public let cost: Double?
    public let model: ModelSelection?
    public let effort: String?
    public let beat: [Int]
    public let failed: Bool
    /// What the open turn is doing, nil when none is open: the reading that tells a turn thinking
    /// from one whose tool is out.
    public let activity: ActivityKind?
    /// The turn in flight was summoned with ultracode by word, which the session's own effort
    /// does not say.
    public var ultracodeTurn = false
    /// What the agent said last in the turn, plain.
    public var said: String?
    /// The files the turn changed, with their line counts.
    public var edits: [WallFile] = []
    /// The agent's own plan. Set by the watcher, which reads it only when the conversation moved,
    /// since it reaches back past the turn.
    public var plan: TaskBoard?
    /// The turn told in short by the person's own model (Megatron's In short), or its outline
    /// until one is. Set by the tower only while a peek is showing the agent.
    public var told: NeuralGistLine?

    public var isRunning: Bool {
        switch phase {
        case .working, .needsYou, .retrying: return true
        case .background, .idle: return false
        }
    }

    /// Reads a conversation. `seen` is when this device first saw each call, and `stamps` when it
    /// saw the conversation move: both are facts about the watcher, not the server.
    public static func read(
        state: ConversationState, agents: [SubagentSummary], seen: [String: Date] = [:],
        stamps: [Date] = [], now: Date, catalog: [ModelInfo] = []
    ) -> AgentFacts {
        let live = LiveActivityReading.live(in: state)
        let ask = AgentAsk.reading(in: state, since: ask(since: state, seen: seen))
        let phase: Phase
        if ask != nil {
            phase = .needsYou
        } else if let retry = state.retry, state.status == .running {
            phase = .retrying(attempt: retry.attempt)
        } else if state.status == .running || state.compaction?.isRunning == true {
            phase = .working
        } else if let work = state.backgroundWork {
            phase = .background(tasks: max(work.tasks, working(agents)), stalled: work.stalled)
        } else if working(agents) > 0 {
            phase = .background(tasks: working(agents), stalled: false)
        } else {
            phase = .idle
        }
        let settled = phase == .idle ? LiveActivityReading.settled(from: state) : nil
        var steps = AgentLine.steps(in: state, limit: AgentRow.stepCount)
        for index in steps.indices { steps[index].seen = seen[steps[index].id] }
        let assistant = state.messages.last { $0.role == .assistant }
        let selection = assistant?.modelID.map {
            ModelSelection(providerID: assistant?.providerID ?? "", modelID: $0)
        }
        let turn = turnMessages(in: state)
        let tokens = turn.compactMap { $0.usage?.total ?? $0.totalTokens }.reduce(0, +)
        let cost = turn.compactMap(\.costUSD).reduce(0, +)
        var facts = AgentFacts(
            phase: phase, detail: settled?.detail ?? live.detail,
            doing: phase == .idle ? nil : AgentLine.doing(in: state),
            plain: phase == .idle ? nil : AgentPlain.doing(in: state),
            object: phase == .idle ? nil : AgentLine.object(in: state), tool: live.tool, steps: steps,
            touched: AgentLine.touched(in: state), toolCount: live.toolCount,
            startedAt: live.startedAt, endedAt: settled?.endedAt, ask: ask,
            children: children(agents: agents, background: state.backgroundWork, now: now),
            fill: fill(state, catalog: catalog),
            tokens: tokens > 0 ? tokens : nil, cost: cost > 0 ? cost : nil, model: selection,
            effort: assistant?.reasoningEffort, beat: AgentBeat.read(stamps: stamps, now: now),
            failed: state.lastFailure != nil,
            activity: phase == .idle ? nil : ActivityKind.inFlight(in: state))
        facts.ultracodeTurn = Ultracode.turnInvoked(state)
        facts.said = AgentLine.said(in: state)
        facts.edits = AgentLine.edits(in: state)
        return facts
    }

    /// The context fill, never counted from a transcript that has not loaded: a watch that holds
    /// only the turn streaming in would read an hour-long chat as a dozen tokens.
    private static func fill(_ state: ConversationState, catalog: [ModelInfo]) -> ContextFill? {
        let fill = ContextFill.read(messages: state.messages, catalog: catalog)
        guard fill?.basis == .estimated, !state.hasLoadedTranscript else { return fill }
        return nil
    }

    /// Agents still at work after the turn that sent them closed. The session handed its work to
    /// them, so it is not a session that finished.
    private static func working(_ agents: [SubagentSummary]) -> Int {
        agents.filter { $0.isActive && !$0.isCompleted }.count
    }

    private static func ask(since state: ConversationState, seen: [String: Date]) -> Date? {
        let id = state.pendingQuestions.first?.id ?? state.pendingPermissions.first?.id
        return id.flatMap { seen[$0] }
    }

    private static func doing(_ agent: SubagentSummary) -> String? {
        if let todo = agent.currentTodo, !todo.isEmpty { return String(todo.prefix(48)) }
        guard let tool = agent.currentTool, !tool.isEmpty else { return nil }
        return AgentPlain.tool(named: tool) ?? Localized.text("Using the %@ tool", AgentPlain.humanName(tool))
    }

    private static func turnMessages(in state: ConversationState) -> [ChatMessage] {
        var turn: [ChatMessage] = []
        for message in state.messages.reversed() {
            if message.role == .user { break }
            turn.append(message)
        }
        return turn
    }

    private static func children(
        agents: [SubagentSummary], background: BackgroundWork?, now: Date
    ) -> [AgentChild] {
        var children = agents.filter { $0.isActive && !$0.isCompleted }.map { agent in
            AgentChild(
                id: agent.id, kind: .agent,
                title: agent.title.isEmpty ? SubagentSummary.untitled : agent.title,
                line: StatusFacts.liveDetail(agent, at: now, under: .going),
                todos: agent.todosTotal.flatMap { total in
                    total > 0 ? (agent.todosDone ?? 0, total) : nil
                },
                startedAt: agent.startedAt, isActive: true, doing: doing(agent),
                toolCount: agent.toolCount, updatedAt: agent.updatedAt)
        }
        if let work = background, work.tasks > 0 {
            children.append(
                AgentChild(
                    id: "background", kind: .background,
                    title: work.task ?? Localized.text("Background work"),
                    line: work.stalled
                        ? Localized.text("stuck")
                        : Localized.text("in the background"),
                    todos: nil, startedAt: work.since, isActive: !work.stalled,
                    doing: work.task.map { AgentPlain.command($0, tense: .running).text }))
        }
        return children
    }
}
