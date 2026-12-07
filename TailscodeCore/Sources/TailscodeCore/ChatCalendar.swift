import CodingAgentKit
import Foundation

/// A date on the device's calendar, the way a calendar shows it: the year, the month and the day
/// of the month, in whatever calendar the person reads. Two moments an hour apart on either side of
/// midnight are two days, and the same moment is a different day for a person in another zone.
public struct ChatDay: Hashable, Comparable, Sendable {
    public let year: Int
    public let month: Int
    public let day: Int

    public init(year: Int, month: Int, day: Int) {
        self.year = year
        self.month = month
        self.day = day
    }

    public init(_ date: Date, calendar: Calendar) {
        self = ChatDayReader(calendar).day(date)
    }

    /// The Gregorian day of `date` in `zone` by whole-number arithmetic on the local day count
    /// (Hinnant's civil-from-days), which files a listing faster than asking the calendar for
    /// components. Nil before the Gregorian reform, where the calendar turns Julian.
    static func civil(_ date: Date, in zone: TimeZone) -> ChatDay? {
        let seconds = date.timeIntervalSince1970
        guard seconds > -12_219_292_800, seconds < 253_402_300_800 else { return nil }
        let local = Int((seconds + Double(zone.secondsFromGMT(for: date))).rounded(.down))
        let days = local >= 0 ? local / 86_400 : (local - 86_399) / 86_400
        let shifted = days + 719_468
        let era = (shifted >= 0 ? shifted : shifted - 146_096) / 146_097
        let dayOfEra = shifted - era * 146_097
        let yearOfEra = (dayOfEra - dayOfEra / 1_460 + dayOfEra / 36_524 - dayOfEra / 146_096) / 365
        let dayOfYear = dayOfEra - (365 * yearOfEra + yearOfEra / 4 - yearOfEra / 100)
        let marchMonth = (5 * dayOfYear + 2) / 153
        let day = dayOfYear - (153 * marchMonth + 2) / 5 + 1
        let month = marchMonth < 10 ? marchMonth + 3 : marchMonth - 9
        return ChatDay(year: yearOfEra + era * 400 + (month <= 2 ? 1 : 0), month: month, day: day)
    }

    public var chatMonth: ChatMonth { ChatMonth(year: year, month: month) }

    /// The day as the stable name a snapshot and a section key use: `2026-11-23`.
    public var key: String { String(format: "%04d-%02d-%02d", year, month, day) }

    /// The first moment of the day.
    public func start(in calendar: Calendar) -> Date {
        calendar.date(from: DateComponents(year: year, month: month, day: day)) ?? Date.distantPast
    }

    /// The day a number of days away, across months and years.
    public func adding(days: Int, calendar: Calendar) -> ChatDay {
        let moved = calendar.date(byAdding: .day, value: days, to: start(in: calendar)) ?? start(in: calendar)
        return ChatDay(moved, calendar: calendar)
    }

    public static func < (lhs: ChatDay, rhs: ChatDay) -> Bool {
        (lhs.year, lhs.month, lhs.day) < (rhs.year, rhs.month, rhs.day)
    }
}

/// A month on the device's calendar.
public struct ChatMonth: Hashable, Comparable, Sendable {
    public let year: Int
    public let month: Int

    public init(year: Int, month: Int) {
        self.year = year
        self.month = month
    }

    public init(_ date: Date, calendar: Calendar) {
        let parts = calendar.dateComponents([.year, .month], from: date)
        self.init(year: parts.year ?? 0, month: parts.month ?? 1)
    }

    public var key: String { String(format: "%04d-%02d", year, month) }

    public var firstDay: ChatDay { ChatDay(year: year, month: month, day: 1) }

    public func start(in calendar: Calendar) -> Date { firstDay.start(in: calendar) }

    public func dayCount(calendar: Calendar) -> Int {
        calendar.range(of: .day, in: .month, for: start(in: calendar))?.count ?? 30
    }

    public func contains(_ day: ChatDay) -> Bool { day.year == year && day.month == month }

    /// The month a number of months away, by the calendar's own arithmetic, so a calendar with a
    /// thirteenth month in some years counts it.
    public func adding(months: Int, calendar: Calendar) -> ChatMonth {
        let moved = calendar.date(byAdding: .month, value: months, to: start(in: calendar)) ?? start(in: calendar)
        return ChatMonth(moved, calendar: calendar)
    }

