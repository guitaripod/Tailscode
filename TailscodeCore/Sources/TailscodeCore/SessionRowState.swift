import CodingAgentKit
import Foundation

/// What a row in the chat list is currently saying.
///
/// Every state a session can be in has a component here rather than being inferred at the call
/// site: a list that silently renders "nothing is happening" for four different reasons is the
/// thing this app most needs not to do.
public enum SessionRowState: Equatable, Sendable {
    /// A turn is running and it needs an answer before it can go on.
    case awaitingApproval
    /// A turn is running.
    case live
    /// No turn is open, and the agent's process is still working for the conversation — a
    /// command it started and stepped back from. It will speak again on its own, so the row stays
    /// with the live ones rather than falling in with everything that finished.
    case background(tasks: Int)
    /// No turn is open, the process is still resident, and the machine has found its work stuck:
    /// a shell past its budget with nothing moving for a whole window. It stays with the live
    /// rows — the process is holding the conversation — but it will not speak again on its own,
    /// and the row says so rather than promising a finish that is not coming.
    case stalled(tasks: Int)
    /// Listed, reachable, nothing running.
    case idle
    /// Its server did not answer the last listing; what is shown is remembered, not observed.
    case offline
    /// The last turn ended in an error.
    case failed
    /// The machine ended its work to free memory and the turn is not over: the server goes on with
    /// it by itself once there is room (`picksUp`), or has given up doing so and leaves it to the
    /// person.
    case pending(picksUp: Bool)

    public var pill: (text: String, css: String)? {
        switch self {
        case .awaitingApproval: return (Localized.text("NEEDS YOU"), "pill-needs")
        case .live: return (Localized.text("LIVE"), "pill-live")
        case .background: return (Localized.text("BACKGROUND"), "pill-live")
        case .stalled: return (Localized.text("STALLED"), "pill-needs")
        case .failed: return (Localized.text("FAILED"), "pill-error")
        case .offline: return (Localized.text("OFFLINE"), "pill-offline")
        case .pending: return (Localized.text("PENDING"), needsYou ? "pill-needs" : "pill-live")
        case .idle: return nil
        }
    }

    /// The row's state in the vocabulary every client animates from. A listing can say that a turn
    /// is open but never what it is doing, so a live row is `.working` rather than a guess between
    /// thinking and writing; a chat this device is streaming says more, in its own chrome.
    /// Idle has no activity at all — the absence is the point, and a badge reading "idle" is noise.
    public var activity: ActivityKind? {
        switch self {
        case .awaitingApproval: return .needsApproval
        case .live: return .working
        case .background(let tasks): return .inBackground(tasks: tasks)
        case .stalled(let tasks): return .stalled(tasks: tasks)
        case .failed: return .failed
        case .offline: return .offline
        case .pending(let picksUp): return .pending(picksUp: picksUp)
        case .idle: return nil
        }
    }

    /// Whether the row's process is carrying work between turns — the state a person can end
    /// from the list, stuck or not.
    public var carriesBackgroundWork: Bool {
        switch self {
        case .background, .stalled: return true
        case .live, .awaitingApproval, .idle, .offline, .failed, .pending: return false
        }
    }

    /// What the glyph column draws, including for idle — a row that is doing nothing still holds
    /// its column, so a list of mixed states keeps one straight edge down its left side.
    public var icon: ActivityIcon {
        activity?.icon ?? .idle
    }

    public var glyph: (text: String, css: String) { (icon.glyph, icon.glyphCSS) }

    /// Whether a turn is open on the server, which is the state a person can stop from the list.
    /// Work carried between turns is ended by its own action, never by this one.
    public var hasOpenTurn: Bool {
        switch self {
        case .live, .awaitingApproval: return true
        case .background, .stalled, .idle, .offline, .failed, .pending: return false
        }
    }

