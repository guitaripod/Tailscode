import Foundation

/// What a page of the Journal covers: one day, or seven days in a row.
public enum JournalSpan: Hashable, Sendable {
    case day(ChatDay)
    /// The seven days that start on this one. The newest page of seven ends today, whatever the
    /// calendar calls a week: a calendar week that has only begun is a page of empty days.
    case week(ChatDay)

    /// How far back a page may be asked for. A server holds every change it has seen, but answers
    /// with the newest few thousand, so a page older than this would be counted short.
    public static let reach = 56

    public static func today(now: Date = Date(), calendar: Calendar = .journal) -> JournalSpan {
        .day(ChatDay(now, calendar: calendar))
    }

    /// The seven days `day` is in, counted back from today in sevens.
    public static func week(of day: ChatDay, now: Date = Date(), calendar: Calendar = .journal) -> JournalSpan {
        let today = ChatDay(now, calendar: calendar)
        let back = calendar.dateComponents([.day], from: day.start(in: calendar), to: today.start(in: calendar)).day ?? 0
        let pages = Int((Double(back) / 7).rounded(.down))
        return .week(today.adding(days: -(pages * 7 + 6), calendar: calendar))
    }

    /// The same page once midnight has passed: seven days end on another day than they did.
    public func renewed(now: Date = Date(), calendar: Calendar = .journal) -> JournalSpan {
        guard case .week(let day) = self else { return self }
        return .week(of: day.adding(days: 6, calendar: calendar), now: now, calendar: calendar)
    }

    public var isWeek: Bool {
        if case .week = self { return true }
        return false
    }

    public var first: ChatDay {
        switch self {
        case .day(let day), .week(let day): day
        }
    }

    public var dayCount: Int { isWeek ? 7 : 1 }

    /// The stable name a kept page is filed under.
    public var key: String { (isWeek ? "week-" : "") + first.key }

    public func days(calendar: Calendar = .journal) -> [ChatDay] {
        (0..<dayCount).map { first.adding(days: $0, calendar: calendar) }
    }

    /// From the first moment of its first day to the first moment after its last.
    public func interval(calendar: Calendar = .journal) -> DateInterval {
        let start = first.start(in: calendar)
        let end = first.adding(days: dayCount, calendar: calendar).start(in: calendar)
        return DateInterval(start: start, end: max(start, end))
    }

    public func stepped(by pages: Int, calendar: Calendar = .journal) -> JournalSpan {
        let day = first.adding(days: pages * dayCount, calendar: calendar)
        return isWeek ? .week(day) : .day(day)
    }

    /// Whether there is a page there: nothing that ends after today, and nothing past the reach.
    public func isWithinReach(now: Date = Date(), calendar: Calendar = .journal) -> Bool {
        let today = ChatDay(now, calendar: calendar)
        let last = first.adding(days: dayCount - 1, calendar: calendar)
        return last <= today && last >= today.adding(days: -Self.reach, calendar: calendar)
    }

    /// The same moment seen the other way: the seven days a day is in, or the last of seven.
    public func turned(now: Date = Date(), calendar: Calendar = .journal) -> JournalSpan {
        switch self {
        case .day(let day): .week(of: day, now: now, calendar: calendar)
        case .week(let day):
            .day(min(ChatDay(now, calendar: calendar), day.adding(days: 6, calendar: calendar)))
        }
    }
}

extension Calendar {
    /// The calendar the Journal keeps its days by: Gregorian, as every server writes them, in the
    /// person's own time zone and with their own first day of the week.
    public static var journal: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .current
        calendar.locale = .current
        calendar.firstWeekday = Calendar.current.firstWeekday
        return calendar
    }
}