    /// The months of a year, first to last, as the calendar has them.
    public static func months(of year: Int, calendar: Calendar) -> [ChatMonth] {
        let start = calendar.date(from: DateComponents(year: year, month: 1, day: 1)) ?? Date()
        let count = calendar.range(of: .month, in: .year, for: start)?.count ?? 12
        return (1...max(1, count)).map { ChatMonth(year: year, month: $0) }
    }

    public func layout(calendar: Calendar) -> ChatMonthLayout {
        let weekday = calendar.component(.weekday, from: start(in: calendar))
        let width = calendar.weekdaySymbols.count
        let leading = ((weekday - calendar.firstWeekday) % width + width) % width
        return ChatMonthLayout(month: self, leading: leading, days: dayCount(calendar: calendar), width: width)
    }

    public static func < (lhs: ChatMonth, rhs: ChatMonth) -> Bool {
        (lhs.year, lhs.month) < (rhs.year, rhs.month)
    }
}

/// Where a month's days fall in a grid that starts each week on the person's first weekday:
/// the blanks before the first, then the days, in as many weeks as they need.
public struct ChatMonthLayout: Equatable, Sendable {
    public let month: ChatMonth
    public let leading: Int
    public let days: Int
    public let width: Int

    /// Weeks the month needs, four to six.
    public var weeks: Int { (leading + days + width - 1) / width }

    /// The grid's cells are always six weeks, so paging between months never moves what sits below.
    public static let fixedWeeks = 6

    public func day(atCell index: Int) -> ChatDay? {
        let number = index - leading + 1
        guard number >= 1, number <= days else { return nil }
        return ChatDay(year: month.year, month: month.month, day: number)
    }

    public func cell(of day: ChatDay) -> Int? {
        guard month.contains(day), day.day >= 1, day.day <= days else { return nil }
        return leading + day.day - 1
    }

    /// The weekday initials in the order the grid draws its columns, from the locale's first day.
    public static func weekdayInitials(calendar: Calendar) -> [String] {
        let symbols = calendar.veryShortStandaloneWeekdaySymbols
        let first = calendar.firstWeekday - 1
        return (0..<symbols.count).map { symbols[(first + $0) % symbols.count] }
    }

    /// The weekday names in the same order, for a screen reader's column headers.
    public static func weekdayNames(calendar: Calendar) -> [String] {
        let symbols = calendar.standaloneWeekdaySymbols
        let first = calendar.firstWeekday - 1
        return (0..<symbols.count).map { symbols[(first + $0) % symbols.count] }
    }
}

public enum ChatCalendarMode: String, CaseIterable, Codable, Sendable {
    case month
    case year

    public var title: String {
        switch self {
        case .month: return Localized.text("Month")
        case .year: return Localized.text("Year")
        }
    }
}

/// What a key or a chevron asks the calendar to do.
public enum ChatCalendarStep: String, CaseIterable, Sendable {
    case previousDay
    case nextDay
    case previousPage
    case nextPage
    case today
    case toggleMode
}

/// The months a calendar may show: from the first month any chat in it moved to the month that
/// holds today. Nothing after today is shown, and nothing before the first chat.
public struct ChatCalendarBounds: Equatable, Sendable {
    public let first: ChatMonth
    public let today: ChatDay

    public init(first: ChatMonth, today: ChatDay) {
        self.first = min(first, today.chatMonth)
        self.today = today
    }

    public var last: ChatMonth { today.chatMonth }

    public func clamp(_ month: ChatMonth) -> ChatMonth { max(first, min(last, month)) }

    public func clamp(_ day: ChatDay) -> ChatDay { max(first.firstDay, min(today, day)) }

    public func months(calendar: Calendar) -> [ChatMonth] {
        var out: [ChatMonth] = []
        var cursor = first
        while cursor <= last, out.count < 1200 {
            out.append(cursor)
            cursor = cursor.adding(months: 1, calendar: calendar)
        }
        return out
    }

    public var years: [Int] { Array(first.year...last.year) }
}

/// What the calendar is showing: a month with one of its days or all of it, or a year.
public struct ChatCalendarFocus: Hashable, Sendable {
    public var mode: ChatCalendarMode
    public var month: ChatMonth
    /// The day whose chats are listed; nil lists all of the month, a chat under the last day it moved.
    public var day: ChatDay?