    /// Whether the row is waiting on the person. A turn stopped to ask is the plain case; stuck work
    /// and work the machine no longer goes on with by itself are the others, because neither will
    /// speak again on its own. All lead the list, above everything that is merely busy.
    public var needsYou: Bool {
        switch self {
        case .awaitingApproval, .stalled: return true
        case .pending(let picksUp): return !picksUp
        case .live, .background, .idle, .offline, .failed: return false
        }
    }

    /// Whether the row waits for its machine and goes on without anybody: neither at work nor over.
    public var isPending: Bool { self == .pending(picksUp: true) }

    /// Whether the row is a turn in flight. A turn that stopped to ask something is still one — it
    /// is the one the person most needs to find — so it never falls back into recency with
    /// everything that finished hours ago. So does a conversation whose process is still working
    /// between turns: it is going to speak again.
    public var isInFlight: Bool {
        switch self {
        case .live, .awaitingApproval, .background, .stalled: return true
        case .idle, .offline, .failed, .pending: return false
        }
    }
}

/// What this device knows about a session first-hand, which a listing cannot tell it.
///
/// A listing is a poll of another machine: it reports `active` for the seconds a turn is literally
/// open on the server and says nothing about a turn that stopped to ask permission, nothing about
/// one that failed, and nothing at all in the window between the local stream starting a turn and
/// the server's next sweep. A client that is streaming a conversation knows all of that already,
/// so it hands it in here instead of leaving the row to guess from a stale flag.
public enum SessionPresence: Sendable, Equatable {
    /// Nothing on this device is watching it; the listing is the only witness.
    case unobserved
    /// Something here is watching and has not been told anything yet. Not an answer: a watcher
    /// that has just subscribed knows strictly less than the one it replaced, and a row must never
    /// be settled on that difference.
    case unsettled
    /// A turn is running here, optionally with the step it is on.
    case running(String?)
    /// A turn is running here and is waiting to be answered.
    case awaitingApproval
    /// No turn is open here, and the agent's process is still carrying work for the conversation.
    case background(tasks: Int)
    /// No turn is open here, the process is still carrying work, and the server has found that
    /// work stuck.
    case stalled(tasks: Int)
    /// The last turn this device watched ended in a failure.
    case failed

    public var isInFlight: Bool {
        switch self {
        case .running, .awaitingApproval, .background, .stalled: return true
        case .unobserved, .unsettled, .failed: return false
        }
    }

    /// How much a reading is worth when two witnesses on this device disagree about one
    /// conversation. A settled "nothing is running" outranks a watcher that has not been told
    /// anything yet; a turn in flight outranks both, because only a witness that has heard the
    /// server can claim one.
    public var rank: Int {
        switch self {
        case .unsettled: return 0
        case .unobserved: return 1
        case .failed: return 2
        case .background, .stalled: return 3
        case .running: return 4
        case .awaitingApproval: return 5
        }
    }

    /// The presence a conversation state reads as, shared by the pane drawing the chat and the
    /// background watcher that keeps the row alive after the pane moved on — the two must never
    /// disagree about a turn. A question or an approval outranks merely being busy, and a turn in
    /// flight outranks a failure: a failure ends the turn it belongs to, so one held beside a
    /// running turn is an earlier turn's, or a read that failed under a turn that went on. Work a
    /// process still carries outranks it too, and the failure is said once that has ended. A
    /// conversation nobody has told anything yet has nothing to report at all, not even a failure
    /// it inherited.
    public static func reading(_ state: ConversationState, step: String?) -> SessionPresence {
        if state.status == .unknown { return .unsettled }
        if !state.pendingPermissions.isEmpty || !state.pendingQuestions.isEmpty {
            return .awaitingApproval
        }
        if state.status == .running || state.compaction?.isRunning == true {
            return .running(step.map(readable))
        }
        if let work = state.backgroundWork {
            return work.stalled ? .stalled(tasks: work.tasks) : .background(tasks: work.tasks)
        }
        return state.lastFailure == nil ? .unobserved : .failed
    }

