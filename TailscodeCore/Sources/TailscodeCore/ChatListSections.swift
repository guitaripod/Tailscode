import CodingAgentKit
import Foundation

/// When a chat last moved, as the landmark a list files it under.
///
/// RECENT was one run of every chat there is, and its only fact was how many. A person looking for
/// yesterday's chat knows it was yesterday, so the list says where yesterday starts. The steps
/// widen with distance the way memory does: two single days, a week, a month, then months by name
/// inside this year and whole years before it.
public enum RecentBucket: Hashable, Sendable {
    case today
    case yesterday
    case week
    case month
    case named(year: Int, month: Int)
    case year(Int)
    /// All of RECENT under its one heading, for a person who turned the landmarks off.
    case undivided

    /// Where the bucket sorts, newest first. A chat stamped into this device's future is two clocks
    /// disagreeing and reads as today.
    public var rank: Int {
        switch self {
        case .undivided: return 0
        case .today: return 0
        case .yesterday: return 1
        case .week: return 2
        case .month: return 3
        case .named(let year, let month): return 1_000_000 - (year * 12 + month)
        case .year(let year): return 2_000_000 - year
        }
    }

    /// Days are counted as calendar days, so a day a clock change made 23 hours long is still one
    /// day back: counted in hours from its first moment, the yesterday that began an hour late
    /// read as today.
    public static func of(_ date: Date, now: Date = Date(), calendar: Calendar = .current)
        -> RecentBucket
    {
        var filer = Filer(now: now, calendar: calendar)
        return filer.bucket(of: date)
    }

    /// Files a whole listing against one now. The starts of the landmark days, of this year's
    /// months and of the years before are found once, so filing a chat is a few comparisons rather
    /// than four calendar calls: a list redrawn on every turn that starts or stops spent more on
    /// finding which day each of its chats was in than on anything it drew.
    public struct Filer: Sendable {
        private let calendar: Calendar
        private let today: Date
        private let yesterday: Date
        private let weekAgo: Date
        private let monthAgo: Date
        private let yearStart: Date
        private let thisYear: Int
        private let months: [(start: Date, month: Int)]
        private var years: [(start: Date, year: Int)] = []

        public init(now: Date = Date(), calendar: Calendar = .current) {
            self.calendar = calendar
            let today = calendar.startOfDay(for: now)
            self.today = today
            yesterday = Self.dayStart(1, before: today, in: calendar)
            weekAgo = Self.dayStart(7, before: today, in: calendar)
            monthAgo = Self.dayStart(30, before: today, in: calendar)
            yearStart = calendar.dateInterval(of: .year, for: now)?.start ?? today
            thisYear = calendar.component(.year, from: now)
            var months: [(start: Date, month: Int)] = []
            var cursor = calendar.dateInterval(of: .month, for: now)?.start
            while let start = cursor, start >= yearStart, months.count < 24 {
                months.append((start, calendar.component(.month, from: start)))
                cursor = calendar.dateInterval(of: .month, for: start.addingTimeInterval(-1))?.start
            }
            self.months = months
        }

        public mutating func bucket(of date: Date) -> RecentBucket {
            if date >= today { return .today }
            if date >= yesterday { return .yesterday }
            if date >= weekAgo { return .week }
            if date >= monthAgo { return .month }
            if date >= yearStart {
                let month = months.first { $0.start <= date }?.month
                return .named(year: thisYear, month: month ?? calendar.component(.month, from: date))
            }
            return .year(year(of: date))
        }

        /// The first moment of the day `days` before `today`: a day added to a midnight that a
        /// clock change skipped lands inside the right day but not at its start.
        private static func dayStart(_ days: Int, before today: Date, in calendar: Calendar) -> Date {
            guard let inside = calendar.date(byAdding: .day, value: -days, to: today) else { return today }
            return calendar.startOfDay(for: inside)
        }