    public init(mode: ChatCalendarMode = .month, month: ChatMonth, day: ChatDay? = nil) {
        self.mode = mode
        self.month = month
        self.day = day.flatMap { month.contains($0) ? $0 : nil }
    }

    /// Today, in Month, with today chosen.
    public static func today(now: Date = Date(), calendar: Calendar = .current) -> ChatCalendarFocus {
        let day = ChatDay(now, calendar: calendar)
        return ChatCalendarFocus(month: day.chatMonth, day: day)
    }

    /// One day, in Month.
    public static func showing(_ day: ChatDay) -> ChatCalendarFocus {
        ChatCalendarFocus(month: day.chatMonth, day: day)
    }

    /// Where a heading of the list opens the calendar: the day itself for Today and Yesterday, all
    /// of the month the landmark mostly covers for the rolling weeks, the month a named month is,
    /// and Year for a year.
    public static func opening(
        _ bucket: RecentBucket, now: Date = Date(), calendar: Calendar = .current
    ) -> ChatCalendarFocus {
        let today = ChatDay(now, calendar: calendar)
        switch bucket {
        case .today, .undivided:
            return .showing(today)
        case .yesterday:
            return .showing(today.adding(days: -1, calendar: calendar))
        case .week:
            return ChatCalendarFocus(month: today.adding(days: -2, calendar: calendar).chatMonth)
        case .month:
            return ChatCalendarFocus(month: today.adding(days: -8, calendar: calendar).chatMonth)
        case .named(let year, let month):
            return ChatCalendarFocus(month: ChatMonth(year: year, month: month))
        case .year(let year):
            let months = ChatMonth.months(of: year, calendar: calendar)
            return ChatCalendarFocus(mode: .year, month: months.last ?? ChatMonth(year: year, month: 12))
        }
    }

    /// The focus a key or a chevron moves to, kept inside the months that have chats and never
    /// past today. A day step from all of the month chooses the month's last day, or today in the
    /// month that holds it; in Year a day step does nothing and a page is a year.
    public func stepped(
        _ step: ChatCalendarStep, bounds: ChatCalendarBounds, calendar: Calendar = .current
    ) -> ChatCalendarFocus {
        switch step {
        case .today:
            return .showing(bounds.today)
        case .toggleMode:
            var next = self
            next.mode = mode == .month ? .year : .month
            return next
        case .previousDay, .nextDay:
            guard mode == .month else { return self }
            let delta = step == .previousDay ? -1 : 1
            let base: ChatDay
            if let day {
                base = bounds.clamp(day.adding(days: delta, calendar: calendar))
            } else {
                let last = ChatDay(
                    year: month.year, month: month.month, day: month.dayCount(calendar: calendar))
                base = bounds.clamp(delta < 0 ? last : month.firstDay)
            }
            return .showing(base)
        case .previousPage, .nextPage:
            let delta = step == .previousPage ? -1 : 1
            switch mode {
            case .month:
                let target = bounds.clamp(month.adding(months: delta, calendar: calendar))
                guard target != month else { return self }
                guard let day else { return ChatCalendarFocus(month: target) }
                let fitted = min(day.day, target.dayCount(calendar: calendar))
                let moved = bounds.clamp(ChatDay(year: target.year, month: target.month, day: fitted))
                return ChatCalendarFocus(month: moved.chatMonth, day: moved)
            case .year:
                let year = max(bounds.first.year, min(bounds.last.year, month.year + delta))
                guard year != month.year else { return self }
                let target = bounds.clamp(ChatMonth(year: year, month: month.month))
                return ChatCalendarFocus(mode: .year, month: target)
            }
        }
    }
}

/// What every day of the narrowed list holds, and what the months and years add up to: the one
/// reading a calendar is drawn from.
public struct ChatCalendarTally: Equatable, Sendable {
    public struct Day: Equatable, Sendable {
        public var chats: Int
        public var unread: Int
        public var needsYou: Int

        public init(chats: Int = 0, unread: Int = 0, needsYou: Int = 0) {
            self.chats = chats
            self.unread = unread
            self.needsYou = needsYou
        }