    /// A step the desktops name by the tool alone, with an MCP tool's wire name read as words.
    private static func readable(_ step: String) -> String {
        PeerCallWords.tool(named: step) ?? (step.hasPrefix("mcp__") ? AgentPlain.humanName(step) : step)
    }
}

/// Everything one row needs, derived once so the widget builder has no logic in it.
public struct SessionRowModel: Equatable, Sendable {
    public let entry: SessionEntry
    public let state: SessionRowState
    public let title: String
    public private(set) var detail: String
    public let unread: Bool
    public let saved: Bool
    public let pinned: Bool
    /// The project the conversation belongs to, which is what a person calls it: the folder it was
    /// given, or the one its server found it worked in.
    public let project: String?
    /// What is drawn before the project's name.
    public let projectMark: ProjectMark?
    /// The machine it lives on, and the agent answering there, kept apart so a list can drop
    /// either one when it distinguishes nothing.
    public let serverName: String
    public let backendName: String
    public let backendShortName: String
    /// How long the agent has worked in it and when it last moved.
    public let time: SessionRowTime
    /// What the column at the row's end says: ``SessionRowTime/figure``, or, on a calendar's row, the
    /// clock time that put it on its day (``stamped(_:)``).
    public private(set) var figure: String
    /// When a chat at rest last moved, said among the row's words; nil where it is not.
    public private(set) var moved: String?
    /// What the agent is working on, when it is working — the line a busy row leads with.
    public let snippet: String?
    /// What the answer that closed the last turn began with, when the server quotes it. A row
    /// says it only while it is unread.
    public let lastWords: String?
    /// How long ago this row's machine last answered, in the age column's form, while it is not
    /// answering: the news line of an offline row. The age column freezes at the last reading,
    /// and this is the one figure on the row that keeps growing.
    public let lastHeard: String?
    /// The model and effort the chat runs, read once with this device's picks, which is what the
    /// listing's vocabulary weighs to decide whether the row's chip says anything.
    public let modelRun: ChatListVocabulary.ModelRun?
    /// The model family and the effort the filter files the chat under, read from ``modelRun``.
    public let modelFacet: String?
    public let effortFacet: String?
    /// The question the row waits on when only the listing has told of it: nobody here is watching
    /// the chat, so the row has no more to go by than its words.
    public let listedQuestion: String?

    /// - Parameter presence: what this device is watching first-hand. First-hand beats the
    ///   listing in both directions: a turn running here is live before the server's sweep agrees,
    ///   and a server that missed a listing cannot make a conversation this device is streaming
    ///   look offline.
    /// - Parameter observedAt: when this row's server was last heard from. An age is a claim about
    ///   a machine this device is not on, so once that machine stops answering the claim stops
    ///   growing: the column freezes at the last reading rather than ageing a turn nobody can see.
    ///   Nil leaves the row on this device's clock, which is right for a server that is answering.
    public init(
        entry: SessionEntry, unreachable: Bool, unread: Bool, saved: Bool, pinned: Bool = false,
        presence: SessionPresence = .unobserved, observedAt: Date? = nil, now: Date = Date()
    ) {
        self.entry = entry
        self.unread = unread
        self.saved = saved
        self.pinned = pinned
        self.title =
            entry.session.hasPlaceholderTitle
            ? Localized.text("New conversation") : AgentPlain.oneLine(entry.session.title)
        self.project = entry.session.projectLabel
        self.projectMark = project == nil ? nil : ProjectMark.of(entry)
        self.serverName = entry.profileName
        self.backendName = ServerLabel.agent(of: entry.session, on: entry.backendType)
        self.backendShortName = ServerLabel.compactAgent(of: entry.session, on: entry.backendType)
        self.state = Self.resolvedState(entry: entry, unreachable: unreachable, presence: presence)
        self.time = SessionRowTime(entry.session, asOf: unreachable ? (observedAt ?? now) : now)
        self.figure = time.figure
        self.moved = time.movedBeside(atWork: state.isInFlight)
        self.detail = [
            project, ServerLabel.display(name: entry.profileName, agent: backendShortName), moved, figure,
        ].compactMap { $0 }.joined(separator: " · ")
        self.listedQuestion =
            state == .awaitingApproval && presence != .awaitingApproval
            ? entry.session.openQuestion?.text : nil
        self.lastWords = entry.session.lastWords.flatMap { $0.isEmpty ? nil : $0 }
        self.lastHeard = unreachable ? observedAt.map { Elapsed.age(of: $0, asOf: now) } : nil
        let snippet: String?
        switch presence {
        case .running(let step) where step?.isEmpty == false:
            snippet = step.map(AgentPlain.caption)
        default:
            snippet =
                entry.session.isWorking
                ? entry.session.agentTask.map(AgentPlain.caption)
                : Self.backgroundSnippet(entry.session.backgroundWork, state: state)
        }
        self.snippet = snippet
        let run = ChatListVocabulary.ModelRun.reading(entry)
        self.modelRun = run
        self.modelFacet = ChatModelFacet.model(of: run)
        self.effortFacet = ChatModelFacet.effort(of: run)
    }

