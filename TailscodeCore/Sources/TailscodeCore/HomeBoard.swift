import CodingAgentKit
import Foundation

/// The sentence at the head of Home, and the line under it.
///
/// Home is a status board, so the first thing it owes anybody is what the whole of it adds up to,
/// in words that can be read from arm's length: who is waiting on you, who is working, or that
/// nothing is. It is derived from the same rows the bands below are drawn from, never from a
/// second count, so the sentence and the list cannot disagree about the same second.
public struct HomeStatus: Equatable, Sendable {
    public let sentence: String
    public let detail: String
    /// The tone the sentence's lead light wears: attention while somebody is waiting, live while
    /// work is going on, quiet when nothing is. It follows the activity vocabulary, so the light
    /// breathes, knocks or holds still exactly as every other badge does.
    public let tone: ActivityTone
    /// The one thing the account's quotas have to say, present only when a window is on course to
    /// run out before it resets (`RangeHome.line`). It is its own line because it is a different
    /// kind of news from the board's: not what the machines are doing but what they will be able
    /// to keep doing.
    public let range: String?

    public init(sentence: String, detail: String, tone: ActivityTone, range: String? = nil) {
        self.sentence = sentence
        self.detail = detail
        self.tone = tone
        self.range = range
    }

    /// The calendar day `now` falls in, worked out once: asking the calendar whether each of a
    /// fleet's conversations was on the same day cost a time-zone lookup per row, which on an
    /// iPhone XS with fourteen hundred conversations was 35 ms of every listing refresh.
    static func day(of now: Date, calendar: Calendar) -> (start: Date, end: Date, holds: (Date) -> Bool) {
        guard let interval = calendar.dateInterval(of: .day, for: now) else {
            return (now, now, { calendar.isDate($0, inSameDayAs: now) })
        }
        let start = interval.start
        let end = interval.end
        return (start, end, { $0 >= start && $0 < end })
    }

    /// The whole reading in one breath, for a screen reader that cannot see the light.
    public var spoken: String {
        let head = detail.isEmpty ? sentence : "\(sentence). \(detail)"
        guard let range else { return head }
        return "\(head). \(range)"
    }

    /// - Parameter rows: every conversation Home can see, archived ones already left out.
    /// - Parameter offline: the names of servers that did not answer the last listing; a machine
    ///   that is down is a fact about the whole board, not about one of its rows.
    public static func reading<Row: HomeRow>(
        rows: [Row], offline: [String] = [], range: String? = nil, now: Date = Date(),
        calendar: Calendar = .current
    ) -> HomeStatus {
        var waiting = 0
        var working = 0
        var pending = 0
        var finishedToday = 0
        var failedToday = 0
        var lastSettled: Date?
        let today = Self.day(of: now, calendar: calendar)
        for row in rows {
            let state = row.state
            if state.needsYou {
                waiting += 1
            } else if state.isInFlight {
                working += 1
            } else if state.isPending {
                pending += 1
            }
            guard !state.isInFlight, !state.isPending else { continue }
            let updated = row.updatedAt
            if lastSettled == nil || updated > lastSettled! { lastSettled = updated }
            guard today.holds(updated) else { continue }
            if state == .idle {
                finishedToday += 1
            } else if state == .failed {
                failedToday += 1
            }
        }

        let sentence: String
        let tone: ActivityTone
        var parts: [String] = []
        if waiting > 0 {
            sentence =
                waiting == 1
                ? Localized.text("1 needs you") : Localized.text("%d need you", waiting)
            tone = .attention
            if working > 0 { parts.append(Localized.text("%d working", working)) }
        } else if working > 0 {
            sentence = Localized.text("%d working", working)
            tone = .live
            parts.append(Localized.text("Nothing needs you"))
        } else if pending > 0 {
            sentence = Localized.text("%d pending", pending)
            tone = .quiet
            parts.append(Localized.text("Goes on once there is memory"))
        } else if rows.isEmpty {
            sentence = Localized.text("No chats yet")
            tone = .quiet
            parts.append(Localized.text("Start one below."))
        } else {
            sentence = Localized.text("All quiet")
            tone = .quiet
            parts.append(Localized.text("Nothing running"))
            if let last = lastSettled {
                parts.append(
                    Localized.text(
                        "last finished %@ ago", Elapsed.age(of: last, asOf: now)))
            }
        }
        if pending > 0, waiting > 0 || working > 0 { parts.append(Localized.text("%d pending", pending)) }
        if finishedToday > 0, waiting > 0 || working > 0 {
            parts.append(Localized.text("%d finished today", finishedToday))
        }
        if failedToday > 0 { parts.append(Localized.text("%d failed today", failedToday)) }
        switch offline.count {
        case 0: break
        case 1: parts.append(Localized.text("%@ is offline", offline[0]))
        default: parts.append(Localized.text("%d servers offline", offline.count))
        }
        return HomeStatus(
            sentence: sentence, detail: parts.joined(separator: " · "), tone: tone, range: range)
    }
}

