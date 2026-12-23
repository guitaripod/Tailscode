import CodingAgentKit
import Foundation

/// A session as the board is given it: the listing's word, and what this device heard first-hand
/// when it was watching.
public struct AgentSource: Sendable {
    public let entry: SessionEntry
    public let facts: AgentFacts?
    /// Whether the machine answered its last listing; nil while nobody has asked.
    public let reachable: Bool?
    public let unread: Bool
    /// Whether the tower has taken the session on and is still reading its transcript.
    public let isComing: Bool

    public init(entry: SessionEntry, facts: AgentFacts?, reachable: Bool?, unread: Bool, isComing: Bool = false) {
        self.entry = entry
        self.facts = facts
        self.reachable = reachable
        self.unread = unread
        self.isComing = isComing && facts == nil
    }
}

/// An agent working, or carrying work, with what is known of it.
public struct AgentRow: Sendable, Equatable, Identifiable {
    /// How many of a watched row's steps it carries: what a wall tile has room to say.
    public static let stepCount = 8

    public let id: String
    public let profileID: String
    public let sessionID: String
    public let title: String
    public let machine: String
    public let chip: ModelChip?
    public let tone: ActivityTone
    public let motion: ActivityMotion
    public let line: String?
    public let startedAt: Date?
    public let beat: [Int]?
    public let children: [AgentChild]
    /// Agents the listing counts for a session nobody is watching, which it cannot name.
    public let listedAgents: Int
    public let isWatched: Bool
    public let isAway: Bool
    public let unread: Bool
    public let word: String?
    /// The last three steps, newest first, for a watched row.
    public var steps: [AgentStep] = []
    public var object: AgentObject?
    /// What it is doing in words anyone can read.
    public var plain: PlainLine?
    /// How full the model's window is, `0...1`, when it is known.
    public var contextShare: Double?
    public var activity: ActivityKind?
    public var retryAttempt: Int?
    /// Background work the machine has found stopped.
    public var isStuck = false
    /// When the listing last saw the session move.
    public var lastActivity: Date?
    /// What a wall tile with room says beyond the line.
    public var brief: WallBrief = .empty
    /// Who the agent is: its program, the house it thinks with and their colour.
    public var crest: AgentCrest?
    /// Whether it is about to be watched: its transcript is on its way, and only the listing has
    /// spoken of it so far.
    public var isComing = false
}

extension AgentRow {
    /// What a working agent's badge wears when the board can see inside its turn: the terminal
    /// while a command runs, the pencil while it edits, the brain while it thinks. Nil for a row
    /// that is only listed, waits on its provider or works in the background, which wear their
    /// tone's own mark.
    public var doingIcon: ActivityIcon? {
        guard tone == .live, retryAttempt == nil, !isStuck, isWatched else { return nil }
        return activity?.icon
    }
}

extension AgentAsk {
    /// The badge an agent that waits wears: the raised hand for a command it may not run unasked,
    /// the speech bubble for a question.
    public var icon: ActivityIcon {
        isApproval ? ActivityKind.needsApproval.icon : ActivityKind.needsAnswer.icon
    }
}

/// A session waiting on a person, with what it asks.
public struct AgentAskCard: Sendable, Equatable, Identifiable {
    public let id: String
    public let profileID: String
    public let sessionID: String
    public let title: String
    public let machine: String
    public let ask: AgentAsk
    public let chip: ModelChip?
    public let isAway: Bool
    public var startedAt: Date?
    public var beat: [Int]?
    public var children: [AgentChild] = []
    public var steps: [AgentStep] = []
    public var contextShare: Double?
    public var unread = false
    public var lastActivity: Date?
    public var brief: WallBrief = .empty
    public var crest: AgentCrest?
}

/// A turn that ended in the last hour.
public struct AgentFinish: Sendable, Equatable, Identifiable {
    public enum Outcome: Sendable, Equatable {
        case done
        case failed
        case stopped
        /// Ended while nobody here was watching, so how is not known.
        case unknown
    }