    /// The same row with its column saying something else: a calendar's day says when on that
    /// day the chat moved (17:42) or began (began 10:16) rather than how long ago.
    public func stamped(_ stamp: String) -> SessionRowModel {
        guard stamp != figure else { return self }
        var copy = self
        copy.figure = stamp
        copy.moved = nil
        copy.detail = [
            project, ServerLabel.display(name: entry.profileName, agent: backendShortName), stamp,
        ].compactMap { $0 }.joined(separator: " · ")
        return copy
    }

    /// The words a typed filter is matched against, folded (``ChatListMatcher``): the title, the
    /// project, the machine, the agent and what a working turn is on. Never the age, never the
    /// last answer (it goes when the chat is read) and never the folder (it matches every path).
    /// Folded when a filter asks and never when the row is made: a walk runs on every streamed
    /// step and words are typed far less often.
    public var haystack: String {
        let names = backendName == backendShortName ? backendName : "\(backendName) \(backendShortName)"
        return ChatListMatcher.haystack(
            title: title, project: project, server: serverName, agent: names, snippet: snippet)
    }

    /// The line under a row carrying work: the task in the agent's own words, and how long the
    /// machine has been at it. The age is the part a reader needs — a build a minute old and a
    /// shell that has sat there since morning wear the same pill, and only the clock tells them
    /// apart. A server too old to say when it began gets the words alone.
    static func backgroundSnippet(_ work: BackgroundWork?, state: SessionRowState) -> String? {
        guard state.carriesBackgroundWork, let work else { return nil }
        return backgroundWords(work)
    }

    /// The task in the agent's own words and how long the machine has been at it, nil when the
    /// server said neither.
    public static func backgroundWords(_ work: BackgroundWork) -> String? {
        let running: String? = work.since.map { Localized.text("for %@", Elapsed.age(of: $0)) }
        let words: [String] = [work.task.map(AgentPlain.caption), running].compactMap { $0 }
        return words.isEmpty ? nil : words.joined(separator: " · ")
    }

    /// The row's second line, split into the weights a client draws it at and stripped of
    /// whatever the listing as a whole already says. A row that would be left with nothing on its
    /// left falls back to naming its server: an anonymous line is worse than a repeated one.
    public func facets(_ vocabulary: ChatListVocabulary = .full) -> SessionRowFacets {
        var server: String? = vocabulary.namesServer ? serverName : nil
        var agent: String?
        if vocabulary.namesBackend || namesItsAgent(vocabulary),
            !serverName.localizedCaseInsensitiveContains(backendShortName)
        {
            agent = backendShortName
        }
        let named: String? = server ?? agent
        let leadProject = vocabulary.namesProject || named == nil ? project : nil
        if server == nil, agent == nil, leadProject == nil { server = serverName }
        return SessionRowFacets(project: leadProject, server: server, agent: agent, moved: moved, figure: figure)
    }