/// How many rows each band of Home may carry before it says "See all". A band that grew without
/// limit would push the one below it off the screen, which is the opposite of a board: what is
/// waiting is never capped, because a decision must not be hidden, and everything the person set
/// aside is held to what fits beside the rest.
public struct HomeBandLimits: Equatable, Sendable {
    /// Nil holds every member: a chat that is working or pinned is in no other band, so a cap on
    /// either would take it off Home altogether.
    public let working: Int?
    public let pinned: Int?
    public let saved: Int
    public let recent: Int

    public init(working: Int?, pinned: Int?, saved: Int, recent: Int) {
        self.working = working
        self.pinned = pinned
        self.saved = saved
        self.recent = recent
    }

    /// The phone's Home, which is the only place a person looks at all of it, so every chat is on
    /// it: what is working and what is pinned in full, the saved ones past the first few under
    /// RECENT, and RECENT a page at a time as it scrolls into view.
    public static let phone = HomeBandLimits(working: nil, pinned: nil, saved: 3, recent: 6)

    /// Home beside a chat list, which already holds every recent conversation in its own column.
    public static let column = HomeBandLimits(working: 10, pinned: 3, saved: 3, recent: 0)

    /// These limits with RECENT opened as far as the person has asked. A board that holds no
    /// recent chats at all, beside a list that does, has nothing to open.
    public func reaching(_ reach: HomeReach) -> HomeBandLimits {
        guard recent > 0 else { return self }
        return HomeBandLimits(
            working: working, pinned: pinned, saved: saved, recent: recent + reach.extra)
    }

    /// Nil is no limit.
    public func limit(for section: SessionSection) -> Int? {
        switch section {
        case .needsYou: return nil
        case .working: return working
        case .pending: return nil
        case .pinned: return pinned
        case .review: return nil
        case .saved: return saved
        case .recent: return recent
        }
    }
}

/// How far RECENT has been opened past its limit. Every chat is on Home: the band's foot adds a
/// page under the rows already there as it scrolls into view, or when it is pressed, and once
/// nothing is left it offers the way back to the board's own height. It lasts as long as the
/// screen does and is never saved, so the board opens at a glance's length and costs a page of
/// rows for every page a person has scrolled past.
public struct HomeReach: Equatable, Sendable {
    public static let step = 20

    public private(set) var extra = 0

    public init() {}

    public enum Foot: Hashable, Sendable {
        case more(hidden: Int)
        case fewer

        public var title: String {
            switch self {
            case .more: return Localized.text("Show more")
            case .fewer: return Localized.text("Show fewer")
            }
        }

        public var detail: String? {
            switch self {
            case .more(let hidden): return Localized.text("%lld chats", hidden)
            case .fewer: return nil
            }
        }
    }

    /// What the band's foot offers while `hidden` chats are still below it: nothing when the band
    /// was never longer than its limit.
    public func foot(hidden: Int) -> Foot? {
        if hidden > 0 { return .more(hidden: hidden) }
        return extra > 0 ? .fewer : nil
    }

    public mutating func press(_ foot: Foot) {
        switch foot {
        case .more: extra += Self.step
        case .fewer: extra = 0
        }
    }

    /// Reaches on because a hand is scrolling towards the foot. Every arrival has the list lay the
    /// whole band out again, so the deeper somebody is the more comes at once: a page at first, then
    /// as much as has come already, up to four pages.
    public mutating func reachOn() {
        extra += min(max(Self.step, extra), 4 * Self.step)
    }
}

