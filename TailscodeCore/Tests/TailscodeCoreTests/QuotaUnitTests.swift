import CodingAgentKit
import Foundation
import Testing

@testable import TailscodeCore

@Suite("A unit of the person's own")
struct QuotaUnitTests {
    private let gold = QuotaUnit(kind: .own, name: "Gold", symbol: "G", week: 10_000)

    private func gauge(
        _ fraction: Double, worth: Double? = nil, weeks: Double? = nil, used: Double? = nil, limit: Double? = nil
    ) -> UsageQuota.Gauge {
        UsageQuota.Gauge(
            key: "weekly_all", label: "Weekly · all models", fraction: fraction, resetsAt: nil, trustedReset: false,
            usedUSD: used, limitUSD: limit, worthUSD: worth, weeks: weeks)
    }

    /// The digits of an amount, whatever the machine's locale puts between them.
    private func bare(_ text: String) -> String {
        text.filter { $0.isASCII && ($0.isLetter || $0.isNumber || "/%<~$ ".contains($0)) }
    }

    @Test("Percent stays what it always was, and money a provider bills stays its own")
    func standard() {
        let unit = QuotaUnit.standard
        #expect(unit.amount(of: gauge(0.82)) == "82%" && unit.brief(of: gauge(0.82)) == "82%")
        #expect(unit.amount(of: gauge(0.4, used: 4, limit: 10)) == "$4.00 / $10.00")
        #expect(unit.brief(of: gauge(0.4, used: 4, limit: 10)) == "40%")
        #expect(unit.cost(5, weekUSD: 5000) == nil)
        #expect(QuotaUnit(showsLeft: true).amount(of: gauge(0.82)) == "18% left")
    }

    @Test("Money tells what is left to spend")
    func moneyCountsDown() {
        let money = QuotaUnit(kind: .money)
        #expect(money.amount(of: gauge(0.4, used: 4, limit: 10)) == "$6.00 left")
        #expect(money.brief(of: gauge(0.4, used: 4, limit: 10)) == "$6.00 left")
        #expect(money.amount(of: gauge(0.5, worth: 100)).hasSuffix(" left"))
        #expect(money.amount(of: gauge(0.75, worth: 100)).contains("25"))
    }

    @Test("A week is its share of the number the person gave, exactly, whether or not its worth is known")
    func weekIsExact() {
        #expect(bare(gold.amount(of: gauge(0.82, weeks: 1))) == "8200 / 10000 G")
        #expect(bare(gold.brief(of: gauge(0.82, weeks: 1))) == "8200 G")
        var left = gold
        left.showsLeft = true
        #expect(bare(left.amount(of: gauge(0.82, weeks: 1))) == "1800 G left")
        for percent in 0...100 {
            let shown = bare(gold.amount(of: gauge(Double(percent) / 100, weeks: 1)))
            #expect(shown == "\(percent * 100) / 10000 G")
        }
    }

    @Test("A turn and a week share one scale: every turn of a week adds up to the week")
    func oneScale() throws {
        let worth = 5450.0
        let turns = [0.12, 3.4, 812.5, 1204.08, 2.0]
        let spent = turns.reduce(0, +)
        let whole = try #require(gold.cost(spent, weekUSD: worth))
        #expect(bare(whole) == bare(gold.brief(of: gauge(spent / worth, weeks: 1))))
        #expect(bare(try #require(gold.cost(worth, weekUSD: worth))) == "10000 G")
        #expect(gold.cost(1, weekUSD: nil) == nil && gold.cost(1, weekUSD: 0) == nil)
    }

    @Test("Another window is counted by what it is worth, and one nobody can price stays a percent")
    func otherWindows() {
        #expect(bare(gold.amount(of: gauge(0.5, worth: 1090, weeks: 0.2))) == "1000 / 2000 G")
        #expect(gold.amount(of: gauge(0.5)) == "50%")
        let money = QuotaUnit(kind: .money)
        #expect(money.amount(of: gauge(0.5)) == "50% left")
        #expect(money.amount(of: gauge(0.4, used: 4, limit: 10)) == "$6.00 left")
        #expect(bare(money.amount(of: gauge(0.5, worth: 1000, weeks: 1))).hasPrefix("~"))
    }