    /// Whether this row's origin is where its agent is said: a chat with an agent its server
    /// hosts, in a listing that holds another agent's chats on that server, while the model's
    /// chip is not already saying it (``ModelNaming``).
    private func namesItsAgent(_ vocabulary: ChatListVocabulary) -> Bool {
        vocabulary.namesAgent && !ModelNaming.namesAgent && entry.session.agentID?.isEmpty == false
    }

    /// How hard the row's title is pressed, on ``ChatRowInk``'s three rungs.
    public var emphasis: ChatRowInk.Emphasis {
        ChatRowInk.emphasis(state: state, unread: unread)
    }

    /// What the state column draws. A state always wins the column, the unread dot takes it on a
    /// row at rest, and a read row at rest leaves it empty, so a mark there always means something.
    public var columnMark: ChatRowInk.ColumnMark {
        if let activity = state.activity { return .activity(activity) }
        return unread ? .unread : .none
    }

    /// The small marks after the title: what the person set this chat aside as, and whether a
    /// schedule asks in it. A mark the row's own heading already says is not repeated under it.
    public func titleMarks(under section: SessionSection?) -> [ChatRowInk.TitleMark] {
        var marks: [ChatRowInk.TitleMark] = []
        if pinned, section != .pinned { marks.append(.pinned) }
        if saved, section != .saved { marks.append(.saved) }
        if entry.session.isScheduled == true { marks.append(.scheduled) }
        if inReview { marks.append(.pullRequest) }
        return marks
    }

    /// The order the row's six states are decided in. What this device watched wins over what the
    /// listing remembered, except a failure the listing has seen a newer turn past, an unreachable
    /// server outranks a flag it can no longer vouch for, a question the listing carries outranks a
    /// turn that is only open because of it, and
    /// `isWorking` — not the bare `isActive` — is the listing's own answer, so a session whose
    /// subagents are still out counts as live. Work a process carries between turns comes after a
    /// turn, because a turn is the louder fact, and before idle, because it is not.
    public static func resolvedState(
        entry: SessionEntry, unreachable: Bool, presence: SessionPresence
    ) -> SessionRowState {
        switch presence {
        case .awaitingApproval: return .awaitingApproval
        case .running: return .live
        case .background(let tasks): return .background(tasks: tasks)
        case .stalled(let tasks): return .stalled(tasks: tasks)
        case .failed where !unreachable && !entry.session.isWorking && entry.session.pending == nil: return .failed
        case .failed, .unobserved, .unsettled: break
        }
        if unreachable { return .offline }
        if entry.session.openQuestion != nil { return .awaitingApproval }
        if entry.session.isWorking { return .live }
        if let work = entry.session.backgroundWork {
            return work.stalled ? .stalled(tasks: work.tasks) : .background(tasks: work.tasks)
        }
        if let pending = entry.session.pending { return .pending(picksUp: pending.picksUp) }
        return .idle
    }

    /// The project a chat's folder names, nil for a folder that is no project of the person's:
    /// the working folder a server gave every chat nobody pointed anywhere. A chat there reads as
    /// one on the machine, like a Claude Code chat started with no folder, and not as a project
    /// called "workdir".
    static func projectName(_ path: String) -> String? {
        var trimmed = Substring(path)
        while trimmed.utf8.count > 1, trimmed.hasSuffix("/") { trimmed = trimmed.dropLast() }
        guard !serverWorkingFolders.contains(where: { trimmed.hasSuffix($0) }) else { return nil }
        return folderName(path)
    }

    /// Where omp-bridge, the server Oh My Pi's chats were had through before Tailscode's own, and
    /// tailscode-server run every chat that named no folder.
    static let serverWorkingFolders = ["/.omp-bridge/workdir", "/agentapi-workdir"]

