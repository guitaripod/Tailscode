import CodingAgentKit
import Foundation
import Testing

@testable import TailscodeCore

@Suite("Chat calendar")
struct ChatCalendarTests {
    private var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        calendar.locale = Locale(identifier: "en_GB")
        calendar.firstWeekday = 2
        return calendar
    }

    /// Monday 7 December 2026, 15:30 UTC.
    private var now: Date { at(2026, 12, 7, 15, 30) }

    private func at(_ year: Int, _ month: Int, _ day: Int, _ hour: Int = 12, _ minute: Int = 0) -> Date {
        calendar.date(from: DateComponents(year: year, month: month, day: day, hour: hour, minute: minute))!
    }

    private func row(
        _ id: String, began: Date, moved: Date, unread: Bool = false, presence: SessionPresence = .unobserved
    ) -> SessionRowModel {
        let entry = SessionEntry(
            profileID: "one", profileName: "studio", host: "studio", backendType: .claudeCode,
            session: AgentSession(
                id: id, agentType: .claudeCode, title: "chat \(id)", directory: "/work/\(id)",
                createdAt: began, updatedAt: moved))
        return SessionRowModel(
            entry: entry, unreachable: false, unread: unread, saved: false, presence: presence,
            observedAt: now, now: now)
    }

    @Test("A month lays its days out from the person's first weekday")
    func monthLayout() {
        let november = ChatMonth(year: 2026, month: 11)
        let layout = november.layout(calendar: calendar)
        #expect(layout.leading == 6, "1 November 2026 is a Sunday, the last column of a Monday week")
        #expect(layout.days == 30)
        #expect(layout.weeks == 6)
        #expect(layout.day(atCell: 6) == ChatDay(year: 2026, month: 11, day: 1))
        #expect(layout.day(atCell: 5) == nil)
        #expect(layout.cell(of: ChatDay(year: 2026, month: 11, day: 23)) == 28)
        var sunday = calendar
        sunday.firstWeekday = 1
        #expect(november.layout(calendar: sunday).leading == 0)
        #expect(ChatMonthLayout.weekdayInitials(calendar: calendar).first == "M")
        #expect(ChatMonthLayout.weekdayInitials(calendar: sunday).first == "S")
        #expect(ChatMonth(year: 2027, month: 2).layout(calendar: calendar).weeks == 4, "February 2027 starts on a Monday")
    }

    @Test("A chat is on the day it began and the day it last moved, once each")
    func membership() {
        let same = row("a", began: at(2026, 11, 23, 9), moved: at(2026, 11, 23, 17))
        let spans = row("b", began: at(2026, 11, 20, 10), moved: at(2026, 11, 24, 11))
        #expect(ChatCalendarFiling.days(of: same.entry, calendar: calendar) == [ChatDay(year: 2026, month: 11, day: 23)])
        #expect(
            ChatCalendarFiling.days(of: spans.entry, calendar: calendar)
                == [ChatDay(year: 2026, month: 11, day: 24), ChatDay(year: 2026, month: 11, day: 20)])
    }

    @Test("The tally counts chats once a day, once a month and once a year, with the marks")
    func tally() {
        let rows = [
            row("a", began: at(2026, 11, 23, 9), moved: at(2026, 11, 23, 17), unread: true),
            row("b", began: at(2026, 11, 20, 10), moved: at(2026, 11, 23, 11)),
            row("c", began: at(2026, 10, 30), moved: at(2026, 11, 2), presence: .awaitingApproval),
            row("d", began: at(2025, 12, 30), moved: at(2026, 1, 2)),
        ]
        let tally = ChatCalendarFiling.tally(rows, now: now, calendar: calendar)
        let day23 = tally.facts(ChatDay(year: 2026, month: 11, day: 23))
        #expect(day23.chats == 2)
        #expect(day23.unread == 1)
        #expect(day23.mark == .unread)
        #expect(tally.facts(ChatDay(year: 2026, month: 11, day: 2)).mark == .needsYou)
        #expect(tally.span(ChatMonth(year: 2026, month: 11)).chats == 3)
        #expect(tally.span(ChatMonth(year: 2026, month: 11)).days == 3)
        #expect(tally.span(ChatMonth(year: 2026, month: 11)).unread == 1)
        #expect(tally.span(year: 2026).chats == 4)
        #expect(tally.span(year: 2025).chats == 1)
        #expect(tally.bounds.first == ChatMonth(year: 2025, month: 12))
        #expect(tally.bounds.last == ChatMonth(year: 2026, month: 12))
        #expect(tally.activeYears == [2026, 2025])
        #expect(tally.latestDay(in: ChatMonth(year: 2026, month: 11)) == ChatDay(year: 2026, month: 11, day: 23))
    }

    @Test("A clock that ran ahead files the chat under today")
    func futureIsToday() {
        let ahead = row("a", began: at(2026, 12, 9), moved: at(2026, 12, 10))
        let tally = ChatCalendarFiling.tally([ahead], now: now, calendar: calendar)
        #expect(tally.facts(ChatDay(year: 2026, month: 12, day: 7)).chats == 1)
        #expect(tally.days.count == 1)
    }

    @Test("The tint is cut at the quartiles of the days that had chats, and keeps rising")
    func levels() {
        #expect(ChatCalendarFiling.cuts([1, 2, 3, 4, 5, 6, 7, 8]) == [3, 5, 7])
        let flat = ChatCalendarFiling.cuts([1, 1, 1, 1, 2])
        #expect(flat[0] < flat[1] || flat[1] == 2)
        #expect(ChatCalendarTally.level(0, cuts: [3, 5, 7]) == 0)
        #expect(ChatCalendarTally.level(1, cuts: [3, 5, 7]) == 1)
        #expect(ChatCalendarTally.level(4, cuts: [3, 5, 7]) == 2)
        #expect(ChatCalendarTally.level(7, cuts: [3, 5, 7]) == 3)
        #expect(ChatCalendarTally.level(40, cuts: [3, 5, 7]) == 4)
        #expect(ChatCalendarFiling.cuts([]) == [1, 1, 1])
    }

    @Test("A chosen day lists every chat on it, stamped with the clock that put it there")
    func dayRows() {
        let rows = [
            row("late", began: at(2026, 11, 23, 9), moved: at(2026, 11, 23, 17, 42)),
            row("early", began: at(2026, 11, 22, 8), moved: at(2026, 11, 23, 11, 40)),
            row("began", began: at(2026, 11, 23, 10, 16), moved: at(2026, 11, 26, 9)),
            row("other", began: at(2026, 11, 24), moved: at(2026, 11, 24)),
        ]
        let focus = ChatCalendarFocus.showing(ChatDay(year: 2026, month: 11, day: 23))
        let sections = ChatCalendarFiling.sections(rows, focus: focus, now: now, calendar: calendar)
        #expect(sections.count == 1)
        #expect(sections[0].0 == .day(ChatDay(year: 2026, month: 11, day: 23)))
        #expect(sections[0].1.map(\.entry.session.id) == ["late", "early", "began"])
        #expect(sections[0].1.map(\.figure) == ["17:42", "11:40", "began 10:16"])
        let oldest = ChatCalendarFiling.sections(
            rows, focus: focus, now: now, calendar: calendar, order: .oldestFirst)
        #expect(oldest[0].1.map(\.entry.session.id) == ["began", "early", "late"])
    }

    @Test("All of a month lists each chat once, under the last day it moved there")
    func monthRows() {
        let rows = [
            row("spans", began: at(2026, 11, 3), moved: at(2026, 11, 20)),
            row("into", began: at(2026, 10, 30), moved: at(2026, 11, 2)),
            row("out", began: at(2026, 11, 28, 14), moved: at(2026, 12, 2)),
            row("gone", began: at(2026, 9, 1), moved: at(2026, 9, 2)),
        ]
        let focus = ChatCalendarFocus(month: ChatMonth(year: 2026, month: 11))
        let sections = ChatCalendarFiling.sections(rows, focus: focus, now: now, calendar: calendar)
        let keys = sections.flatMap { $0.1.map(\.entry.session.id) }
        #expect(keys == ["out", "spans", "into"])
        #expect(Set(keys).count == keys.count, "no chat is two rows at once")
        #expect(sections.map(\.0.key) == ["d-2026-11-28", "d-2026-11-20", "d-2026-11-02"])
        #expect(sections[0].1[0].figure == "began 14:00")
        #expect(ChatCalendarFiling.sections(rows, focus: ChatCalendarFocus(mode: .year, month: focus.month), now: now, calendar: calendar).isEmpty)
    }

    @Test("Keys step a day, a month and a year inside the months that have chats")
    func steps() {
        let bounds = ChatCalendarBounds(
            first: ChatMonth(year: 2026, month: 3), today: ChatDay(year: 2026, month: 12, day: 7))
        let day = ChatCalendarFocus.showing(ChatDay(year: 2026, month: 11, day: 30))
        #expect(day.stepped(.nextDay, bounds: bounds, calendar: calendar).day == ChatDay(year: 2026, month: 12, day: 1))
        #expect(day.stepped(.nextDay, bounds: bounds, calendar: calendar).month == ChatMonth(year: 2026, month: 12))
        let today = ChatCalendarFocus.showing(ChatDay(year: 2026, month: 12, day: 7))
        #expect(today.stepped(.nextDay, bounds: bounds, calendar: calendar) == today, "never past today")
        #expect(today.stepped(.nextPage, bounds: bounds, calendar: calendar) == today)
        let back = today.stepped(.previousPage, bounds: bounds, calendar: calendar)
        #expect(back.day == ChatDay(year: 2026, month: 11, day: 7))
        let march31 = ChatCalendarFocus.showing(ChatDay(year: 2026, month: 3, day: 31))
        #expect(march31.stepped(.previousPage, bounds: bounds, calendar: calendar) == march31, "never before the first chat")
        let jan31 = ChatCalendarFocus.showing(ChatDay(year: 2026, month: 5, day: 31))
        #expect(jan31.stepped(.nextPage, bounds: bounds, calendar: calendar).day == ChatDay(year: 2026, month: 6, day: 30))
        let whole = ChatCalendarFocus(month: ChatMonth(year: 2026, month: 11))
        #expect(whole.stepped(.previousDay, bounds: bounds, calendar: calendar).day == ChatDay(year: 2026, month: 11, day: 30))
        #expect(whole.stepped(.nextDay, bounds: bounds, calendar: calendar).day == ChatDay(year: 2026, month: 11, day: 1))
        #expect(whole.stepped(.nextPage, bounds: bounds, calendar: calendar) == ChatCalendarFocus(month: ChatMonth(year: 2026, month: 12)))
        let year = whole.stepped(.toggleMode, bounds: bounds, calendar: calendar)
        #expect(year.mode == .year)
        #expect(year.stepped(.previousPage, bounds: bounds, calendar: calendar) == year, "2026 is the first year with chats")
        #expect(year.stepped(.nextDay, bounds: bounds, calendar: calendar) == year)
        #expect(year.stepped(.today, bounds: bounds, calendar: calendar) == today)
    }

    @Test("Arrows walk the days and the weeks of a month, and the months of a year")
    func arrows() {
        let bounds = ChatCalendarBounds(
            first: ChatMonth(year: 2026, month: 3), today: ChatDay(year: 2026, month: 12, day: 7))
        func moved(_ focus: ChatCalendarFocus, _ way: ChatCalendarKey.Way) -> ChatCalendarFocus {
            focus.moved(way, columns: 3, bounds: bounds, calendar: calendar)
        }
        let day = ChatCalendarFocus.showing(ChatDay(year: 2026, month: 11, day: 27))
        #expect(moved(day, .left).day == ChatDay(year: 2026, month: 11, day: 26))
        #expect(moved(day, .down) == .showing(ChatDay(year: 2026, month: 12, day: 4)))
        #expect(moved(moved(day, .down), .up) == day)
        #expect(moved(moved(day, .down), .down) == .showing(bounds.today), "a week past today is today")
        let first = ChatCalendarFocus.showing(ChatDay(year: 2026, month: 3, day: 2))
        #expect(moved(first, .up) == .showing(ChatDay(year: 2026, month: 3, day: 1)), "never before the first chat's month")
        let whole = ChatCalendarFocus(month: ChatMonth(year: 2026, month: 11))
        #expect(whole.standing(bounds: bounds, calendar: calendar) == ChatDay(year: 2026, month: 11, day: 30))
        #expect(moved(whole, .left).day == ChatDay(year: 2026, month: 11, day: 29))
        let now = ChatCalendarFocus(month: bounds.last)
        #expect(now.standing(bounds: bounds, calendar: calendar) == bounds.today)
        let year = ChatCalendarFocus(mode: .year, month: ChatMonth(year: 2026, month: 8))
        #expect(moved(year, .right).month == ChatMonth(year: 2026, month: 9))
        #expect(moved(year, .up).month == ChatMonth(year: 2026, month: 5))
        #expect(moved(moved(year, .up), .up).month == bounds.first)
        #expect(moved(moved(year, .down), .down).month == bounds.last)
        #expect(ChatCalendarKey.Way.allCases.allSatisfy { moved(year, $0).mode == .year })
    }

    @Test("The keys that move through a conversation walk the grid that has the keyboard")
    func keys() {
        #expect(ChatCalendarKey(keyval: 0xFF51) == .move(.left))
        #expect(ChatCalendarKey(keyval: Keymap.down) == .move(.down))
        #expect(ChatCalendarKey(keyval: 0x6A) == nil)
        #expect(ChatCalendarKey(KeyAction.scrollDown) == .move(.down))
        #expect(ChatCalendarKey(KeyAction.calendarStep(.nextDay)) == .move(.right))
        #expect(ChatCalendarKey(KeyAction.halfPageUp) == .step(.previousPage))
        #expect(ChatCalendarKey(KeyAction.openSelected) == .enter)
        #expect(ChatCalendarKey(KeyAction.newChat) == nil)
    }

    @Test("A heading opens the calendar where its rows are")
    func headings() {
        func open(_ bucket: RecentBucket) -> ChatCalendarFocus {
            ChatCalendarFocus.opening(bucket, now: now, calendar: calendar)
        }
        #expect(open(.today) == .showing(ChatDay(year: 2026, month: 12, day: 7)))
        #expect(open(.yesterday) == .showing(ChatDay(year: 2026, month: 12, day: 6)))
        #expect(open(.week) == ChatCalendarFocus(month: ChatMonth(year: 2026, month: 12)))
        #expect(open(.month) == ChatCalendarFocus(month: ChatMonth(year: 2026, month: 11)))
        #expect(open(.named(year: 2026, month: 10)) == ChatCalendarFocus(month: ChatMonth(year: 2026, month: 10)))
        #expect(open(.year(2025)).mode == .year)
        #expect(open(.year(2025)).month.year == 2025)
    }

    @Test("A year's facts: distinct chats, active days, busiest day and longest run")
    func yearFacts() {
        let rows = [
            row("a", began: at(2026, 11, 2), moved: at(2026, 11, 2)),
            row("b", began: at(2026, 11, 3), moved: at(2026, 11, 3)),
            row("c", began: at(2026, 11, 3), moved: at(2026, 11, 4)),
            row("d", began: at(2026, 11, 4), moved: at(2026, 11, 4)),
            row("e", began: at(2026, 11, 9), moved: at(2026, 11, 9)),
        ]
        let facts = ChatCalendarFiling.tally(rows, now: now, calendar: calendar).yearFacts(2026, calendar: calendar)
        #expect(facts.chats == 5)
        #expect(facts.days == 4)
        #expect(facts.longestRun == 3)
        #expect(facts.busiestChats == 2)
        #expect(facts.busiest == ChatDay(year: 2026, month: 11, day: 4), "a tie goes to the later day")
        let line = ChatCalendarWords.yearLine(facts, calendar: calendar)
        #expect(line.contains("5 chats on 4 days"))
        #expect(line.contains("longest run 3 days"))
    }

    @Test("Words: a day, its heading, its cell said aloud, and Copy as List")
    func words() {
        let day = ChatDay(year: 2026, month: 11, day: 23)
        #expect(ChatCalendarWords.day(day, now: now, calendar: calendar) == "Monday 23 November")
        let lastYear = ChatCalendarWords.day(ChatDay(year: 2025, month: 11, day: 24), now: now, calendar: calendar)
        #expect(lastYear.hasPrefix("Monday") && lastYear.contains("24 November") && lastYear.hasSuffix("2025"), "\(lastYear)")
        let heading = ChatCalendarWords.heading(day, calendar: calendar)
        #expect(heading.hasPrefix("MON") && heading.contains("23 NOV") && !heading.contains("2026"), "\(heading)")
        #expect(ChatCalendarWords.monthTitle(ChatMonth(year: 2026, month: 11), calendar: calendar) == "November 2026")
        let spoken = ChatCalendarWords.spoken(
            day, facts: ChatCalendarTally.Day(chats: 6, unread: 2, needsYou: 1), isToday: false, now: now,
            calendar: calendar)
        #expect(spoken == "Monday 23 November, 6 chats, 2 unread, 1 waiting")
        let rows = [row("a", began: at(2026, 11, 23), moved: at(2026, 11, 23))]
        let title = ChatCalendarWords.fullDay(day, calendar: calendar)
        #expect(title.contains("23 November") && title.hasSuffix("2026"), "\(title)")
        #expect(ChatCalendarWords.copyList(title: title, rows: rows) == title + "\n• chat a — a · studio")
        #expect(ChatListSection.day(day).key == "d-2026-11-23")
        #expect(SectionHeading(section: .day(day), rows: 3, fresh: 1).freshLabel == "1 new")
        #expect(SectionHeading(section: .day(day), rows: 3, fresh: 1).total == nil)
    }

    @Test("Filing two thousand chats a draw costs well under a frame")
    func cost() {
        var rows: [SessionRowModel] = []
        for index in 0..<2000 {
            let began = now.addingTimeInterval(-Double(index) * 4_000 - 7_200)
            rows.append(row("c\(index)", began: began, moved: began.addingTimeInterval(Double(index % 5) * 30_000)))
        }
        let spent = Bench.cheapest(of: 3) {
            let tally = ChatCalendarFiling.tally(rows, now: now, calendar: calendar)
            _ = ChatCalendarFiling.sections(
                rows, focus: ChatCalendarFocus(month: tally.bounds.last), now: now, calendar: calendar)
        }
        #expect(spent < .milliseconds(60), "debug build budget; release is a fraction")
    }

    @Test(
        "A Gregorian day by arithmetic is the calendar's own day in every zone, across midnights, leap days and clock changes",
        arguments: [
            "UTC", "Europe/Helsinki", "America/New_York", "America/St_Johns", "Asia/Kolkata", "Asia/Kathmandu",
            "Australia/Lord_Howe", "Pacific/Chatham", "Pacific/Kiritimati", "Pacific/Pago_Pago", "America/Santiago",
            "Africa/Casablanca",
        ])
    func civilDay(zone: String) {
        var gregorian = Calendar(identifier: .gregorian)
        gregorian.timeZone = TimeZone(identifier: zone)!
        var generator = CivilDayDice(seed: zone.utf8.reduce(7) { $0 &* 31 &+ UInt64($1) })
        var moments: [Double] = [0, -1, 86_399, 86_400, 951_782_400, 951_868_799, 4_107_542_400, -2_208_988_800]
        for _ in 0..<20_000 { moments.append(Double(generator.next() % 5_000_000_000) - 1_000_000_000 + Double(generator.next() % 1_000) / 1_000) }
        if let start = gregorian.date(from: DateComponents(year: 2026, month: 1, day: 1)) {
            var probe = start
            while probe < start.addingTimeInterval(2 * 366 * 86_400), let next = gregorian.timeZone.nextDaylightSavingTimeTransition(after: probe) {
                for offset in [-3_601.0, -1, -0.001, 0, 0.001, 1, 3_599, 3_601] { moments.append(next.timeIntervalSince1970 + offset) }
                probe = next
            }
        }
        for seconds in moments {
            let date = Date(timeIntervalSince1970: seconds)
            let parts = gregorian.dateComponents([.year, .month, .day], from: date)
            let expected = ChatDay(year: parts.year!, month: parts.month!, day: parts.day!)
            #expect(ChatDay(date, calendar: gregorian) == expected, "\(zone) at \(seconds)")
        }
    }

    @Test("The fixture fills more than a year, never runs ahead, and waits today")
    func fixture() {
        let rows = ChatCalendarFixture.models(now: now, calendar: calendar)
        #expect(rows == ChatCalendarFixture.models(now: now, calendar: calendar), "seeded")
        #expect(rows.count > 800)
        #expect(Set(rows.map(\.entry.session.id)).count == rows.count)
        #expect(rows.allSatisfy { $0.entry.session.createdAt <= $0.entry.session.updatedAt })
        #expect(rows.allSatisfy { $0.entry.session.updatedAt <= now })
        let tally = ChatCalendarFiling.tally(rows, now: now, calendar: calendar)
        #expect(tally.activeYears == [2026, 2025])
        #expect(tally.facts(ChatDay(now, calendar: calendar)).mark == .needsYou)
        #expect(Set(tally.days.keys.map { tally.level(of: $0) }) == [1, 2, 3, 4])
        #expect(tally.yearFacts(2026, calendar: calendar).longestRun > 5)
    }

    @Test("The fixture's past days are the same at any hour of today")
    func fixtureHourless() {
        let morning = calendar.startOfDay(for: now).addingTimeInterval(9 * 3600 + 30 * 60)
        let evening = calendar.startOfDay(for: now).addingTimeInterval(21 * 3600 + 15 * 60)
        let today = ChatDay(now, calendar: calendar)
        func past(_ at: Date) -> [String: [String]] {
            let rows = ChatCalendarFixture.models(now: at, calendar: calendar)
            return Dictionary(grouping: rows.filter { ChatDay($0.entry.session.createdAt, calendar: calendar) != today }) {
                ChatDay($0.entry.session.createdAt, calendar: calendar).key
            }.mapValues { $0.map(\.entry.session.id).sorted() }
        }
        #expect(past(morning) == past(evening))
    }

    @Test("The showcase day always has chats")
    func showcaseDayIsBusy() {
        for back in 0..<30 {
            let at = now.addingTimeInterval(Double(-back) * 86_400)
            let day = ChatCalendarFixture.showcaseDay(now: at, calendar: calendar)
            let chats = ChatCalendarFixture.models(now: at, calendar: calendar).filter {
                ChatDay($0.entry.session.createdAt, calendar: calendar) == day
            }
            #expect(chats.count >= 3)
        }
    }
}

private struct CivilDayDice {
    private var state: UInt64

    init(seed: UInt64) { state = seed }

    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var mixed = state
        mixed = (mixed ^ (mixed >> 30)) &* 0xBF58_476D_1CE4_E5B9
        mixed = (mixed ^ (mixed >> 27)) &* 0x94D0_49BB_1331_11EB
        return mixed ^ (mixed >> 31)
    }
}