        /// The day's mark: waiting outranks unread, the way the left column ranks them.
        public var mark: Mark? {
            if needsYou > 0 { return .needsYou }
            if unread > 0 { return .unread }
            return nil
        }
    }

    public enum Mark: Equatable, Sendable {
        case needsYou
        case unread
    }

    public struct Span: Equatable, Sendable {
        public var chats: Int
        public var unread: Int
        public var days: Int

        public init(chats: Int = 0, unread: Int = 0, days: Int = 0) {
            self.chats = chats
            self.unread = unread
            self.days = days
        }
    }

    public struct YearFacts: Equatable, Sendable {
        public let chats: Int
        public let days: Int
        public let busiest: ChatDay?
        public let busiestChats: Int
        public let longestRun: Int
    }

    public let days: [ChatDay: Day]
    public let months: [ChatMonth: Span]
    public let years: [Int: Span]
    /// The three counts a day must pass to reach the next step of tint, cut at the quartiles of the
    /// days that had any chats.
    public let cuts: [Int]
    public let bounds: ChatCalendarBounds

    public static func empty(today: ChatDay) -> ChatCalendarTally {
        ChatCalendarTally(
            days: [:], months: [:], years: [:], cuts: [1, 1, 1],
            bounds: ChatCalendarBounds(first: today.chatMonth, today: today))
    }

    public init(
        days: [ChatDay: Day], months: [ChatMonth: Span], years: [Int: Span], cuts: [Int],
        bounds: ChatCalendarBounds
    ) {
        self.days = days
        self.months = months
        self.years = years
        self.cuts = cuts
        self.bounds = bounds
    }

    public func facts(_ day: ChatDay) -> Day { days[day] ?? Day() }

    /// The step of tint a day is drawn at: 0 for none, then 1 to 4 against the person's own days.
    public func level(of day: ChatDay) -> Int { Self.level(facts(day).chats, cuts: cuts) }

    public static func level(_ chats: Int, cuts: [Int]) -> Int {
        guard chats > 0 else { return 0 }
        guard cuts.count == 3 else { return 1 }
        if chats <= cuts[0] { return 1 }
        if chats <= cuts[1] { return 2 }
        if chats <= cuts[2] { return 3 }
        return 4
    }

    public func span(_ month: ChatMonth) -> Span { months[month] ?? Span() }

    public func span(year: Int) -> Span { years[year] ?? Span() }

    /// The days of a month that have any chats, newest first.
    public func activeDays(in month: ChatMonth) -> [ChatDay] {
        days.keys.filter { month.contains($0) && (days[$0]?.chats ?? 0) > 0 }.sorted(by: >)
    }

    /// The latest day of a month with chats, today when the month holds today and today has any.
    public func latestDay(in month: ChatMonth) -> ChatDay? { activeDays(in: month).first }

    /// A year's figures: its distinct chats, the days that had any, its busiest day and the longest
    /// run of days in a row with chats.
    public func yearFacts(_ year: Int, calendar: Calendar = .current) -> YearFacts {
        let inYear = days.filter { $0.key.year == year && $0.value.chats > 0 }
        var busiest: ChatDay?
        var most = 0
        for (day, facts) in inYear where facts.chats > most || (facts.chats == most && busiest.map { day > $0 } == true) {
            busiest = day
            most = facts.chats
        }
        var longest = 0
        var run = 0
        var previous: ChatDay?
        for day in inYear.keys.sorted() {
            if let previous, previous.adding(days: 1, calendar: calendar) == day { run += 1 } else { run = 1 }
            longest = max(longest, run)
            previous = day
        }
        return YearFacts(
            chats: span(year: year).chats, days: inYear.count, busiest: busiest, busiestChats: most,
            longestRun: longest)
    }

    /// The years that had chats, newest first, which is what a jump menu offers.
    public var activeYears: [Int] { years.filter { $0.value.chats > 0 }.keys.sorted(by: >) }
}

/// Files the narrowed rows by day: which days a chat is on, what each day adds up to, and the
/// sections a focus lists.
public enum ChatCalendarFiling {
    /// The days a chat is on: the day it began and the day it last moved, once each. A chat worked
    /// on through a week shows on its first and last days only, because nothing a listing carries
    /// says it had turns in between.
    public static func days(of entry: SessionEntry, calendar: Calendar) -> [ChatDay] {
        let reader = ChatDayReader(calendar)
        let began = reader.day(entry.session.createdAt)
        let moved = reader.day(entry.session.updatedAt)
        if moved == began || moved < began { return [moved] }
        return [moved, began]
    }

