import CodingAgentKit
import Foundation

/// Everything a page is counted from, as the servers answered.
public struct JournalEvidence: Sendable {
    /// A chat and the machine it is on.
    public struct Chat: Sendable {
        public let profileID: String
        public let machine: String
        public let session: AgentSession

        public init(profileID: String, machine: String, session: AgentSession) {
            self.profileID = profileID
            self.machine = machine
            self.session = session
        }
    }

    public var commits: [ShippedSearch.Entry]
    public var chats: [Chat]
    public var missing: [String]
    public var isShort: Bool
    /// Whether any machine answered at all.
    public var answered: Bool

    public init(
        commits: [ShippedSearch.Entry] = [], chats: [Chat] = [], missing: [String] = [],
        isShort: Bool = false, answered: Bool = true
    ) {
        self.commits = commits
        self.chats = chats
        self.missing = missing
        self.isShort = isShort
        self.answered = answered
    }
}

/// Counts a page out of what the servers answered. Nothing here asks anybody anything, so the same
/// answers always make the same page.
public enum JournalGather {
    public static func page(
        _ span: JournalSpan, from evidence: JournalEvidence, now: Date = Date(),
        calendar: Calendar = .journal
    ) -> JournalPage {
        let interval = span.interval(calendar: calendar)
        let holds = { (date: Date) in date >= interval.start && date < interval.end }
        let commits = evidence.commits.filter { holds($0.commit.at) }
        let chats = Dictionary(
            evidence.chats.map { (key($0.profileID, $0.session.id), $0) }, uniquingKeysWith: { first, _ in first })
        let isLive = interval.contains(now) && now < interval.end

        let pieces = Dictionary(grouping: commits) { key($0.profileID, $0.commit.sessionID) }
            .map { id, entries in piece(entries, chat: chats[id], isLive: isLive) }
        var chapters: [String: [JournalPage.Piece]] = [:]
        for piece in pieces { chapters[piece.project ?? "", default: []].append(piece) }
        let perProject = Dictionary(grouping: commits, by: \.commit.project).mapValues(\.count)
        let made = Set(pieces.map(\.id))
        let talks = evidence.chats
            .filter { chat in
                let session = chat.session
                guard session.parentID == nil, !made.contains(key(chat.profileID, session.id)) else { return false }
                return holds(session.updatedAt) || holds(session.createdAt)
            }
            .map { talk($0, in: interval, isLive: isLive) }
            .sorted { $0.last > $1.last }

        var page = JournalPage(
            span: span,
            chapters: perProject.map { name, count in
                JournalPage.Chapter(
                    name: name, changes: count,
                    pieces: (chapters[name] ?? []).sorted { JournalPage.outranks($0, $1) })
            }
            .sorted { $0.changes != $1.changes ? $0.changes > $1.changes : $0.name < $1.name },
            talks: talks,
            hours: hours(commits, over: interval, count: span.dayCount * 24),
            days: span.isWeek ? days(span, commits, talks: talks, now: now, calendar: calendar) : [],
            files: Set(commits.flatMap { entry in entry.commit.paths.map { entry.commit.root + "/" + $0 } }).count,
            lived: isLive ? now.timeIntervalSince(interval.start) / max(interval.duration, 1) : nil,
            missing: evidence.missing, isShort: evidence.isShort)
        if page.isQuiet { page.lastMoved = lastMoved(before: interval.start, evidence, calendar: calendar) }
        return page
    }

    /// The day of the last thing that happened before a quiet span, which is where to look instead.
    private static func lastMoved(before start: Date, _ evidence: JournalEvidence, calendar: Calendar) -> ChatDay? {
        let made = evidence.commits.map(\.commit.at)
        let said = evidence.chats.filter { $0.session.parentID == nil }.map(\.session.updatedAt)
        return (made + said).filter { $0 < start }.max().map { ChatDay($0, calendar: calendar) }
    }

    static func key(_ profileID: String, _ sessionID: String) -> String { profileID + "/" + sessionID }