    @Test("Small amounts keep two digits that mean something, and nothing that cost reads as free")
    func precision() throws {
        let fuel = QuotaUnit(kind: .own, name: "Fuel", symbol: "L", week: 60)
        func cost(_ usd: Double) throws -> String { try #require(fuel.cost(usd, weekUSD: 6000)) }
        let point = Locale.current.decimalSeparator ?? "."
        #expect(try cost(0) == "0 L")
        #expect(try cost(0.01) == "<0\(point)001 L")
        #expect(try cost(5.5) == "0\(point)055 L")
        #expect(try cost(123) == "1\(point)23 L")
        #expect(try cost(1234) == "12\(point)3 L")
        #expect(fuel.amount(of: gauge(0.82, weeks: 1)) == "49\(point)2 / 60 L")
    }

    @Test("A long number is cut to what a ring can hold")
    func short() {
        let point = Locale.current.decimalSeparator ?? "."
        let huge = QuotaUnit(kind: .own, name: "Points", symbol: "", week: 2_500_000)
        #expect(huge.brief(of: gauge(0.5, weeks: 1)) == "1\(point)3M Points")
        #expect(huge.brief(of: gauge(0.005, weeks: 1)) == "12\(point)5k Points")
    }

    @Test("The share of a week is written as a percent")
    func share() throws {
        let share = QuotaUnit(kind: .own, name: "Share", symbol: "%", week: 100)
        let point = Locale.current.decimalSeparator ?? "."
        #expect(share.amount(of: gauge(0.82, weeks: 1)) == "82%")
        #expect(try #require(share.cost(2, weekUSD: 5000)) == "0\(point)04%")
    }

    @Test("What is typed is made drawable, and a unit with no name at all is none")
    func settled() throws {
        let odd = QuotaUnit(kind: .own, name: "  Very   long name that goes on and on ", symbol: " a b c d e f ", week: -.infinity)
        #expect(odd.settled.name == "Very long name that " && odd.settled.symbol == "abcd" && odd.settled.week == 10_000)
        #expect(QuotaUnit(kind: .own, name: " ", symbol: "").settled.kind == .percent)
        #expect(QuotaUnit(kind: .own, name: "x", week: 0).settled.week == 1)
        let later = Data(#"{"kind":"barter","name":"Gold","symbol":"G","week":5}"#.utf8)
        let read = try JSONDecoder().decode(QuotaUnit.self, from: later)
        #expect(read.kind == .percent && read.name == "Gold" && read.week == 5)
        for preset in QuotaUnit.presets { #expect(preset.settled == preset) }
    }

    @Test("The unit follows the devices, outlives icons set back, and a device that chose later wins")
    func shared() {
        var one = MarkLookLedger()
        one.record(unit: gold, now: Date(timeIntervalSince1970: 100))
        #expect(one.unit == gold && one.looks.isAutomatic)
        var looks = MarkLooks()
        looks.set(MarkChoice(mark: .kiro), for: .house(.claude))
        one.record(from: .automatic, to: looks)
        one.record(from: looks, to: .automatic)
        #expect(one.unit == gold && one.looks.isAutomatic)
        var other = MarkLookLedger()
        other.record(unit: QuotaUnit(kind: .money), now: Date(timeIntervalSince1970: 200))
        other.choices.merge(one.choices)
        one.choices.merge(other.choices)
        #expect(other.unit.kind == .money && one.unit.kind == .money)
        one.record(unit: .standard)
        #expect(one.unit == .standard)
    }
}

@Suite("What a full window is worth")
struct QuotaWorthTests {
    private let now = Date(timeIntervalSince1970: 1_798_512_000)
    private let day = 86_400.0

    private func week(
        _ fraction: Double, spent: Double? = nil, resetsIn: Double = 2.5 * 86_400, since: Date? = nil,
        label: String = "Weekly · all models"
    ) -> UsageQuota.Gauge {
        UsageQuota.Gauge(
            key: label, label: label, fraction: fraction, resetsAt: now.addingTimeInterval(resetsIn), trustedReset: true,
            spentUSD: spent, spentSince: since)
    }

    private func claude(
        _ gauges: [UsageQuota.Gauge], by machine: String?, plan: String = "Ultra", live: Bool = true,
        spend: [UsageQuota.Spend]? = nil, account: String = "acct"
    ) -> UsageQuota {
        UsageQuota(
            providerName: "Claude", subtitle: plan, source: "", live: live, gauges: gauges, details: [],
            accountID: live ? account : nil, spentBy: machine, spend: spend)
    }

    @discardableResult
    private func note(_ reports: [(String, UsageQuota)], in book: inout QuotaWorthBook, at: Date? = nil) -> [QuotaHolding] {
        let at = at ?? now
        let holdings = QuotaRollup.account(from: reports, now: at, book: book)
        book.note(reports, holdings: holdings, now: at)
        return QuotaRollup.account(from: reports, now: at, book: book)
    }

    @Test("The machines' parts add up, and one reached by two addresses counts once")
    func addsUp() throws {
        var book = QuotaWorthBook()
        let holdings = note(
            [
                ("arch", claude([week(0.5, spent: 2000)], by: "a")), ("arch-lan", claude([week(0.5, spent: 2000)], by: "a")),
                ("mac", claude([week(0.5, spent: 725)], by: "m")),
            ], in: &book)
        #expect(book.weekUSD == 5450)
        #expect(holdings[0].gauges[0].worthUSD == 5450 && holdings[0].gauges[0].weeks == 1)
    }

    @Test("A machine asleep keeps the part it last gave, and one too old to count holds the worth back")
    func machinesMissing() {
        var book = QuotaWorthBook()
        note([("arch", claude([week(0.5, spent: 2000)], by: "a")), ("mac", claude([week(0.5, spent: 700)], by: "m"))], in: &book)
        note([("arch", claude([week(0.6, spent: 2540)], by: "a"))], in: &book)
        #expect(abs((book.weekUSD ?? 0) - 5400) < 1e-6)
        var old = QuotaWorthBook()
        note([("arch", claude([week(0.5, spent: 2000)], by: "a")), ("mac", claude([week(0.5)], by: nil))], in: &old)
        #expect(old.weekUSD == nil)
        note([("arch", claude([week(0.5, spent: 2000)], by: "a")), ("mac", claude([week(0.5, spent: 700)], by: "m"))], in: &old)
        #expect(old.weekUSD == 5400)
    }

    @Test("A machine with no sign-in hands over its table, laid over the window another one read")
    func tables() {
        let opened = now.addingTimeInterval(-4.5 * day)
        let at = Int(opened.timeIntervalSince1970)
        let spend = [
            UsageQuota.Spend(model: "claude-opus-5-6", at: [at - 3600, at, at + 7200], usd: [900, 400, 200]),
            UsageQuota.Spend(model: "claude-fable-5-2", at: [at + 300], usd: [100]),
        ]
        var book = QuotaWorthBook()
        let holdings = note(
            [
                ("arch", claude([week(0.5, spent: 2000), week(0.5, spent: 300, label: "Weekly · Fable")], by: "a")),
                ("mac", claude([], by: "m", live: false, spend: spend)),
            ], in: &book)
        #expect(book.weekUSD == 5400)
        let fable = holdings[0].gauges.first { $0.label.hasSuffix("Fable") }
        #expect(fable?.worthUSD == 800 && abs((fable?.weeks ?? 0) - 800.0 / 5400) < 1e-9)
    }

    @Test("The start of a week says nothing by itself, and the week before it speaks")
    func newWeek() {
        var book = QuotaWorthBook()
        note([("arch", claude([week(0.09, spent: 450)], by: "a"))], in: &book)
        #expect(book.weekUSD == nil)
        note([("arch", claude([week(0.1, spent: 560)], by: "a"))], in: &book)
        #expect(book.weekUSD == 5600)
        note([("arch", claude([week(0.9, spent: 4905)], by: "a"))], in: &book)
        #expect(book.weekUSD == 5450)
        let later = now.addingTimeInterval(3 * day)
        note([("arch", claude([week(0.01, spent: 90, resetsIn: 9.5 * day)], by: "a"))], in: &book, at: later)
        #expect(book.weekUSD == 5450)
        note([("arch", claude([week(0.5, spent: 2600, resetsIn: 9.5 * day)], by: "a"))], in: &book, at: later)
        #expect(book.weekUSD == 5450)
        note([("arch", claude([week(0.5, spent: 2800, resetsIn: 9.5 * day)], by: "a"))], in: &book, at: later)
        #expect(book.weekUSD == 5600)
    }

    @Test("A week reset early starts over, and a machine asleep since before it is owed again")
    func earlyReset() {
        var book = QuotaWorthBook()
        note([("arch", claude([week(0.5, spent: 2000)], by: "a")), ("mac", claude([week(0.5, spent: 700)], by: "m"))], in: &book)
        note([("arch", claude([week(0.3, spent: 1500, since: now.addingTimeInterval(-day))], by: "a"))], in: &book)
        #expect(book.weekUSD == 5400)
        note(
            [
                ("arch", claude([week(0.3, spent: 1500, since: now.addingTimeInterval(-day))], by: "a")),
                ("mac", claude([week(0.3, spent: 150, since: now.addingTimeInterval(-day))], by: "m")),
            ], in: &book)
        #expect(book.weekUSD == 5500)
    }

    @Test("Another plan starts anew, and a plan sold in money needs no learning")
    func plans() {
        var book = QuotaWorthBook()
        note([("arch", claude([week(0.5, spent: 2725)], by: "a"))], in: &book)
        note([("arch", claude([week(0.5, spent: 500)], by: "a", plan: "Pro"))], in: &book)
        #expect(book.weekUSD == 1000)
        var go = QuotaWorthBook()
        let sold = UsageQuota(
            providerName: "OpenCode Go", subtitle: "", source: "", live: true,
            gauges: [
                UsageQuota.Gauge(
                    key: "weekly", label: "Weekly", fraction: 0.1, resetsAt: now.addingTimeInterval(day), trustedReset: true,
                    usedUSD: 3, limitUSD: 30),
            ], details: [])
        let holdings = note([("arch", sold)], in: &go)
        #expect(go.weekUSD == 30 && holdings[0].gauges[0].weeks == 1)
        let both = note([("arch", sold), ("arch", claude([week(0.5, spent: 1500)], by: "a"))], in: &go)
        #expect(go.weekUSD == 3000)
        #expect(both.first { $0.providerName == "OpenCode Go" }?.gauges[0].weeks == 0.01)
    }

    @Test("A week nobody has priced is still the week, and a reading that lost its account finds it")
    func unpricedAndNameless() throws {
        var book = QuotaWorthBook()
        let holdings = note([("arch", claude([week(0.12)], by: nil))], in: &book)
        #expect(holdings[0].gauges[0].weeks == 1 && holdings[0].gauges[0].worthUSD == nil)
        note([("arch", claude([week(0.5, spent: 2725)], by: "a"))], in: &book)
        note([("arch", claude([week(0.5, spent: 2725)], by: "a"))], in: &book)
        let copy = try JSONDecoder().decode(QuotaWorthBook.self, from: JSONEncoder().encode(book))
        #expect(copy == book)
        let bare = UsageQuota(providerName: "Claude", subtitle: "", source: "", live: false, gauges: [week(0.5)], details: [])
        #expect(copy.price(bare, holding: "claude").gauges[0].weeks == 1)
    }

    @Test("An account nobody has used for two weeks stops being what costs are measured by")
    func oldAccount() {
        var book = QuotaWorthBook()
        note([("arch", claude([week(0.5, spent: 5000)], by: "a", account: "old"))], in: &book)
        let later = now.addingTimeInterval(15 * day)
        note([("arch", claude([week(0.5, spent: 500, resetsIn: 17 * day)], by: "a", account: "new"))], in: &book, at: later)
        #expect(book.weekUSD == 1000)
    }

    @Test("A worth learned moves the whole book once, never a balance")
    func balances() {
        var book = QuotaWorthBook()
        note([("arch", claude([week(0.5, spent: 2725)], by: "a"))], in: &book)
        let balance = UsageQuota.Gauge(
            key: "b", label: "Balance", fraction: 0, resetsAt: nil, trustedReset: false, usedUSD: 12)
        let priced = book.price(
            UsageQuota(providerName: "DeepSeek", subtitle: "", source: "", live: true, gauges: [balance], details: []),
            holding: "deepseek")
        #expect(priced.gauges[0] == balance)
    }
}

@Suite("The form a unit is made in")
struct QuotaUnitFormTests {
    @Test("Every entry of the list is the one it is picked as, and picking is undone by picking back")
    func picks() {
        var form = QuotaUnitForm(unit: .standard)
        #expect(form.selected == 0 && !form.isOwn)
        for index in form.options.indices {
            form.pick(index)
            #expect(form.selected == index, "\(form.options[index])")
        }
        #expect(form.isOwn)
        form.name("Stars")
        form.week(77)
        form.pick(0)
        #expect(!form.isOwn)
        form.pick(form.options.count - 1)
        #expect(form.unit.name == "Stars" && form.unit.week == 77)
        form.pick(2)
        form.week(5)
        #expect(form.selected == 2)
        form.pick(form.options.count - 1)
        #expect(form.unit.name == "Stars" && form.unit.week == 77)
    }

    @Test("A week is read the way the locale writes it")
    func weeks() {
        #expect(QuotaUnitForm.week(from: "10,000", locale: Locale(identifier: "en_US")) == 10_000)
        #expect(QuotaUnitForm.week(from: "10 000", locale: Locale(identifier: "fi_FI")) == 10_000)
        #expect(QuotaUnitForm.week(from: "7,5", locale: Locale(identifier: "fi_FI")) == 7.5)
        #expect(QuotaUnitForm.week(from: "10.000", locale: Locale(identifier: "de_DE")) == 10_000)
        #expect(QuotaUnitForm.week(from: "0") == nil && QuotaUnitForm.week(from: "many") == nil)
        #expect(QuotaUnitForm.week(from: "") == nil && QuotaUnitForm.week(from: "inf") == nil)
    }
}