    /// One walk over the narrowed rows. Each chat counts once a day, once a month and once a year,
    /// however many of its days fall there; a day in the future of this device's clock counts as
    /// today, the way the list reads a clock that ran ahead.
    public static func tally(
        _ rows: [SessionRowModel], now: Date = Date(), calendar: Calendar = .current
    ) -> ChatCalendarTally {
        let reader = ChatDayReader(calendar)
        let today = reader.day(now)
        guard !rows.isEmpty else { return .empty(today: today) }
        var dayFacts: [ChatDay: ChatCalendarTally.Day] = [:]
        var months: [ChatMonth: ChatCalendarTally.Span] = [:]
        var years: [Int: ChatCalendarTally.Span] = [:]
        var first = today
        for row in rows {
            let unread = row.columnMark == .unread
            let needs = row.state.needsYou
            let moved = min(reader.day(row.entry.session.updatedAt), today)
            let began = min(reader.day(row.entry.session.createdAt), today)
            first = min(first, began, moved)
            count(moved, unread: unread, needs: needs, into: &dayFacts)
            if began != moved { count(began, unread: unread, needs: needs, into: &dayFacts) }
            count(moved.chatMonth, unread: unread, into: &months)
            if began.chatMonth != moved.chatMonth { count(began.chatMonth, unread: unread, into: &months) }
            count(moved.year, unread: unread, into: &years)
            if began.year != moved.year { count(began.year, unread: unread, into: &years) }
        }
        for day in dayFacts.keys {
            months[day.chatMonth]?.days += 1
            years[day.year]?.days += 1
        }
        return ChatCalendarTally(
            days: dayFacts, months: months, years: years, cuts: cuts(dayFacts.values.map(\.chats)),
            bounds: ChatCalendarBounds(first: first.chatMonth, today: today))
    }

    private static func count(
        _ day: ChatDay, unread: Bool, needs: Bool, into facts: inout [ChatDay: ChatCalendarTally.Day]
    ) {
        facts[day, default: ChatCalendarTally.Day()].chats += 1
        if unread { facts[day, default: ChatCalendarTally.Day()].unread += 1 }
        if needs { facts[day, default: ChatCalendarTally.Day()].needsYou += 1 }
    }

    private static func count<Key: Hashable>(
        _ key: Key, unread: Bool, into spans: inout [Key: ChatCalendarTally.Span]
    ) {
        spans[key, default: ChatCalendarTally.Span()].chats += 1
        if unread { spans[key, default: ChatCalendarTally.Span()].unread += 1 }
    }

    /// The counts at the first, second and third quartile of the days that had any chats, kept
    /// strictly rising where the counts allow it so a month of ones and twos still shows two steps.
    static func cuts(_ counts: [Int]) -> [Int] {
        let sorted = counts.filter { $0 > 0 }.sorted()
        guard !sorted.isEmpty else { return [1, 1, 1] }
        func quantile(_ share: Double) -> Int {
            sorted[min(sorted.count - 1, Int(share * Double(sorted.count)))]
        }
        var cuts = [quantile(0.25), quantile(0.5), quantile(0.75)]
        for index in 1..<cuts.count where cuts[index] <= cuts[index - 1] {
            cuts[index] = min(cuts[index - 1] + 1, max(sorted.last ?? 1, cuts[index - 1]))
        }
        return cuts
    }