    public let id: String
    public let profileID: String
    public let sessionID: String
    public let title: String
    public let machine: String
    public let outcome: Outcome
    public let line: String
    public let endedAt: Date
    public let unread: Bool
    /// Why a turn failed, in the server's own words, apart from the line that frames it.
    public let reason: String?
    /// What the ending's tile says beyond its line: the agent's last words and the files changed.
    public var brief: WallBrief = .empty
    public var crest: AgentCrest?
    /// The model that worked on it and at what level, as its session says.
    public var chip: ModelChip?

    public init(
        id: String, profileID: String, sessionID: String, title: String, machine: String,
        outcome: Outcome, line: String, endedAt: Date, unread: Bool, reason: String? = nil
    ) {
        self.id = id
        self.profileID = profileID
        self.sessionID = sessionID
        self.title = title
        self.machine = machine
        self.outcome = outcome
        self.line = line
        self.endedAt = endedAt
        self.unread = unread
        self.reason = reason
    }
}

public struct AgentMachine: Sendable, Equatable, Identifiable {
    public let id: String
    public let name: String
    public let reachable: Bool?
    public let running: Int
}

/// Every agent this device knows of, in the order a person has to deal with them: what waits on
/// them, what is working, what the machines carry in the background, what just ended. Each session
/// stands once, in the most urgent place it belongs.
public struct AgentBoard: Sendable, Equatable {
    public struct Headline: Sendable, Equatable {
        public let working: Int
        public let needsYou: Int
        public let background: Int
        public let unread: Int
    }

    public let headline: Headline
    public let needsYou: [AgentAskCard]
    public let working: [AgentRow]
    public let background: [AgentRow]
    public let finished: [AgentFinish]
    public let machines: [AgentMachine]
    public let watched: Int
    public let running: Int

    public static let finishedWindow: TimeInterval = 3600

    public static let empty = AgentBoard(
        headline: Headline(working: 0, needsYou: 0, background: 0, unread: 0), needsYou: [],
        working: [], background: [], finished: [], machines: [], watched: 0, running: 0)

    public var isEmpty: Bool { needsYou.isEmpty && working.isEmpty && background.isEmpty }

    /// The row of an agent at work or with work of its own running.
    public func row(_ id: String) -> AgentRow? {
        working.first { $0.id == id } ?? background.first { $0.id == id }
    }

    public func ask(_ id: String) -> AgentAskCard? { needsYou.first { $0.id == id } }

    public func finish(_ id: String) -> AgentFinish? { finished.first { $0.id == id } }

    /// The crest of the agent standing under `key`, wherever on the board it stands.
    public func crest(_ key: String) -> AgentCrest? {
        needsYou.first { $0.id == key }?.crest ?? working.first { $0.id == key }?.crest
            ?? background.first { $0.id == key }?.crest ?? finished.first { $0.id == key }?.crest
    }

    /// Whether a row needs to say which machine it is on: only when there is more than one.
    public var showsMachines: Bool { machines.count > 1 }

    /// "2 working · 1 needs you", or the plain thing when there is nothing to say.
    public var sentence: String {
        var parts: [String] = []
        if headline.working > 0 { parts.append(Localized.text("%d working", headline.working)) }
        if headline.needsYou > 0 { parts.append(Localized.text("%d needs you", headline.needsYou)) }
        if parts.isEmpty, headline.background > 0 {
            parts.append(Localized.text("%d in the background", headline.background))
        }
        return parts.isEmpty ? Localized.text("Nothing is running") : parts.joined(separator: " · ")
    }

    /// What the board is watching, said as it is: all of them, or the six it can afford of more, then
    /// each machine once, however many servers on it are listed.
    public var watchLine: String {
        var seen: Set<String> = []
        let names = machines.map(\.name).filter { seen.insert($0).inserted }.joined(separator: ", ")
        let lead: String
        if running == 0 {
            lead = Localized.text("Nothing to watch")
        } else if watched >= running {
            lead = running == 1
                ? Localized.text("Watching the one running")
                : Localized.text("Watching all %d running", running)
        } else {
            lead = Localized.text("Watching %d of %d running", watched, running)
        }
        return names.isEmpty ? lead : lead + " · " + names
    }