    private static func piece(
        _ entries: [ShippedSearch.Entry], chat: JournalEvidence.Chat?, isLive: Bool
    ) -> JournalPage.Piece {
        let ordered = entries.sorted { ($0.commit.at, $0.commit.hash) < ($1.commit.at, $1.commit.hash) }
        let newest = ordered[ordered.count - 1]
        let counts = Dictionary(grouping: ordered, by: \.commit.project).mapValues(\.count)
        let projects = counts.sorted { $0.value != $1.value ? $0.value > $1.value : $0.key < $1.key }.map(\.key)
        return JournalPage.Piece(
            profileID: newest.profileID, sessionID: newest.commit.sessionID, machine: newest.profileName,
            title: title(chat?.session.title ?? newest.commit.title), project: projects.first,
            alsoIn: Array(projects.dropFirst()),
            changes: ordered.map {
                JournalPage.Change(
                    hash: $0.commit.hash, subject: $0.commit.subject, at: $0.commit.at,
                    project: $0.commit.project, pushed: $0.commit.pushed, release: $0.commit.release)
            },
            files: ordered.reduce(0) { $0 + $1.commit.files },
            first: ordered[0].commit.at, last: newest.commit.at, model: chat?.session.model,
            agent: chat?.session.agentName ?? chat?.session.agentID,
            standing: standing(chat?.session, isLive: isLive))
    }

    private static func talk(
        _ chat: JournalEvidence.Chat, in interval: DateInterval, isLive: Bool
    ) -> JournalPage.Piece {
        let session = chat.session
        return JournalPage.Piece(
            profileID: chat.profileID, sessionID: session.id, machine: chat.machine,
            title: title(session.title), project: nil,
            first: max(session.createdAt, interval.start), last: min(session.updatedAt, interval.end),
            model: session.model, agent: session.agentName ?? session.agentID,
            standing: standing(session, isLive: isLive), answer: session.lastWords)
    }

    /// What a chat is doing now belongs on the page of today and this week, and on no other.
    private static func standing(_ session: AgentSession?, isLive: Bool) -> JournalPage.Standing {
        guard isLive, let session else { return .done }
        if let asks = session.asks { return .waiting(asks.text) }
        return session.isActive == true ? .working : .done
    }

    /// The title as every list writes it, or the words for a chat nobody has named.
    static func title(_ raw: String) -> String {
        let plain = SessionTitle.plain(raw).trimmingCharacters(in: .whitespacesAndNewlines)
        return plain.isEmpty || AgentSession.isPlaceholderTitle(plain) ? JournalWords.untitled : plain
    }

    private static func hours(
        _ commits: [ShippedSearch.Entry], over interval: DateInterval, count: Int
    ) -> [JournalPage.Hour] {
        var hours = [JournalPage.Hour](repeating: .init(), count: count)
        let length = interval.duration / Double(count)
        for entry in commits {
            let index = min(max(Int(entry.commit.at.timeIntervalSince(interval.start) / length), 0), count - 1)
            hours[index].changes += 1
            if !hours[index].projects.contains(entry.commit.project) {
                hours[index].projects.append(entry.commit.project)
            }
        }
        return hours
    }

    private static func days(
        _ span: JournalSpan, _ commits: [ShippedSearch.Entry], talks: [JournalPage.Piece], now: Date,
        calendar: Calendar
    ) -> [JournalPage.Day] {
        let made = Dictionary(grouping: commits) { ChatDay($0.commit.at, calendar: calendar) }
        let said = Dictionary(grouping: talks) { ChatDay($0.last, calendar: calendar) }
        let today = ChatDay(now, calendar: calendar)
        return span.days(calendar: calendar).map { day in
            let byChat = Dictionary(grouping: made[day] ?? []) { key($0.profileID, $0.commit.sessionID) }
            let lead = byChat.max { ($0.value.count, $1.key) < ($1.value.count, $0.key) }?.value.first
            return JournalPage.Day(
                day: day, changes: made[day]?.count ?? 0, chats: byChat.count + (said[day]?.count ?? 0),
                lead: (lead?.commit.title).map(title) ?? said[day]?.first?.title, isAhead: day > today)
        }
    }

    /// The page with what the servers' ledgers say of its turns: every hour's, where they can say,
    /// and the figures. A server in another zone counts by its own clock, so an hour that has not
    /// come yet here stays empty.
    public static func page(_ page: JournalPage, with tally: JournalTally) -> JournalPage {
        var page = page
        page.figures = tally.figures
        if let turns = tally.hours, turns.count == page.hours.count {
            let begun = Double(turns.count) * (page.lived ?? 1)
            for index in page.hours.indices where Double(index) < begun { page.hours[index].turns = turns[index] }
        }
        return page
    }
}
