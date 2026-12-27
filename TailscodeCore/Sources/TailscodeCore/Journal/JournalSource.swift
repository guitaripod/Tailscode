import CodingAgentKit
import Foundation

/// What the servers' own ledgers say of a span: the turns of every hour of a day, and the figures.
public struct JournalTally: Sendable, Equatable {
    /// Nil for a week: a ledger keeps its hours by the hour of the day, not by the day.
    public var hours: [Int]?
    public var figures: JournalPage.Figures

    public init(hours: [Int]?, figures: JournalPage.Figures) {
        self.hours = hours
        self.figures = figures
    }
}

/// Asks the servers for what a page is made of. Every server is asked at once, one that does not
/// answer in time is named on the page, and none of it is asked again while it is fresh.
public enum JournalSource {
    /// The most changes a server answers with.
    static let limit = 3_000
    static let deadline: Double = 12
    /// Past this many days a ledger's answer takes longer than the figures are worth.
    static let ledgerReach = 35

    public static func evidence(
        _ span: JournalSpan, sources: [ShippedSearch.Source], desk: ShippedDesk = .shared,
        calendar: Calendar = .journal
    ) async -> JournalEvidence {
        async let made = commits(span, sources: sources, desk: desk, calendar: calendar)
        async let listed = chats(sources)
        let (index, isShort) = await made
        let (chats, silent) = await listed
        let failed = Set(index.outcomes.filter { $0.coverage == .failed }.map(\.name)).union(silent)
        return JournalEvidence(
            commits: index.entries, chats: chats, missing: failed.sorted(), isShort: isShort,
            answered: silent.count < sources.count || index.answers)
    }

    /// The commits the app already holds when they reach back far enough, or the servers' own
    /// answer from the span's first moment.
    private static func commits(
        _ span: JournalSpan, sources: [ShippedSearch.Source], desk: ShippedDesk, calendar: Calendar
    ) async -> (index: ShippedSearch.Index, isShort: Bool) {
        let start = span.interval(calendar: calendar).start
        let held = await desk.index(sources: sources)
        if reaches(held, start, limit: ShippedSearch.defaultLimit) { return (held, false) }
        let servers = Set(sources.map(\.profileID))
        if let kept = tail.reaching(start, of: servers) {
            return (joined(held, kept.index), kept.isShort)
        }
        let asked = await ShippedSearch.load(
            sources: sources, since: start.addingTimeInterval(-1), limit: limit, deadline: deadline)
        let isShort = !reaches(asked, start, limit: limit)
        tail.keep(asked, from: start, of: servers, isShort: isShort)
        return (asked, isShort)
    }

    /// The older changes of the last long answer, so that a week looked at again asks the servers
    /// for what is new and not for a few thousand changes it has already read.
    private static let tail = JournalTail()

    /// What the app just read, and behind it what it read a while ago.
    static func joined(_ held: ShippedSearch.Index, _ older: ShippedSearch.Index) -> ShippedSearch.Index {
        let known = Set(held.entries.map(\.commit.hash))
        return ShippedSearch.Index(
            entries: ShippedSearch.merged(held.entries + older.entries.filter { !known.contains($0.commit.hash) }),
            outcomes: held.outcomes)
    }

    /// Whether every server's answer goes back past `start`, or is all it has.
    static func reaches(_ index: ShippedSearch.Index, _ start: Date, limit: Int) -> Bool {
        Dictionary(grouping: index.entries, by: \.profileID).allSatisfy { _, entries in
            entries.count < limit || (entries.map(\.commit.at).min() ?? start) <= start
        }
    }

    private static func chats(
        _ sources: [ShippedSearch.Source]
    ) async -> (chats: [JournalEvidence.Chat], silent: [String]) {
        await withTaskGroup(of: (ShippedSearch.Source, [AgentSession]?).self) { group in
            for source in sources {
                group.addTask {
                    (source, await within(deadline) { try? await source.backend.listSessions() })
                }
            }
            var chats: [JournalEvidence.Chat] = []
            var silent: [String] = []
            for await (source, sessions) in group {
                guard let sessions else {
                    silent.append(source.name)
                    continue
                }
                chats += sessions.map {
                    JournalEvidence.Chat(profileID: source.profileID, machine: source.name, session: $0)
                }
            }
            return (chats, silent)
        }
    }

    /// The turns, the tools and the estimate of a span. A ledger answers for so many days up to
    /// today, so one day's hours are what the longer answer has over the shorter.
    public static func tally(
        _ span: JournalSpan, sources: [ShippedSearch.Source], now: Date = Date(), calendar: Calendar = .journal
    ) async -> JournalTally? {
        let today = ChatDay(now, calendar: calendar).start(in: calendar)
        let first = span.first.start(in: calendar)
        let days = (calendar.dateComponents([.day], from: first, to: today).day ?? 0) + 1
        guard days >= 1, days <= ledgerReach else { return nil }
        let keys = Set(span.days(calendar: calendar).map(\.key))
        let isWeek = span.isWeek
        let answers = await withTaskGroup(of: JournalTally?.self) { group in
            for source in sources {
                group.addTask {
                    async let longer = report(source, days: days)
                    async let shorter = isWeek || days == 1 ? nil : report(source, days: days - 1)
                    let (whole, rest) = (await longer, await shorter)
                    guard let whole else { return nil }
                    let knowsHours = !isWeek && (days == 1 || rest != nil)
                    return tally(whole, less: rest, of: keys, knowsHours: knowsHours)
                }
            }
            return await group.reduce(into: [JournalTally]()) { if let tally = $1 { $0.append(tally) } }
        }
        return sum(answers)
    }