    /// The last component of a folder path, read off the string: building a file URL for it cost
    /// more than the rest of a row together, and Home builds every row of the fleet on each refresh.
    static func folderName(_ path: String) -> String {
        var trimmed = Substring(path)
        while trimmed.utf8.count > 1, trimmed.hasSuffix("/") { trimmed = trimmed.dropLast() }
        guard trimmed != "/", let slash = trimmed.lastIndex(of: "/") else { return String(trimmed) }
        return String(trimmed[trimmed.index(after: slash)...])
    }
}

/// The facts a band, a heading and the sentence over them read from a conversation — everything
/// Home decides *before* it decides to draw the row.
///
/// A full ``SessionRowModel`` words a row for the glass: a title, a folder, a machine, an age, the
/// line under it. Home shows twenty rows out of a fleet of thousands, and wording all of them to
/// find out which twenty cost most of a frame on every listing refresh. A client walks the fleet in
/// this instead, and builds the row only for what it draws.
/// A row a board can be walked over. The walks read a few facts of every conversation in the
/// fleet, and through the protocol `entry` hands back a copy of the whole conversation, every
/// field of it; the facts a walk reads row by row are asked for one at a time instead.
public protocol HomeRow: Sendable, Equatable {
    var entry: SessionEntry { get }
    var state: SessionRowState { get }
    var unread: Bool { get }
    var pinned: Bool { get }
    var saved: Bool { get }
    var profileID: String { get }
    var backendType: AgentType { get }
    var updatedAt: Date { get }
    var modelRun: ChatListVocabulary.ModelRun? { get }
}

extension HomeRow {
    public var modelRun: ChatListVocabulary.ModelRun? { .recorded(entry.session) }

    public var project: String? { entry.session.projectLabel }

    /// A pull request the chat opened is still open, which files it under IN REVIEW once it is
    /// neither waiting, working nor pinned.
    public var inReview: Bool { entry.session.openPullRequest != nil }
}

/// One conversation as Home needs it before it is drawn.
public struct HomeRowSeed: HomeRow, Equatable, Sendable {
    public let entry: SessionEntry
    public let state: SessionRowState
    public let unread: Bool
    public let pinned: Bool
    public let saved: Bool
    /// What this device is watching first-hand, kept so the row can be worded from the seed
    /// without asking again.
    public let presence: SessionPresence

    public init(
        entry: SessionEntry, unreachable: Bool, unread: Bool, saved: Bool = false,
        pinned: Bool = false, presence: SessionPresence = .unobserved
    ) {
        self.entry = entry
        self.unread = unread
        self.saved = saved
        self.pinned = pinned
        self.presence = presence
        self.state = SessionRowModel.resolvedState(
            entry: entry, unreachable: unreachable, presence: presence)
    }

    public var profileID: String { entry.profileID }
    public var backendType: AgentType { entry.backendType }
    public var updatedAt: Date { entry.session.updatedAt }
}

/// The sections the chat list is grouped into, in the order the phone's board uses.
public enum SessionSection: String, CaseIterable, Sendable {
    case needsYou
    case working
    /// Ended to free memory, and goes on by itself.
    case pending
    case pinned
    /// A pull request the chat opened is still open on GitHub.
    case review
    case saved
    case recent

    public var title: String {
        switch self {
        case .needsYou: return Localized.text("NEEDS YOU")
        case .working: return Localized.text("WORKING")
        case .pending: return Localized.text("PENDING")
        case .pinned: return Localized.text("PINNED")
        case .review: return Localized.text("IN REVIEW")
        case .saved: return Localized.text("SAVED")
        case .recent: return Localized.text("RECENT")
        }
    }
}

extension SessionRowModel: HomeRow {
    public var profileID: String { entry.profileID }
    public var backendType: AgentType { entry.backendType }
    public var updatedAt: Date { entry.session.updatedAt }
}

