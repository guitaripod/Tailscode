import Foundation

/// What a page of the Journal covers: one day, or the seven days of a week.
public enum JournalSpan: Hashable, Sendable {
    case day(ChatDay)
    /// The week that starts on this day.
    case week(ChatDay)

    /// How far back a page may be asked for. A server holds every change it has seen, but answers
    /// with the newest few thousand, so a page older than this would be counted short.
    public static let reach = 56

    public static func today(now: Date = Date(), calendar: Calendar = .journal) -> JournalSpan {
        .day(ChatDay(now, calendar: calendar))
    }

    /// The week `day` is in, from the first day of the week where the person lives.
    public static func week(of day: ChatDay, calendar: Calendar = .journal) -> JournalSpan {
        let weekday = calendar.component(.weekday, from: day.start(in: calendar))
        return .week(day.adding(days: -((weekday - calendar.firstWeekday + 7) % 7), calendar: calendar))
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

    /// Whether there is a page there: nothing after today, and nothing past the reach.
    public func isWithinReach(now: Date = Date(), calendar: Calendar = .journal) -> Bool {
        let today = ChatDay(now, calendar: calendar)
        return first <= today && first >= today.adding(days: -Self.reach, calendar: calendar)
    }

    /// The same moment seen the other way: the week around a day, or the last day of a week that
    /// has been lived.
    public func turned(now: Date = Date(), calendar: Calendar = .journal) -> JournalSpan {
        switch self {
        case .day(let day): .week(of: day, calendar: calendar)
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