    /// The sections the focus lists. A chosen day lists every chat on it; all of a month lists each
    /// chat once, under the last day it moved in that month, so no chat is two rows at once; Year
    /// lists nothing, because its months are what it shows. Inside a day the newest event leads, or
    /// the oldest when RECENT runs oldest first. Each row's age column says the clock time of the
    /// event that put it there.
    public static func sections(
        _ rows: [SessionRowModel], focus: ChatCalendarFocus, now: Date = Date(),
        calendar: Calendar = .current, order: ChatRecentOrder = .newestFirst
    ) -> [(ChatListSection, [SessionRowModel])] {
        guard focus.mode == .month else { return [] }
        let reader = ChatDayReader(calendar)
        let today = reader.day(now)
        let clock = ChatCalendarWords.clock(calendar: calendar)
        var filed: [ChatDay: [(at: Date, row: SessionRowModel)]] = [:]
        for row in rows {
            let session = row.entry.session
            let moved = min(reader.day(session.updatedAt), today)
            let began = min(reader.day(session.createdAt), today)
            if let chosen = focus.day {
                if moved == chosen {
                    filed[chosen, default: []].append((session.updatedAt, row.stamped(clock.string(from: session.updatedAt))))
                } else if began == chosen {
                    filed[chosen, default: []].append(
                        (session.createdAt, row.stamped(ChatCalendarWords.began(clock.string(from: session.createdAt)))))
                }
                continue
            }
            if focus.month.contains(moved) {
                filed[moved, default: []].append((session.updatedAt, row.stamped(clock.string(from: session.updatedAt))))
            } else if focus.month.contains(began) {
                filed[began, default: []].append(
                    (session.createdAt, row.stamped(ChatCalendarWords.began(clock.string(from: session.createdAt)))))
            }
        }
        let oldestFirst = order == .oldestFirst
        let ordered = filed.keys.sorted { oldestFirst ? $0 < $1 : $0 > $1 }
        return ordered.map { day in
            let members = (filed[day] ?? []).sorted { oldestFirst ? $0.at < $1.at : $0.at > $1.at }.map(\.row)
            return (ChatListSection.day(day), members)
        }
    }

    /// The day a chat is shown on from its own menu: the day it last moved.
    public static func home(of entry: SessionEntry, now: Date = Date(), calendar: Calendar = .current) -> ChatDay {
        min(ChatDay(entry.session.updatedAt, calendar: calendar), ChatDay(now, calendar: calendar))
    }
}

/// Reads days off one calendar for a whole walk, asking once whether it is Gregorian so each day
/// after the first is arithmetic on the clock rather than a components call.
struct ChatDayReader {
    private let calendar: Calendar
    private let gregorianZone: TimeZone?

    init(_ calendar: Calendar) {
        self.calendar = calendar
        gregorianZone = calendar.identifier == .gregorian ? calendar.timeZone : nil
    }

    func day(_ date: Date) -> ChatDay {
        if let gregorianZone, let civil = ChatDay.civil(date, in: gregorianZone) { return civil }
        let parts = calendar.dateComponents([.year, .month, .day], from: date)
        return ChatDay(year: parts.year ?? 0, month: parts.month ?? 1, day: parts.day ?? 1)
    }
}

/// Every word the calendar says, on every client.
public enum ChatCalendarWords {
    public static var calendar: String { Localized.text("Calendar") }
    public static var list: String { Localized.text("List") }
    public static var today: String { Localized.text("Today") }
    public static var showInCalendar: String { Localized.text("Show in Calendar") }
    public static var showDay: String { Localized.text("Show Day") }
    public static var selectThese: String { Localized.text("Select These Chats") }
    public static var copyAsList: String { Localized.text("Copy as List") }
    public static var openInSplits: String { Localized.text("Open All in Splits") }
    public static var fewer: String { Localized.text("Fewer") }
    public static var more: String { Localized.text("More") }
    public static var previousMonth: String { Localized.text("Previous month") }
    public static var nextMonth: String { Localized.text("Next month") }
    public static var previousYear: String { Localized.text("Previous year") }
    public static var nextYear: String { Localized.text("Next year") }
    public static var dayHint: String { Localized.text("Shows the day's chats") }
    public static var monthHint: String { Localized.text("Shows the month's chats") }

    /// "Show November".
    public static func show(_ month: ChatMonth, calendar: Calendar = .current) -> String {
        Localized.text("Show %@", monthName(month, calendar: calendar))
    }

    /// "Mark 2 as Read".
    public static func markRead(_ count: Int) -> String {
        Localized.text("Mark %@ as Read", ChatListStatus.count(count))
    }

    /// "All of November".
    public static func allOf(_ month: ChatMonth, calendar: Calendar = .current) -> String {
        Localized.text("All of %@", monthName(month, calendar: calendar))
    }

    /// "began 10:16", the age column of a row on the day it began.
    public static func began(_ time: String) -> String { Localized.text("began %@", time) }

    public static func chats(_ count: Int) -> String {
        count == 1 ? Localized.text("1 chat") : Localized.text("%@ chats", ChatListStatus.count(count))
    }