/// Which of Home's bands the person has shut. A shut band keeps its heading, with what it holds
/// said beside it, and draws no rows; it stays shut until it is opened. What is waiting on the
/// person is never shut, because a decision must not be hidden.
public enum HomeFolds {
    nonisolated(unsafe) private static let defaults = UserDefaults.standard
    static let storageKey = "tailscode.home.folds"

    public static func canFold(_ section: SessionSection) -> Bool { section != .needsYou }

    public static func shut() -> Set<SessionSection> {
        Set((defaults.stringArray(forKey: storageKey) ?? []).compactMap(SessionSection.init(rawValue:)))
            .filter(canFold)
    }

    /// Shuts an open band or opens a shut one, and says whether it is now shut.
    @discardableResult
    public static func toggle(_ section: SessionSection) -> Bool {
        guard canFold(section) else { return false }
        var folds = shut()
        let shuts = folds.insert(section).inserted
        if !shuts { folds.remove(section) }
        defaults.set(folds.map(\.rawValue).sorted(), forKey: storageKey)
        return shuts
    }
}

/// Home's bands and the sentence over them, decided once and shared by every client that draws a
/// board.
public struct HomeBoard: Equatable, Sendable {
    /// One band of the board, whatever it is holding: full rows for a screen that draws them, seeds
    /// for a screen that is still deciding which ones to.
    public struct Band<Row: HomeRow>: Equatable, Sendable {
        public let section: SessionSection
        public let rows: [Row]
        /// How many more the band holds than it shows, so the foot can say "See all 48 chats".
        public let hidden: Int
        /// How many of the band's chats are unread, the hidden ones counted, so a heading can say
        /// there is news below its last row.
        public let fresh: Int

        public init(section: SessionSection, rows: [Row], hidden: Int, fresh: Int = 0) {
            self.section = section
            self.rows = rows
            self.hidden = hidden
            self.fresh = fresh
        }

        public var total: Int { rows.count + hidden }
    }

    public typealias DrawnBand = Band<SessionRowModel>

    public let status: HomeStatus
    public let bands: [DrawnBand]

    public init(status: HomeStatus, bands: [DrawnBand]) {
        self.status = status
        self.bands = bands
    }

    public static func make(
        rows: [SessionRowModel], limits: HomeBandLimits = .phone, offline: [String] = [],
        now: Date = Date(), calendar: Calendar = .current
    ) -> HomeBoard {
        HomeBoard(
            status: HomeStatus.reading(rows: rows, offline: offline, now: now, calendar: calendar),
            bands: bands(rows: rows, limits: limits))
    }