        /// The year of a date before this one, from the starts of the years walked back to it,
        /// each found once and kept for the rest of the listing.
        private mutating func year(of date: Date) -> Int {
            if let known = years.first(where: { $0.start <= date }) { return known.year }
            var floor = years.last?.start ?? yearStart
            while date < floor, years.count < 64,
                let start = calendar.dateInterval(of: .year, for: floor.addingTimeInterval(-1))?.start
            {
                years.append((start, calendar.component(.year, from: start)))
                floor = start
            }
            return years.first { $0.start <= date }?.year ?? calendar.component(.year, from: date)
        }
    }

    public func title(calendar: Calendar = .current, locale: Locale = .current) -> String {
        switch self {
        case .today: return Localized.text("TODAY")
        case .yesterday: return Localized.text("YESTERDAY")
        case .week: return Localized.text("PREVIOUS 7 DAYS")
        case .month: return Localized.text("PREVIOUS 30 DAYS")
        case .named(_, let month):
            let formatter = DateFormatter()
            formatter.calendar = calendar
            formatter.locale = locale
            let names = formatter.standaloneMonthSymbols ?? formatter.monthSymbols ?? []
            guard names.indices.contains(month - 1) else { return "\(month)" }
            return names[month - 1].uppercased(with: locale)
        case .year(let year): return String(year)
        case .undivided: return SessionSection.recent.title
        }
    }
}

/// A section of the full chat list: the ones that say what a chat is doing, what it is waiting on
/// or how it was set aside, then the rest of it by when.
public enum ChatListSection: Hashable, Sendable {
    case needsYou
    case working
    case pending
    case pinned
    case review
    case saved
    case recent(RecentBucket)
    /// The archive, listed alone when the person asks for it.
    case archived
    /// One day of the calendar.
    case day(ChatDay)

    /// The board section this one came from, which is what a row's own marks are judged against.
    public var board: SessionSection? {
        switch self {
        case .needsYou: return .needsYou
        case .working: return .working
        case .pending: return .pending
        case .pinned: return .pinned
        case .review: return .review
        case .saved: return .saved
        case .recent: return .recent
        case .archived, .day: return nil
        }
    }

    public var title: String {
        switch self {
        case .recent(let bucket): return bucket.title()
        case .archived: return Localized.text("ARCHIVED")
        case .day(let day): return ChatCalendarWords.heading(day)
        case .needsYou, .working, .pending, .pinned, .review, .saved: return board?.title ?? ""
        }
    }

    /// A stable name for the section, for a snapshot that must notice a section coming or going.
    public var key: String {
        switch self {
        case .needsYou: return "needs"
        case .working: return "working"
        case .pending: return "pending"
        case .pinned: return "pinned"
        case .review: return "review"
        case .saved: return "saved"
        case .archived: return "archived"
        case .day(let day): return "d-\(day.key)"
        case .recent(.today): return "today"
        case .recent(.yesterday): return "yesterday"
        case .recent(.week): return "week"
        case .recent(.month): return "month"
        case .recent(.named(let year, let month)): return "\(year)-\(month)"
        case .recent(.year(let year)): return "\(year)"
        case .recent(.undivided): return "recent"
        }
    }
}

/// What a section's heading says beside its name.
///
/// A heading counted its rows, and "RECENT 1800" is a number nobody acts on. The sections a
/// person steers by keep their totals, because how many agents are waiting, working or held up, and how
/// many pull requests are out, is the reading of the whole fleet. Every other heading says only how many of its rows are new, and
/// says nothing when none are, so a figure beside a heading always means there is something to do.
public struct SectionHeading: Equatable, Sendable {
    public let section: ChatListSection
    public let title: String
    public let total: Int?
    public let fresh: Int

    public init(section: ChatListSection, rows: Int, fresh: Int) {
        self.section = section
        self.title = section.title
        switch section {
        case .needsYou, .working, .pending, .review:
            self.total = rows
            self.fresh = 0
        case .pinned, .saved, .recent, .archived, .day:
            self.total = nil
            self.fresh = fresh
        }
    }