    /// The clock in the person's own form: 17:42, or 5:42 PM.
    public static func clock(calendar: Calendar) -> DateFormatter {
        let formatter = DateFormatter()
        formatter.calendar = calendar
        formatter.timeZone = calendar.timeZone
        formatter.locale = calendar.locale ?? .current
        formatter.dateStyle = .none
        formatter.timeStyle = .short
        return formatter
    }

    /// `date` in the locale's own form of `template`. A year of tooltips asks for some four hundred
    /// dates a draw, and a formatter costs more to make than to use, so each template keeps one per
    /// calendar, used under a lock because the walk that files the rows runs on a worker.
    private static func format(_ template: String, _ date: Date, calendar: Calendar) -> String {
        let locale = calendar.locale ?? .current
        let key = "\(template)|\(locale.identifier)|\(calendar.identifier)|\(calendar.timeZone.identifier)|\(calendar.firstWeekday)"
        return formatters.withLock { cache in
            if let formatter = cache[key] { return formatter.string(from: date) }
            let formatter = DateFormatter()
            formatter.calendar = calendar
            formatter.timeZone = calendar.timeZone
            formatter.locale = locale
            formatter.setLocalizedDateFormatFromTemplate(template)
            cache[key] = formatter
            return formatter.string(from: date)
        }
    }

    private static let formatters = CalendarFormatters()

    /// "Monday 23 November", with the year when it is not this year's.
    public static func day(_ day: ChatDay, now: Date = Date(), calendar: Calendar = .current) -> String {
        let thisYear = calendar.component(.year, from: now)
        return format(day.year == thisYear ? "EEEEdMMMM" : "EEEEdMMMMy", day.start(in: calendar), calendar: calendar)
    }

    /// "Monday 23 November 2026", always with the year, for words that leave the app.
    public static func fullDay(_ day: ChatDay, calendar: Calendar = .current) -> String {
        format("EEEEdMMMMy", day.start(in: calendar), calendar: calendar)
    }

    /// The heading over a day's rows, in the capitals every filed heading wears: "MON 23 NOV",
    /// short enough to sit beside the heading's count and its All of <month> on a phone, with the
    /// year left to the calendar above it.
    public static func heading(_ day: ChatDay, calendar: Calendar = .current) -> String {
        format("EEEdMMM", day.start(in: calendar), calendar: calendar).uppercased(with: calendar.locale ?? .current)
    }

    public static func monthName(_ month: ChatMonth, calendar: Calendar = .current) -> String {
        format("LLLL", month.start(in: calendar), calendar: calendar)
    }

    public static func shortMonthName(_ month: ChatMonth, calendar: Calendar = .current) -> String {
        format("LLL", month.start(in: calendar), calendar: calendar)
    }

    /// "November 2026".
    public static func monthTitle(_ month: ChatMonth, calendar: Calendar = .current) -> String {
        format("LLLLy", month.start(in: calendar), calendar: calendar)
    }

    /// The year as the calendar numbers it.
    public static func yearTitle(_ year: Int, calendar: Calendar = .current) -> String {
        let start = calendar.date(from: DateComponents(year: year, month: 1, day: 1)) ?? Date()
        return format("y", start, calendar: calendar)
    }

    /// What a screen reader hears for a day cell: "Monday 23 November, 6 chats, 2 unread, 1 waiting".
    public static func spoken(
        _ day: ChatDay, facts: ChatCalendarTally.Day, isToday: Bool, now: Date = Date(),
        calendar: Calendar = .current
    ) -> String {
        var parts = [Self.day(day, now: now, calendar: calendar)]
        if isToday { parts.insert(today, at: 0) }
        parts.append(facts.chats == 0 ? Localized.text("No chats") : chats(facts.chats))
        if facts.unread > 0 { parts.append(Localized.text("%@ unread", ChatListStatus.count(facts.unread))) }
        if facts.needsYou > 0 { parts.append(Localized.text("%@ waiting", ChatListStatus.count(facts.needsYou))) }
        return parts.joined(separator: ", ")
    }