    static func tally(
        _ whole: UsageAnalyticsReport, less rest: UsageAnalyticsReport?, of keys: Set<String>, knowsHours: Bool
    ) -> JournalTally {
        let days = whole.daily.filter { keys.contains($0.day) }
        let turns = days.reduce(0) { $0 + $1.turns }
        let hours = knowsHours && whole.hourTurns.count == 24
            ? whole.hourTurns.enumerated().map { index, turns in
                max(0, turns - (rest.flatMap { $0.hourTurns.count == 24 ? $0.hourTurns[index] : nil } ?? 0))
            } : nil
        return JournalTally(
            hours: hours.flatMap { belongs($0, to: turns) ? $0 : nil },
            figures: JournalPage.Figures(
                turns: turns, tools: days.reduce(0) { $0 + $1.toolCalls },
                estimateUSD: days.reduce(0) { $0 + $1.costUSD }))
    }

    /// Whether hours can be this day's: a ledger that answers with more days than it was asked for
    /// has hours that add up to more than the day. A turn or two may end between the two answers.
    private static func belongs(_ hours: [Int], to turns: Int) -> Bool {
        hours.reduce(0, +) <= turns + 2
    }

    static func sum(_ tallies: [JournalTally]) -> JournalTally? {
        guard !tallies.isEmpty else { return nil }
        var hours: [Int]?
        var figures = JournalPage.Figures()
        for tally in tallies {
            if let more = tally.hours { hours = hours.map { zip($0, more).map(+) } ?? more }
            figures.turns += tally.figures.turns
            figures.tools += tally.figures.tools
            figures.estimateUSD += tally.figures.estimateUSD
        }
        return JournalTally(hours: hours, figures: figures)
    }

    private static func report(_ source: ShippedSearch.Source, days: Int) async -> UsageAnalyticsReport? {
        await within(deadline) { (try? await source.backend.usageAnalytics(days: days)) ?? nil }
    }

    /// What was asked in a chat and how its last answer began, for the few chats that changed
    /// nothing and are told by what was said.
    public static func words(of piece: JournalPage.Piece, sources: [ShippedSearch.Source]) async -> (String?, String?) {
        guard let source = sources.first(where: { $0.profileID == piece.profileID }) else { return (nil, nil) }
        let messages: [ChatMessage]? = await within(deadline) {
            if let recent = try? await source.backend.recentTranscript(for: piece.sessionID, limit: 40) {
                return recent.messages
            }
            return try? await source.backend.messages(for: piece.sessionID)
        }
        guard let messages else { return (nil, nil) }
        let question = messages.last { ConversationBrief.typed($0) != nil }.flatMap(ConversationBrief.typed)
        let answer = messages.last { $0.role == .assistant && !JournalText.prose($0).isEmpty }.map(JournalText.prose)
        return (question, answer)
    }

    static func within<Value: Sendable>(
        _ seconds: Double, _ work: @escaping @Sendable () async -> Value?
    ) async -> Value? {
        await withTaskGroup(of: Value?.self) { group in
            group.addTask { await work() }
            group.addTask {
                try? await Task.sleep(for: .seconds(seconds))
                return nil
            }
            let first = await group.next() ?? nil
            group.cancelAll()
            return first
        }
    }
}

/// One long answer of the servers, kept for a few minutes.
final class JournalTail: @unchecked Sendable {
    /// Long enough for reading a page, going to a chat and coming back; short enough that a change
    /// pushed since is soon said to be.
    static let holds: TimeInterval = 600

    struct Kept {
        let index: ShippedSearch.Index
        let isShort: Bool
        fileprivate let start: Date
        fileprivate let servers: Set<String>
        fileprivate let at: Date
    }

    private let lock = NSLock()
    private let clock: @Sendable () -> Date
    private var kept: Kept?

    init(clock: @escaping @Sendable () -> Date = { Date() }) { self.clock = clock }

    /// An answer from which a server was missing is not kept: the next look asks it again.
    func keep(_ index: ShippedSearch.Index, from start: Date, of servers: Set<String>, isShort: Bool) {
        let isWhole = !index.outcomes.contains { $0.coverage == .failed }
        let next = isWhole ? Kept(index: index, isShort: isShort, start: start, servers: servers, at: clock()) : nil
        lock.withLock { kept = next }
    }

    func reaching(_ start: Date, of servers: Set<String>) -> Kept? {
        let now = clock()
        return lock.withLock {
            guard let kept, kept.start <= start, kept.servers == servers, now.timeIntervalSince(kept.at) < Self.holds else {
                if let old = kept, now.timeIntervalSince(old.at) >= Self.holds { kept = nil }
                return nil
            }
            return kept
        }
    }
}
