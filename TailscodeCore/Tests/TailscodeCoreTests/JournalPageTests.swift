import CodingAgentKit
import Foundation
import Testing

@testable import TailscodeCore

@Suite("A page of the Journal is counted from what the servers answered")
struct JournalPageTests {
    private typealias Fixtures = JournalFixtures

    @Test("changes go to the chat that made them, chats to the project they did most in, and a helper is nobody's chat")
    func counting() {
        let page = Fixtures.page(Fixtures.busy)
        #expect(page.chapters.map(\.name) == ["harbor", "atlas"])
        #expect(page.chapters.map(\.changes) == [4, 2])
        #expect(page.chapters[0].pieces.map(\.sessionID) == ["s1", "s2"])
        #expect(page.talks.map(\.sessionID) == ["s4"])
        #expect((page.changes, page.chats, page.files, page.unsent) == (6, 4, 5, 1))
        #expect(page.releases == ["v3.1"])
        #expect(page.piece("arch/s1")?.changes.map(\.hash) == ["a1", "a2", "a3"])
        #expect(page.lastMoved == nil)
    }

    @Test("a chat that worked in two projects stands in one and names the other")
    func twoProjects() {
        let page = Fixtures.page(
            JournalEvidence(commits: [
                Fixtures.entry("1", "One", at: Fixtures.at(9)), Fixtures.entry("2", "Two", at: Fixtures.at(10)),
                Fixtures.entry("3", "Three", at: Fixtures.at(11), project: "atlas"),
            ]))
        #expect(page.chapters.map(\.name) == ["harbor", "atlas"])
        #expect(page.chapters[0].pieces.first?.alsoIn == ["atlas"])
        #expect(page.chapters[1].pieces.isEmpty && page.chapters[1].changes == 1)
        #expect(page.chats == 1)
    }

    @Test("the day's edges: midnight belongs to the day it begins and the next one does not")
    func edges() {
        let page = Fixtures.page(
            JournalEvidence(commits: [
                Fixtures.entry("first", "First", at: Fixtures.at(0)), Fixtures.entry("before", "Before", at: Fixtures.at(-0.001)),
                Fixtures.entry("after", "After", at: Fixtures.at(24)),
            ]))
        #expect(page.pieces.flatMap(\.changes).map(\.hash) == ["first"])
        #expect(page.hours[0].changes == 1 && page.hours.count == 24)
    }

    @Test("what a chat is doing now is on today's page and on no other")
    func standing() {
        let today = Fixtures.page(Fixtures.busy)
        #expect(today.piece("arch/s2")?.standing == .waiting("Which iPad?"))
        #expect(today.piece("arch/s3")?.standing == .working)
        #expect(today.waiting.map(\.sessionID) == ["s2"])
        #expect(today.isLive && abs((today.lived ?? 0) - 14.5 / 24) < 0.001)
        let later = JournalGather.page(
            .day(Fixtures.today), from: Fixtures.busy, now: Fixtures.at(9, day: 2), calendar: Fixtures.calendar)
        #expect(later.pieces.allSatisfy { $0.standing == .done })
        #expect(!later.isLive && later.lived == nil)
    }

    @Test("a quiet day knows the last one that was not, whether it was changes or talk")
    func lastMoved() {
        let quiet = JournalSpan.day(Fixtures.today.adding(days: 3, calendar: Fixtures.calendar))
        let page = Fixtures.page(Fixtures.busy, quiet)
        #expect(page.isQuiet && page.lastMoved == Fixtures.today)
        let talked = JournalEvidence(chats: [Fixtures.chat("t", "Talk", from: Fixtures.at(3, day: 1), to: Fixtures.at(4, day: 1))])
        #expect(Fixtures.page(talked, quiet).lastMoved == Fixtures.today.adding(days: 1, calendar: Fixtures.calendar))
        #expect(Fixtures.page(JournalEvidence(), quiet).lastMoved == nil)
    }