    /// A hovered day's tip: "Thursday 26 November · 5 chats · 1 unread".
    public static func tip(
        _ day: ChatDay, facts: ChatCalendarTally.Day, now: Date = Date(), calendar: Calendar = .current
    ) -> String {
        var parts = [Self.day(day, now: now, calendar: calendar)]
        parts.append(facts.chats == 0 ? Localized.text("No chats") : chats(facts.chats))
        if facts.unread > 0 { parts.append(Localized.text("%@ unread", ChatListStatus.count(facts.unread))) }
        if facts.needsYou > 0 { parts.append(Localized.text("%@ waiting", ChatListStatus.count(facts.needsYou))) }
        return parts.joined(separator: " · ")
    }

    /// A month in Year, said: "November, 135 chats on 21 days".
    public static func spoken(_ month: ChatMonth, span: ChatCalendarTally.Span, calendar: Calendar = .current)
        -> String
    {
        let name = monthName(month, calendar: calendar)
        guard span.chats > 0 else { return Localized.text("%@, no chats", name) }
        return Localized.text(
            "%@, %@ on %@", name, chats(span.chats),
            span.days == 1 ? Localized.text("1 day") : Localized.text("%@ days", ChatListStatus.count(span.days)))
    }

    /// The header of a month's menu: "October · 201 chats on 26 days".
    public static func monthLine(_ month: ChatMonth, span: ChatCalendarTally.Span, calendar: Calendar = .current)
        -> String
    {
        let name = monthName(month, calendar: calendar)
        guard span.chats > 0 else { return name }
        let days = span.days == 1 ? Localized.text("1 day") : Localized.text("%@ days", ChatListStatus.count(span.days))
        return Localized.text("%@ · %@ on %@", name, chats(span.chats), days)
    }

    /// A year's facts in one line: "1,191 chats on 270 days · busiest Fri 16 Oct with 22 · longest
    /// run 27 days".
    public static func yearLine(_ facts: ChatCalendarTally.YearFacts, calendar: Calendar = .current) -> String {
        guard facts.chats > 0 else { return Localized.text("No chats this year") }
        var parts = [
            Localized.text(
                "%@ on %@", chats(facts.chats),
                facts.days == 1 ? Localized.text("1 day") : Localized.text("%@ days", ChatListStatus.count(facts.days)))
        ]
        if let busiest = facts.busiest, facts.busiestChats > 1 {
            let when = format("EEEdMMM", busiest.start(in: calendar), calendar: calendar)
            parts.append(Localized.text("busiest %@ with %@", when, ChatListStatus.count(facts.busiestChats)))
        }
        if facts.longestRun > 1 {
            parts.append(Localized.text("longest run %@ days", ChatListStatus.count(facts.longestRun)))
        }
        return parts.joined(separator: " · ")
    }

    /// What an empty day or month says, naming it so an empty list never reads as chats that went.
    public static func empty(_ focus: ChatCalendarFocus, now: Date = Date(), calendar: Calendar = .current) -> String {
        if let day = focus.day { return Localized.text("No chats on %@", Self.day(day, now: now, calendar: calendar)) }
        return Localized.text("No chats in %@", monthTitle(focus.month, calendar: calendar))
    }

    /// Plain text a chat app or a stand-up note takes as it is: the date, then a line per chat
    /// with its project and machine.
    public static func copyList(
        title: String, rows: [SessionRowModel]
    ) -> String {
        var lines = [title]
        for row in rows {
            let place = [row.project, row.serverName].compactMap { $0 }.joined(separator: " · ")
            lines.append(place.isEmpty ? "• \(row.title)" : "• \(row.title) — \(place)")
        }
        return lines.joined(separator: "\n")
    }

    /// The rows of several days as one text, a day's title over each.
    public static func copyList(
        sections: [(ChatListSection, [SessionRowModel])], calendar: Calendar = .current
    ) -> String {
        sections.compactMap { section, rows -> String? in
            guard case .day(let day) = section, !rows.isEmpty else { return nil }
            return copyList(title: fullDay(day, calendar: calendar), rows: rows)
        }.joined(separator: "\n\n")
    }
}

/// The calendar's date formatters, one per template and calendar, shared under a lock.
final class CalendarFormatters: @unchecked Sendable {
    private let lock = NSLock()
    private var cache: [String: DateFormatter] = [:]

    func withLock<T>(_ body: (inout [String: DateFormatter]) -> T) -> T {
        lock.lock()
        defer { lock.unlock() }
        return body(&cache)
    }
}