    public static func read(
        sources: [AgentSource], finished ledger: [AgentFinish] = [], now: Date
    ) -> AgentBoard {
        let live = sources.filter { !$0.entry.session.isSubagent && $0.entry.session.archived != true }
        var asks: [(AgentAskCard, Date)] = []
        var working: [AgentRow] = []
        var background: [AgentRow] = []
        var settled: Set<String> = []
        for source in live {
            let key = key(source)
            if let facts = source.facts, let ask = facts.ask {
                asks.append(
                    (
                        AgentAskCard(
                            id: key, profileID: source.entry.profileID,
                            sessionID: source.entry.session.id, title: title(source),
                            machine: source.entry.profileName, ask: ask,
                            chip: chip(source),
                            isAway: source.reachable == false, startedAt: facts.startedAt,
                            beat: facts.beat, children: facts.children,
                            steps: Array(facts.steps.prefix(AgentRow.stepCount)),
                            contextShare: facts.fill?.fraction, unread: source.unread,
                            lastActivity: source.entry.session.updatedAt,
                            brief: WallBrief.read(facts), crest: AgentCrest.read(source.entry)),
                        ask.since ?? now
                    ))
                continue
            }
            if source.facts == nil, let question = source.entry.session.openQuestion {
                asks.append((listedAsk(source, question), source.entry.session.updatedAt))
                continue
            }
            if var row = runningRow(source, now: now) {
                row.crest = AgentCrest.read(source.entry)
                row.isComing = source.isComing
                working.append(row)
            } else if var row = backgroundRow(source, now: now) {
                row.crest = AgentCrest.read(source.entry)
                row.isComing = source.isComing
                background.append(row)
            } else {
                settled.insert(key)
            }
        }
        asks.sort { $0.1 < $1.1 }
        working.sort { lhs, rhs in
            if lhs.isWatched != rhs.isWatched { return lhs.isWatched }
            return (lhs.startedAt ?? .distantPast) > (rhs.startedAt ?? .distantPast)
        }
        background.sort { ($0.startedAt ?? .distantPast) > ($1.startedAt ?? .distantPast) }
        let ended = finishes(ledger, sources: live, settled: settled, now: now)
        let machines = machines(live)
        return AgentBoard(
            headline: Headline(
                working: working.count, needsYou: asks.count, background: background.count,
                unread: ended.filter(\.unread).count),
            needsYou: asks.map(\.0), working: working, background: background, finished: ended,
            machines: machines,
            watched: live.filter { $0.facts?.isRunning ?? ($0.isComing && isListedRunning($0)) }.count,
            running: asks.count + working.count)
    }

    /// Whether the listing alone says a session's turn is out: at work, or stopped at a question.
    private static func isListedRunning(_ source: AgentSource) -> Bool {
        source.entry.session.isWorking || source.entry.session.openQuestion != nil
    }

    /// A question only the listing has told of, which knows its words and not what it offers: it is
    /// answered in its chat.
    private static func listedAsk(_ source: AgentSource, _ question: AskedQuestion) -> AgentAskCard {
        let session = source.entry.session
        let request = QuestionRequest(
            id: question.id, sessionID: session.id,
            questions: [
                QuestionRequest.Item(question: question.text, header: "", options: [], multiple: false, custom: true)
            ])
        return AgentAskCard(
            id: key(source), profileID: source.entry.profileID, sessionID: session.id,
            title: title(source), machine: source.entry.profileName,
            ask: AgentAsk(
                kind: .question(request), lead: question.text, object: nil, options: [],
                since: session.updatedAt),
            chip: chip(source), isAway: source.reachable == false, unread: source.unread,
            lastActivity: session.updatedAt, crest: AgentCrest.read(source.entry))
    }