    @Test("a week has seven days, each with its own count and the chat that did the most in it")
    func week() {
        let span = JournalSpan.week(of: Fixtures.today, now: Fixtures.now, calendar: Fixtures.calendar)
        let page = Fixtures.page(Fixtures.busy, span)
        #expect(page.days.count == 7 && page.hours.count == 168 && page.days.last?.day == Fixtures.today)
        let today = page.days.first { $0.day == Fixtures.today }
        #expect(today?.changes == 6 && today?.lead == "Tide charts" && today?.chats == 4)
        #expect(page.days.reduce(0) { $0 + $1.changes } == page.changes)
        #expect(page.days.count { $0.isAhead } == 0, "seven days that end today have none that is still to come")
    }

    @Test("a chat nobody named is called that, and one whose commits outlive it keeps its title")
    func titles() {
        let page = Fixtures.page(
            JournalEvidence(
                commits: [Fixtures.entry("1", "One", at: Fixtures.at(9), chat: "gone", title: "Kept in the ledger")],
                chats: [Fixtures.chat("blank", "", from: Fixtures.at(9), to: Fixtures.at(10))]))
        #expect(page.chapters[0].pieces[0].title == "Kept in the ledger")
        #expect(page.talks[0].title == JournalWords.untitled)
    }

    @Test("the servers' ledgers lay their turns over the hours, and one that cannot say leaves them")
    func tally() {
        let page = Fixtures.page(Fixtures.busy)
        var hours = [Int](repeating: 0, count: 24)
        hours[9] = 4
        let counted = JournalGather.page(page, with: JournalTally(hours: hours, figures: .init(turns: 4, tools: 7, estimateUSD: 2)))
        #expect(counted.hours[9].turns == 4 && counted.hours[9].changes == 2)
        #expect(counted.figures?.tools == 7)
        let mute = JournalGather.page(page, with: JournalTally(hours: [1, 2], figures: .init()))
        #expect(mute.hours == page.hours)
    }

    @Test("a day's hours are what the longer ledger has over the shorter, and machines add up")
    func ledgers() {
        let one = JournalTally(hours: [Int](repeating: 1, count: 24), figures: .init(turns: 24, tools: 2, estimateUSD: 1))
        let two = JournalTally(hours: nil, figures: .init(turns: 6, tools: 1, estimateUSD: 0.5))
        let sum = JournalSource.sum([one, two])
        #expect(sum?.hours?.reduce(0, +) == 24)
        #expect(sum?.figures == .init(turns: 30, tools: 3, estimateUSD: 1.5))
        #expect(JournalSource.sum([]) == nil)
    }

    @Test("no hour says more than its day, and none has turns before it has come")
    func honestHours() {
        func report(_ hours: [Int], turns: Int) -> UsageAnalyticsReport {
            UsageAnalyticsReport(
                since: Fixtures.now, generatedAt: Fixtures.now, days: 1,
                daily: [.init(day: Fixtures.today.key, costUSD: 1, tokens: .init(), turns: turns, toolCalls: 0, sessions: 1)],
                hourTurns: hours)
        }
        func tally(_ whole: [Int], less rest: [Int]? = nil, turns: Int) -> JournalTally {
            JournalSource.tally(
                report(whole, turns: turns), less: rest.map { report($0, turns: 0) }, of: [Fixtures.today.key], knowsHours: true)
        }
        let flat = [Int](repeating: 1, count: 24)
        #expect(tally(flat, turns: 24).hours == flat)
        #expect(tally(flat, turns: 20).hours == nil && tally(flat, turns: 20).figures.turns == 20)
        #expect(tally(flat.map { $0 * 3 }, less: flat.map { $0 * 2 }, turns: 24).hours == flat)
        let page = JournalGather.page(Fixtures.page(Fixtures.busy), with: tally(flat, turns: 24))
        #expect(page.hours.map(\.turns) == [Int](repeating: 1, count: 15) + [Int](repeating: 0, count: 9))
    }

    @Test("the demo's own ledger, which answers a month whatever it is asked, leaves the hours to the changes")
    func demoHours() async {
        let sources = [ShippedSearch.Source(profileID: "demo", name: "studio", backend: DemoWorld.claude)]
        let tally = await JournalSource.tally(.today(), sources: sources)
        #expect(tally != nil && tally?.hours == nil)
    }