    /// The bands a board draws, found in one walk of the fleet that copies only what the bands
    /// will show: a band's heading needs counts, not a second array of two thousand rows. A recent
    /// conversation arrives in the listing's own order (newest first), so the recent band takes the
    /// first few it meets while still counting the rest; only the four bands that re-order what
    /// they hold (waiting, working, pending, pinned) keep every member to sort.
    ///
    /// - Parameter peers: the peer chats behind the rows, which can lift their lead into the band
    ///   their own state asks for (``HomePeers/lift(_:)``).
    public static func bands<Row: HomeRow>(
        rows: [Row], limits: HomeBandLimits = .phone, peers: HomePeers<Row>? = nil
    ) -> [Band<Row>] {
        var needs: [Row] = []
        var working: [Row] = []
        var pending: [Row] = []
        var pinned: [Row] = []
        var review: [Row] = []
        var saved: [Row] = []
        var recent: [Row] = []
        var fresh: [SessionSection: Int] = [:]
        var totals: [SessionSection: Int] = [:]
        let savedLimit = limits.limit(for: .saved) ?? 0
        let recentLimit = limits.limit(for: .recent) ?? 0
        for row in rows {
            let section: SessionSection
            let lift = peers?.lift(row.entry)
            if row.state.needsYou || lift == .needsYou {
                section = .needsYou
                needs.append(row)
            } else if row.state.isInFlight || lift == .working {
                section = .working
                working.append(row)
            } else if row.state.isPending {
                section = .pending
                pending.append(row)
            } else if row.pinned {
                section = .pinned
                pinned.append(row)
            } else if row.inReview {
                section = .review
                review.append(row)
            } else if row.saved {
                section = .saved
                if saved.count < savedLimit { saved.append(row) }
            } else {
                section = .recent
                if recent.count < recentLimit { recent.append(row) }
            }
            totals[section, default: 0] += 1
            if row.unread { fresh[section, default: 0] += 1 }
        }
        func key(_ row: Row) -> String {
            SessionPinStore.key(row.entry.profileID, row.entry.session.id)
        }
        if needs.count > 1 {
            needs.sort {
                $0.entry.session.updatedAt == $1.entry.session.updatedAt
                    ? key($0) < key($1)
                    : $0.entry.session.updatedAt < $1.entry.session.updatedAt
            }
        }
        if working.count > 1 {
            working.sort {
                $0.entry.session.createdAt == $1.entry.session.createdAt
                    ? key($0) < key($1)
                    : $0.entry.session.createdAt > $1.entry.session.createdAt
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
        var bands: [Band<Row>] = []
        func add(_ section: SessionSection, _ members: [Row]) {
            guard !members.isEmpty else { return }
            guard let limit = limits.limit(for: section) else {
                bands.append(
                    Band(
                        section: section, rows: members, hidden: 0,
                        fresh: fresh[section] ?? 0))
                return
            }
            guard limit > 0 else { return }
            let shown = members.count > limit ? Array(members.prefix(limit)) : members
            bands.append(
                Band(
                    section: section, rows: shown,
                    hidden: max(0, (totals[section] ?? shown.count) - shown.count),
                    fresh: fresh[section] ?? 0))
        }
        add(.needsYou, needs)
        add(.working, working)
        add(.pending, pending)
        add(.pinned, pinned)
        add(.review, review)
        add(.saved, saved)
        add(.recent, recent)
        return bands
    }

    public var rows: [SessionRowModel] { bands.flatMap(\.rows) }
}

/// What a waiting turn is asking, in the words a person decides on.
///
/// The row of a conversation that stopped to ask is the one place a person might act without
/// opening the chat, and acting on "needs you" alone is acting blind. Only a conversation this
/// device is streaming has the call in hand; for any other the row says the plain thing and the
/// chat itself has the whole of it. A permission is a command or a file and wears the machine's
/// face; a question is the agent's own words and does not.
public struct ApprovalAsk: Equatable, Sendable {
    public let lead: String
    public let object: String?

    public init(lead: String, object: String? = nil) {
        self.lead = lead
        self.object = object
    }

    /// `whole` keeps a command's every line, for the one place a person decides on it; a row's
    /// news line wants only the first.
    public static func reading(in state: ConversationState, whole: Bool = false) -> ApprovalAsk? {
        if let question = state.pendingQuestions.first?.questions.first?.question,
            !question.isEmpty
        {
            return ApprovalAsk(lead: question)
        }
        guard !state.pendingPermissions.isEmpty, let call = waiting(in: state) else { return nil }
        if !call.name.lowercased().hasPrefix("mcp__") {
            let summary = call.summary
            switch summary.kind {
            case .shell:
                if let command = summary.command ?? summary.title, !command.isEmpty {
                    return ApprovalAsk(lead: Localized.text("Wants to run"), object: whole ? command : firstLine(command))
                }
            case .fileEdit, .fileWrite:
                if let path = summary.title ?? summary.filePath, !path.isEmpty {
                    return ApprovalAsk(lead: Localized.text("Wants to edit"), object: path)
                }
            default:
                break
            }
        }
        return ApprovalAsk(lead: Localized.text("Wants to use"), object: call.name)
    }

    /// The call the first permission is about. A permission names no call, only its tool and, from a
    /// server that says it, the very command or file; without that it is the one of its tool that has
    /// not begun, for one that runs has been allowed already.
    static func waiting(in state: ConversationState) -> ToolCall? {
        let calls = LiveActivityReading.turnCalls(in: state)
        let open = calls.filter { $0.status == .pending || $0.status == .running }
        let request = state.pendingPermissions.first, tool = request?.toolName?.lowercased()
        let named = open.filter { $0.name.lowercased() == tool }
        let likely = named.isEmpty ? open : named
        if likely.count > 1, let title = request?.title, let told = likely.first(where: { matches(title, $0) }) { return told }
        return likely.first { $0.status == .pending } ?? likely.first ?? calls.first
    }

    /// Whether `title`, which a server cuts at some length, is what `call` runs or touches.
    private static func matches(_ title: String, _ call: ToolCall) -> Bool {
        guard !title.isEmpty else { return false }
        let summary = call.summary
        return [summary.command, summary.filePath, summary.title].contains { $0 == title || (title.count >= 1000 && $0?.hasPrefix(title) == true) }
    }

    private static func firstLine(_ text: String) -> String {
        text.split(separator: "\n", maxSplits: 1, omittingEmptySubsequences: true)
            .first.map(String.init) ?? text
    }
}

/// The line under a row's title, which says only what is news.
///
/// A chat that is waiting, working, failed or unread has something to say, and a settled one that
/// has been read does not: no line at all is how a row says "nothing happened", and writing "idle"
/// there would spend a line of every row on the one thing nobody asked. `lead` is words; `object`
/// is the command or path the lead is about and is set in the machine's face.
public struct ChatRowNews: Hashable, Sendable {
    /// What kind of news the line is, which is what a client colours it by: a row says a failure
    /// in the failure tone and quotes an answer in the reader's own ink, and neither is decided by
    /// reading the words back.
    public enum Voice: Hashable, Sendable {
        /// The turn is waiting on the person.
        case asking
        /// Work is under way: a step, a task, a command carried between turns.
        case working
        /// The last turn failed.
        case failed
        /// The machine stopped answering.
        case away
        /// What the agent said when it finished, in its own words.
        case said
    }

    /// Both are one line whatever they were made from: how many lines a row may take is the row's to
    /// say, and GTK counts that limit anew after every line break.
    public let lead: String
    public let object: String?
    public let voice: Voice

    public init(lead: String, object: String? = nil, voice: Voice) {
        self.lead = AgentPlain.oneLine(lead)
        self.object = object.map(AgentPlain.oneLine)
        self.voice = voice
    }

    public var spoken: String {
        object.map { "\(lead) \($0)" } ?? lead
    }

    /// - Parameter ask: what the turn is waiting to do, when this device has the call in hand.
    /// - Parameter missed: why the person was told about this chat while they were away, which is
    ///   what an unread row has to say about itself.
    public static func reading(
        for row: SessionRowModel, ask: ApprovalAsk? = nil, missed: MissedActivity.Reason? = nil
    ) -> ChatRowNews? {
        switch row.state {
        case .awaitingApproval:
            if let ask { return ChatRowNews(lead: ask.lead, object: ask.object, voice: .asking) }
            return ChatRowNews(
                lead: row.entry.session.openQuestion?.text ?? ActivityKind.needsApproval.spoken,
                voice: .asking)
        case .stalled(let tasks):
            return ChatRowNews(
                lead: ActivityKind.stalled(tasks: tasks).title, object: row.snippet, voice: .asking)
        case .live:
            return ChatRowNews(lead: row.snippet ?? Localized.text("Working"), voice: .working)
        case .background(let tasks):
            if let snippet = row.snippet { return ChatRowNews(lead: snippet, voice: .working) }
            return ChatRowNews(lead: ActivityKind.inBackground(tasks: tasks).title, voice: .working)
        case .failed:
            return ChatRowNews(lead: Localized.text("Last turn failed"), voice: .failed)
        case .pending(let picksUp):
            return ChatRowNews(
                lead: PendingReading.line(row.entry.session.pending), voice: picksUp ? .working : .asking)
        case .offline:
            guard let heard = row.lastHeard else {
                return ChatRowNews(lead: ActivityKind.offline.spoken, voice: .away)
            }
            return ChatRowNews(lead: Localized.text("Last heard %@ ago", heard), voice: .away)
        case .idle:
            guard row.unread else { return nil }
            switch missed {
            case .turnFailed?:
                return ChatRowNews(lead: Localized.text("Last turn failed"), voice: .failed)
            case .needsAnswer?:
                return ChatRowNews(lead: Localized.text("Asked you a question"), voice: .asking)
            case .needsApproval?:
                return ChatRowNews(lead: ActivityKind.needsApproval.spoken, voice: .asking)
            case .turnEnded?, nil:
                return row.lastWords.map { ChatRowNews(lead: $0, voice: .said) }
            }
        }
    }
}