    private static func key(_ source: AgentSource) -> String {
        source.entry.profileID + "/" + source.entry.session.id
    }

    private static func title(_ source: AgentSource) -> String {
        let title = source.entry.session.title
        return AgentSession.isPlaceholderTitle(title) ? Localized.text("New chat") : title
    }

    /// The session's model and effort, with a turn summoned by the word read as the ultracode it
    /// runs at: the chat's own effort cannot say so, and the transcript can.
    private static func chip(_ source: AgentSource) -> ModelChip? {
        let chip = ModelBadge.chip(for: source.entry)
        guard source.facts?.ultracodeTurn == true, let chip, !chip.isUltracode else { return chip }
        return ModelChip(name: chip.name, family: chip.family, effort: Ultracode.effortLevel)
    }

    private static func runningRow(_ source: AgentSource, now: Date) -> AgentRow? {
        let session = source.entry.session
        if let facts = source.facts {
            switch facts.phase {
            case .working:
                return row(source, facts: facts, tone: .live, motion: .working, word: nil, now: now)
            case .retrying:
                return row(
                    source, facts: facts, tone: .live, motion: .turning,
                    word: Localized.text("waiting on the provider"), now: now)
            case .needsYou, .background, .idle:
                return nil
            }
        }
        guard session.isWorking else { return nil }
        return AgentRow(
            id: key(source), profileID: source.entry.profileID, sessionID: session.id,
            title: title(source), machine: source.entry.profileName,
            chip: chip(source), tone: .live, motion: .working,
            line: session.agentTask, startedAt: nil, beat: nil, children: [],
            listedAgents: session.activeAgents ?? 0, isWatched: false,
            isAway: source.reachable == false, unread: source.unread, word: nil,
            lastActivity: session.updatedAt)
    }

    private static func backgroundRow(_ source: AgentSource, now: Date) -> AgentRow? {
        let session = source.entry.session
        let work: BackgroundWork?
        var children: [AgentChild] = []
        var watched = false
        if let facts = source.facts {
            guard case .background(let tasks, let stalled) = facts.phase else { return nil }
            work = BackgroundWork(
                tasks: tasks, task: facts.children.first { $0.kind == .background }?.title,
                since: facts.children.first { $0.kind == .background }?.startedAt, stalled: stalled)
            children = facts.children
            watched = true
        } else {
            work = session.backgroundWork
        }
        guard let work, work.tasks > 0 else { return nil }
        let line =
            work.task
            ?? (work.tasks == 1
                ? Localized.text("one task running")
                : Localized.text("%d tasks running", work.tasks))
        return AgentRow(
            id: key(source), profileID: source.entry.profileID, sessionID: session.id,
            title: title(source), machine: source.entry.profileName,
            chip: chip(source), tone: work.stalled ? .attention : .live,
            motion: work.stalled ? .still : .working, line: line, startedAt: work.since,
            beat: nil, children: watched ? children : [], listedAgents: 0, isWatched: watched,
            isAway: source.reachable == false, unread: source.unread,
            word: work.stalled ? Localized.text("stuck") : nil,
            steps: Array((source.facts?.steps ?? []).prefix(AgentRow.stepCount)),
            contextShare: source.facts?.fill?.fraction, isStuck: work.stalled,
            lastActivity: session.updatedAt, brief: source.facts.map(WallBrief.read) ?? .empty)
    }

    private static func row(
        _ source: AgentSource, facts: AgentFacts, tone: ActivityTone, motion: ActivityMotion,
        word: String?, now: Date
    ) -> AgentRow {
        let session = source.entry.session
        var attempt: Int?
        if case .retrying(let tries) = facts.phase { attempt = tries }
        return AgentRow(
            id: key(source), profileID: source.entry.profileID, sessionID: session.id,
            title: title(source), machine: source.entry.profileName,
            chip: chip(source), tone: tone, motion: motion,
            line: facts.doing, startedAt: facts.startedAt, beat: facts.beat,
            children: facts.children, listedAgents: 0, isWatched: true,
            isAway: source.reachable == false, unread: source.unread, word: word,
            steps: Array(facts.steps.prefix(AgentRow.stepCount)), object: facts.object,
            plain: facts.plain, contextShare: facts.fill?.fraction, activity: facts.activity,
            retryAttempt: attempt,
            lastActivity: session.updatedAt, brief: WallBrief.read(facts))
    }