extension SessionRowModel {
    /// The row Home actually draws, from the seed it decided to draw. The seed already resolved
    /// the state, so only the words are left — and only for the rows on screen.
    public init(seed: HomeRowSeed, observedAt: Date? = nil, now: Date = Date()) {
        self.init(
            entry: seed.entry, unreachable: seed.state == .offline, unread: seed.unread,
            saved: seed.saved, pinned: seed.pinned, presence: seed.presence,
            observedAt: observedAt, now: now)
    }
}

/// Splits a flat listing into the sections the sidebar draws, dropping empty ones so the list
/// never shows a heading with nothing under it.
///
/// What is waiting on the person leads, because a decision must never sit below the fold; what is
/// merely busy comes next, then what waits for its machine to have room and goes on by itself, the
/// one that has waited longest first; and only then what the person set aside — their pins, in the order the
/// pins were made, then their bookmarks. A pinned conversation that is working or waiting is
/// listed once, where it is working or waiting, and wears its pin there: the section a row is in
/// answers what it is doing now, and a pin is a fact about the row rather than a place for it.
///
/// Membership is decided on `(profileID, sessionID)` rather than the bare session id, because the
/// same id on two servers is two different chats: keying on the id alone let one machine's live
/// conversation swallow another machine's row out of every section below it.
///
/// WORKING is ordered by when each conversation began, newest first, and never by recency of
/// activity: a working chat's `updatedAt` is a clock rather than an identity — it moves every time
/// a token lands — so ordering the section on it made two working chats trade places several times
/// a second under a reader trying to click one. The section a row is *in* already says it is
/// working; where it sits in that section must be a fact that holds still for as long as it is
/// there, and the moment it started is the one fact about a live turn that cannot change.
/// NEEDS YOU is ordered the other way, longest-waiting first, because the oldest question is the
/// one somebody has been kept from the longest.
public func groupIntoSections<Row: HomeRow>(_ rows: [Row]) -> [(SessionSection, [Row])] {
    var needs: [Row] = []
    var working: [Row] = []
    var pending: [Row] = []
    var pinned: [Row] = []
    var review: [Row] = []
    var saved: [Row] = []
    var recent: [Row] = []
    recent.reserveCapacity(rows.count)
    for row in rows {
        if row.state.needsYou {
            needs.append(row)
        } else if row.state.isInFlight {
            working.append(row)
        } else if row.state.isPending {
            pending.append(row)
        } else if row.pinned {
            pinned.append(row)
        } else if row.inReview {
            review.append(row)
        } else if row.saved {
            saved.append(row)
        } else {
            recent.append(row)
        }
    }
    func key(_ row: Row) -> String {
        SessionPinStore.key(row.entry.profileID, row.entry.session.id)
    }
    if needs.count > 1 {
        needs.sort {
            $0.entry.session.updatedAt == $1.entry.session.updatedAt
                ? key($0) < key($1) : $0.entry.session.updatedAt < $1.entry.session.updatedAt
        }
    }
    if working.count > 1 {
        working.sort {
            $0.entry.session.createdAt == $1.entry.session.createdAt
                ? key($0) < key($1) : $0.entry.session.createdAt > $1.entry.session.createdAt
        }
    }
    sortPending(&pending)
    if pinned.count > 1 {
        let ranks = SessionPinStore.ranks()
        pinned.sort {
            guard let a = ranks[key($0)], let b = ranks[key($1)] else { return false }
            return a < b
        }
    }
    return [
        (.needsYou, needs), (.working, working), (.pending, pending), (.pinned, pinned), (.review, review),
        (.saved, saved), (.recent, recent),
    ].filter { !$0.1.isEmpty }
}

/// The chat that has waited longest first, which is the one its server goes on with first.
func sortPending<Row: HomeRow>(_ rows: inout [Row]) {
    guard rows.count > 1 else { return }
    func order(_ row: Row) -> (Date, String) {
        (row.entry.session.pending?.since ?? row.updatedAt, SessionPinStore.key(row.entry.profileID, row.entry.session.id))
    }
    rows.sort { order($0) < order($1) }
}