    @Test("the span: seven days end today, steps stay in reach, and turning comes back")
    func spans() {
        let calendar = Fixtures.calendar
        let day = JournalSpan.day(Fixtures.today)
        guard case .week(let first) = day.turned(now: Fixtures.now, calendar: calendar) else { return #expect(Bool(false)) }
        #expect(first.adding(days: 6, calendar: calendar) == Fixtures.today)
        #expect(!JournalSpan.week(first).stepped(by: 1, calendar: calendar).isWithinReach(now: Fixtures.now, calendar: calendar))
        #expect(JournalSpan.week(first).turned(now: Fixtures.now, calendar: calendar) == day)
        #expect(day.isWithinReach(now: Fixtures.now, calendar: calendar))
        #expect(!day.stepped(by: 1, calendar: calendar).isWithinReach(now: Fixtures.now, calendar: calendar))
        #expect(day.stepped(by: -JournalSpan.reach, calendar: calendar).isWithinReach(now: Fixtures.now, calendar: calendar))
        #expect(!day.stepped(by: -JournalSpan.reach - 1, calendar: calendar).isWithinReach(now: Fixtures.now, calendar: calendar))
        #expect(JournalSpan.week(first).days(calendar: calendar).count == 7)
        #expect(day.key != JournalSpan.week(Fixtures.today).key)
    }

    @Test("every day is in one page of seven, and the page a day is in holds it, on any day of the calendar's week")
    func sevens() {
        let calendar = Fixtures.calendar
        for later in 0..<8 {
            let now = Fixtures.at(12, day: later)
            for back in 0...JournalSpan.reach {
                let day = ChatDay(now, calendar: calendar).adding(days: -back, calendar: calendar)
                let span = JournalSpan.week(of: day, now: now, calendar: calendar)
                #expect(span.days(calendar: calendar).contains(day) && span.isWithinReach(now: now, calendar: calendar))
                #expect(span.renewed(now: now, calendar: calendar) == span)
            }
            let before = JournalSpan.week(of: Fixtures.today, now: Fixtures.now, calendar: calendar)
            let renewed = before.renewed(now: now, calendar: calendar)
            #expect(renewed.days(calendar: calendar).contains(Fixtures.today))
        }
    }

    @Test("a long answer is asked for once in a while: what is new comes in front of it, and one with a server missing is not kept")
    func tail() {
        let ledger = { (hashes: [String], coverage: ShippedSearch.Coverage) in
            ShippedSearch.Index(
                entries: hashes.map { Fixtures.entry($0, "Change " + $0, at: Fixtures.at(Double($0) ?? 0)) },
                outcomes: [.init(profileID: "arch", name: "arch", coverage: coverage)])
        }
        let clock = MovingClock()
        let tail = JournalTail { clock.now }
        tail.keep(ledger(["1", "2", "3"], .read(complete: true)), from: Fixtures.at(0), of: ["arch"], isShort: false)
        #expect(tail.reaching(Fixtures.at(1), of: ["arch"])?.index.entries.count == 3)
        #expect(tail.reaching(Fixtures.at(-1), of: ["arch"]) == nil && tail.reaching(Fixtures.at(1), of: ["mac"]) == nil)
        let joined = JournalSource.joined(ledger(["3", "4"], .read(complete: true)), ledger(["1", "2", "3"], .read(complete: true)))
        #expect(joined.entries.map(\.commit.hash) == ["4", "3", "2", "1"])
        clock.now += JournalTail.holds
        #expect(tail.reaching(Fixtures.at(1), of: ["arch"]) == nil)
        tail.keep(ledger(["1"], .failed), from: Fixtures.at(0), of: ["arch"], isShort: false)
        #expect(tail.reaching(Fixtures.at(1), of: ["arch"]) == nil)
    }

    @Test("a day that loses or gains an hour keeps every hour of its page inside it")
    func summerTime() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/Helsinki") ?? .current
        for (month, day, long) in [(3, 28, 23.0), (10, 31, 25.0)] {
            let date = calendar.date(from: DateComponents(year: 2027, month: month, day: day, hour: 12)) ?? .distantPast
            let span = JournalSpan.day(ChatDay(date, calendar: calendar))
            let interval = span.interval(calendar: calendar)
            #expect(interval.duration == long * 3_600)
            let last = Fixtures.entry("x", "Last", at: interval.end.addingTimeInterval(-1))
            let page = JournalGather.page(span, from: JournalEvidence(commits: [last]), now: date, calendar: calendar)
            #expect(page.hours.count == 24 && page.hours[23].changes == 1)
        }
    }
}