    /// The last hour's endings: what this device watched end, then the sessions the listing says
    /// moved since the person last looked, which it cannot say more of than that they ended.
    private static func finishes(
        _ ledger: [AgentFinish], sources: [AgentSource], settled: Set<String>, now: Date
    ) -> [AgentFinish] {
        let known = Dictionary(sources.map { (key($0), $0.entry) }, uniquingKeysWith: { first, _ in first })
        let recent = ledger.filter { now.timeIntervalSince($0.endedAt) < finishedWindow }.map { finish in
            var worn = finish
            guard let entry = known[finish.id] else { return worn }
            if worn.crest == nil { worn.crest = AgentCrest.read(entry) }
            if worn.chip == nil { worn.chip = ModelBadge.chip(for: entry) }
            return worn
        }
        let watched = Set(recent.map(\.id))
        let listed = sources.compactMap { source -> AgentFinish? in
            let id = key(source)
            let session = source.entry.session
            guard settled.contains(id), !watched.contains(id), source.unread,
                now.timeIntervalSince(session.updatedAt) < finishedWindow
            else { return nil }
            var finish = AgentFinish(
                id: id, profileID: source.entry.profileID, sessionID: session.id,
                title: title(source), machine: source.entry.profileName, outcome: .unknown,
                line: Localized.text("Finished"), endedAt: session.updatedAt, unread: true)
            finish.crest = AgentCrest.read(source.entry)
            finish.chip = ModelBadge.chip(for: source.entry)
            return finish
        }
        return (recent + listed).sorted { $0.endedAt > $1.endedAt }
    }

    private static func machines(_ sources: [AgentSource]) -> [AgentMachine] {
        var order: [String] = []
        var names: [String: String] = [:]
        var reach: [String: Bool?] = [:]
        var running: [String: Int] = [:]
        for source in sources {
            let id = source.entry.profileID
            if names[id] == nil {
                order.append(id)
                names[id] = source.entry.profileName
            }
            reach[id] = source.reachable
            if source.facts?.isRunning ?? isListedRunning(source) {
                running[id, default: 0] += 1
            }
        }
        return order.map {
            AgentMachine(id: $0, name: names[$0] ?? $0, reachable: reach[$0] ?? nil, running: running[$0] ?? 0)
        }
    }
}

extension AgentFinish {
    /// How a turn is remembered in a line: how long, how much, what it touched — or what went wrong.
    public static func line(
        outcome: Outcome, duration: TimeInterval?, tools: Int, files: Int, failure: String? = nil
    ) -> String {
        switch outcome {
        case .failed:
            if let failure, !failure.isEmpty { return Localized.text("Failed: %@", failure) }
            return Localized.text("Something went wrong")
        case .stopped:
            return Localized.text("Stopped")
        case .unknown:
            return Localized.text("Finished")
        case .done:
            var parts = [Localized.text("Done")]
            if let duration, duration >= 1 { parts[0] += " " + Localized.text("in %@", clock(duration)) }
            if tools > 0 { parts.append(Localized.text("%lld tools", tools)) }
            if files > 0 {
                parts.append(
                    files == 1
                        ? Localized.text("edited 1 file") : Localized.text("edited %lld files", files))
            }
            return parts.joined(separator: " · ")
        }
    }

    static func clock(_ seconds: TimeInterval) -> String {
        let total = Int(seconds.rounded())
        if total < 60 { return "\(total)s" }
        let minutes = total / 60
        if minutes < 60 { return "\(minutes)m" }
        return "\(minutes / 60)h \(minutes % 60)m"
    }
}