    /// The heading over the items one section draws, a split counted by the chats it stands for.
    public init(section: ChatListSection, items: [ChatListItem]) {
        self.init(
            section: section, rows: items.reduce(0) { $0 + $1.entries.count },
            fresh: items.reduce(0) { $0 + $1.freshCount })
    }

    public var needsYou: Bool { section == .needsYou }

    /// The mark that follows the heading's name: the running hourglass over the chats that wait for memory.
    public var icon: ActivityIcon? { section == .pending ? ActivityKind.pending(picksUp: true).icon : nil }

    /// "2 new", or nil when the heading has nothing new under it.
    public var freshLabel: String? {
        fresh > 0 ? Localized.text("%@ new", "\(fresh)") : nil
    }

    /// The heading as a sentence, for a screen reader and a plain-text client.
    public var spoken: String {
        if let total { return "\(title), \(total)" }
        if let freshLabel { return "\(title), \(freshLabel)" }
        return title
    }
}

/// Which way RECENT runs.
public enum ChatRecentOrder: String, CaseIterable, Codable, Sendable {
    case newestFirst
    case oldestFirst

    public var title: String {
        switch self {
        case .newestFirst: return Localized.text("Newest first")
        case .oldestFirst: return Localized.text("Oldest first")
        }
    }
}

/// How the full list files what is not waiting, working, pinned or saved: newest or oldest first,
/// under landmarks in time or under one heading.
public struct ChatListGrouping: Equatable, Sendable {
    public var recentOrder: ChatRecentOrder
    public var landmarks: Bool

    public static let standard = ChatListGrouping(recentOrder: .newestFirst, landmarks: true)

    public init(recentOrder: ChatRecentOrder, landmarks: Bool) {
        self.recentOrder = recentOrder
        self.landmarks = landmarks
    }
}

/// The full chat list in the order it is drawn: `groupIntoSections`, with RECENT filed by when.
///
/// Home's board keeps its bands and its own limits; this is for a list that holds every chat.
/// Rows keep the order the listing gave them inside each landmark, which is newest first, so a
/// chat never moves between two draws unless it moved. Oldest first turns RECENT round, the
/// landmarks and the rows under each, and leaves the sections above it as they are: what is
/// waiting and what is working are ordered by what they are, never by a preference.
public func groupIntoListSections(
    _ rows: [SessionRowModel], now: Date = Date(), calendar: Calendar = .current,
    grouping: ChatListGrouping = .standard
) -> [(ChatListSection, [SessionRowModel])] {
    var out: [(ChatListSection, [SessionRowModel])] = []
    var filer = RecentBucket.Filer(now: now, calendar: calendar)
    let oldestFirst = grouping.recentOrder == .oldestFirst
    for (section, members) in groupIntoSections(rows) {
        switch section {
        case .needsYou: out.append((.needsYou, members))
        case .working: out.append((.working, members))
        case .pending: out.append((.pending, members))
        case .pinned: out.append((.pinned, members))
        case .review: out.append((.review, members))
        case .saved: out.append((.saved, members))
        case .recent:
            guard grouping.landmarks else {
                out.append((.recent(.undivided), oldestFirst ? members.reversed() : members))
                continue
            }
            var filed: [RecentBucket: [SessionRowModel]] = [:]
            for row in members {
                let bucket = filer.bucket(of: row.entry.session.updatedAt)
                filed[bucket, default: []].append(row)
            }
            let buckets = filed.keys.sorted { $0.rank < $1.rank }
            for bucket in oldestFirst ? buckets.reversed() : buckets {
                let filedRows = filed[bucket] ?? []
                out.append((.recent(bucket), oldestFirst ? filedRows.reversed() : filedRows))
            }
        }
    }
    return out
}

extension ChatListItem {
    /// How many of the conversations the item stands for are unread.
    public var freshCount: Int {
        switch self {
        case .chat(let row): return row.unread ? 1 : 0
        case .tab(let row): return row.members.count { $0.unread }
        }
    }
}
