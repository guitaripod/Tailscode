import CodingAgentKit
import Foundation

/// A chat row's second line, kept in pieces instead of joined into one dim run of words.
///
/// Four facts at one weight is a line that has to be read; the same four given three weights and
/// a column is a line that is scanned. The project is what a person recognises a conversation by,
/// the origin is only ever used to tell two machines apart, and the time worked belongs in a column
/// of its own down the right edge, where the figures of a list are compared with one another.
public struct SessionRowFacets: Equatable, Sendable {
    /// The directory the conversation is in, which is the name people actually use for it.
    public let project: String?
    /// Which machine, omitted when every row in the listing lives on the same one.
    public let server: String?
    /// Which agent answers, omitted when the machine already implies it. Kept apart from the
    /// machine because a narrow row gives the agent up first and the machine after it.
    public let agent: String?
    /// How long ago a chat at rest last moved, said among the words. Nil on one that is at work, and
    /// where ``figure`` says it.
    public let moved: String?
    /// What stands in the column at the line's end (``SessionRowTime/figure``).
    public let figure: String

    public init(project: String?, server: String?, agent: String?, moved: String? = nil, figure: String) {
        self.project = project
        self.server = server
        self.agent = agent
        self.moved = moved
        self.figure = figure
    }

    /// Which machine and which agent as one run of words, for a line with room for both.
    public var origin: String? {
        switch (server, agent) {
        case (let server?, let agent?): return "\(server) · \(agent)"
        case (let server?, nil): return server
        case (nil, let agent?): return agent
        case (nil, nil): return nil
        }
    }

    /// The left-hand facts as one string, for the clients and surfaces that only have room
    /// for a single label.
    public var lead: String {
        [project, origin, moved].compactMap { $0 }.joined(separator: " · ")
    }
}

/// What every row in a listing already has in common, so no row spends words repeating it.
///
/// A fleet of one server named on all 572 rows, or "Claude Code" written out once per row when
/// nothing else answers, is not information — it is the same word 572 times in the position a
/// reader's eye lands on. Computed from the rows the list matched — after its scope and filter,
/// before any cap on how many it draws — because whether a fact distinguishes anything is a
/// property of the list a person is looking at, never of one line in it, of the rows that happen
/// to be drawn, or of a fleet the filter left out.
public struct ChatListVocabulary: Equatable, Sendable {
    /// A project every row in the listing shares is left off wherever the machine or agent already
    /// says where the row lives; one row alone keeps it so its own place is still told.
    public let namesProject: Bool
    public let namesServer: Bool
    public let namesBackend: Bool
    /// A server in the listing has chats with an agent it hosts beside chats with another agent.
    /// Only the hosted agent's rows then say who answers: the server's own agent is what a chat
    /// is with unless told otherwise, and writing it on every row is the repeated word again.
    public let namesAgent: Bool
    /// The model and effort most of the listing runs, when one pair holds more than half of the
    /// rows that name a model. A row running it leaves its chip unsaid; a row on anything else
    /// says its own. Decided per row rather than as one switch for the list, so a single chat on
    /// another model brings back its own chip and not the chip of all eighteen hundred.
    public let dominant: ModelRun?

    /// A model as a listing records it, with the effort it runs at.
    public struct ModelRun: Hashable, Sendable {
        public let model: String
        public let effort: String?

        public init(model: String, effort: String?) {
            self.model = model
            self.effort = effort
        }
    }

    public static let full = ChatListVocabulary(
        namesProject: true, namesServer: true, namesBackend: true, namesAgent: true)

    public init(
        namesProject: Bool = true, namesServer: Bool, namesBackend: Bool, namesAgent: Bool = false,
        dominant: ModelRun? = nil
    ) {
        self.namesProject = namesProject
        self.namesServer = namesServer
        self.namesBackend = namesBackend
        self.namesAgent = namesAgent
        self.dominant = dominant
    }

    /// The agent is named only when the machine does not already imply it — one server running
    /// two backends, or hosting an agent beside its own. Two servers each running their own is a
    /// distinction the machine's name already draws, and in a sidebar the width spent writing
    /// "Claude Code" on every row is taken straight out of the title, which is the only part that
    /// identifies the conversation.
    public init<Row: HomeRow>(rows: [Row]) {
        var backendsPerServer: [String: Set<AgentType>] = [:]
        var agentsPerServer: [String: Set<String>] = [:]
        var projects: Set<String> = []
        var runs: [ModelRun: Int] = [:]
        var named = 0
        for row in rows {
            backendsPerServer[row.profileID, default: []].insert(row.backendType)
            agentsPerServer[row.profileID, default: []].insert(row.entry.session.agentID ?? "")
            if let project = row.project { projects.insert(project) }
            if let run = row.modelRun {
                runs[run, default: 0] += 1
                named += 1
            }
        }
        let leader = runs.max { $0.value == $1.value ? $0.key.model > $1.key.model : $0.value < $1.value }
        let sharedProject = rows.count > 1 && projects.count == 1
        self.init(
            namesProject: !sharedProject,
            namesServer: backendsPerServer.count > 1,
            namesBackend: backendsPerServer.values.contains { $0.count > 1 },
            namesAgent: agentsPerServer.values.contains { $0.count > 1 },
            dominant: leader.flatMap { $0.value * 2 > named ? $0.key : nil })
    }

    /// Whether a row's chip says anything the listing does not: any model but the dominant one,
    /// or the dominant model at another effort. A listing with no dominant pair names every chip.
    public func namesModel<Row: HomeRow>(of row: Row) -> Bool {
        guard let dominant else { return true }
        return row.modelRun != dominant
    }
}

extension ChatListVocabulary.ModelRun {
    /// What a listed conversation runs, read the way its chip reads it: the pick this device made
    /// for the chat wins over the server's record, which lags a pick until the next turn and maps
    /// ultracode to the tier under it, so a chat at ultracode is told apart from one at xhigh.
    public static func reading(_ entry: SessionEntry) -> Self? {
        let pick = ChatPicks.pick(for: entry)
        let model = pick.model ?? entry.session.model
        guard let model, !model.isEmpty else { return nil }
        let effort = pick.effort ?? entry.session.reasoningEffort
        return Self(model: model, effort: effort.flatMap { $0.isEmpty ? nil : $0 })
    }

    /// The same from the server's record alone, for a row that is walked and never drawn.
    public static func recorded(_ session: AgentSession) -> Self? {
        guard let model = session.model, !model.isEmpty else { return nil }
        return Self(model: model, effort: session.reasoningEffort.flatMap { $0.isEmpty ? nil : $0 })
    }
}
