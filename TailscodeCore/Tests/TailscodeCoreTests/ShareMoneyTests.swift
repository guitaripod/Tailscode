import CodingAgentKit
import Foundation
import Testing
@testable import TailscodeCore

@Suite("Share money")
struct ShareMoneyTests {
    private static let moneyWords = ["estimate", "bill", "spent", "free", "unpriced", "no price"]

    private func share(_ analytics: UsageAnalytics) -> AnalyticsShare {
        AnalyticsShare(analytics, now: ShareFixtures.now, calendar: ShareFixtures.calendar)
    }

    private func leaks(in text: String) -> [String] {
        var found: [String] = []
        if text.contains("$") { found.append("$") }
        if text.contains("€") { found.append("€") }
        for word in Self.moneyWords
        where text.range(of: word, options: .caseInsensitive) != nil {
            found.append(word)
        }
        return found
    }

    private func text(of card: AnalyticsShare.Card) -> String {
        var parts = card.blocks.map(ShareTestSupport.dump)
        if let footer = card.footer {
            parts.append(footer.left)
            parts.append(footer.right)
        }
        return parts.joined(separator: "\n")
    }

    private func hiddenSelections(
        for analytics: UsageAnalytics, format: ShareFormat
    ) -> [(String, [ShareModule])] {
        var out: [(String, [ShareModule])] = [
            ("curated", format.curated(for: analytics)),
            ("all", ShareModule.selectable),
            ("none", []),
        ]
        for module in ShareModule.selectable { out.append((module.rawValue, [module])) }
        return out
    }

    @Test("A share with prices hidden says what the month did and never what it cost")
    func hiddenSaysTheWork() {
        for fixture in ShareFixtures.all() {
            let package = share(fixture.analytics)
            for format in ShareFormat.allCases {
                for style in CardStyle.all {
                    for (name, modules) in hiddenSelections(for: fixture.analytics, format: format)
                    where style == CardStyle.aurora || name == "curated" || name == "all" {
                        let selection = ShareSelection(
                            format: format, style: style, money: .hidden,
                            chosen: [format: modules])
                        let built = package.card(selection)
                        let card = text(of: built)
                        let caption = package.caption(selection)
                        let alt = package.altText(selection)
                        let context = "\(fixture.name)/\(format.rawValue)/\(style.id)/\(name)"
                        let overflowing = built.panels.filter { !$0.fits }
                        #expect(
                            overflowing.isEmpty,
                            "\(context) overflows \(overflowing.map(\.module))")
                        #expect(
                            leaks(in: card).isEmpty,
                            "\(context) card leaks \(leaks(in: card)): \(card)")
                        #expect(
                            leaks(in: caption).isEmpty,
                            "\(context) caption leaks \(leaks(in: caption)): \(caption)")
                        #expect(
                            leaks(in: alt).isEmpty,
                            "\(context) alt leaks \(leaks(in: alt)): \(alt)")
                        #expect(
                            leaks(in: package.filename).isEmpty,
                            "\(context) filename leaks \(leaks(in: package.filename))")
                        #expect(AnalyticsShare.xLength(caption) <= AnalyticsShare.captionLimit)
                        #expect(alt.count <= AnalyticsShare.altTextLimit)
                        if name == "curated" {
                            #expect(
                                caption.hasPrefix(fixture.analytics.workHeadline),
                                "\(context): \(caption)")
                        }
                    }
                }
            }
        }
    }

    @Test("Prices shown still carry the estimate everywhere they always did")
    func shownKeepsTheEstimate() throws {
        for fixture in ShareFixtures.all() {
            let package = share(fixture.analytics)
            for format in ShareFormat.allCases {
                for style in CardStyle.all {
                    let selection = ShareSelection(
                        format: format, style: style, money: .shown)
                    #expect(
                        package.altText(selection).contains(
                            "API-equivalent estimate · not a bill"),
                        "\(fixture.name)/\(format.rawValue)/\(style.id)")
                }
            }
        }
        let rich = try #require(ShareFixtures.analytics(named: "rich"))
        let package = share(rich)
        let post = ShareSelection(format: .post, style: .aurora, money: .shown)
        #expect(package.caption(post).hasSuffix("API-equivalent estimate · not a bill"))
        #expect(
            package.card(post).footer?.right
                == "API-equivalent estimate · not a bill")
        let long = ShareSelection(format: .long, style: .midnight, money: .shown)
        #expect(
            package.card(long).blocks.contains {
                if case .foot(let line) = $0 { return line == "API-equivalent estimate · not a bill" }
                return false
            })
        #expect(text(of: package.card(post)).contains("$") || text(of: package.card(post)).contains("€"))
    }

    @Test("The price choice is remembered per device, and an unknown value falls back to prices")
    func persistence() throws {
        #expect(ShareMoney.storageKey == "tailscode.shareMoney")
        #expect(ShareMoney.fallback == .shown)
        #expect(ShareMoney.shown.title == "Prices")
        #expect(ShareMoney.hidden.title == "No prices")
        #expect(ShareMoney.hidden.symbolName == "eye.slash")
        let suite = try #require(
            UserDefaults(suiteName: "share-money-\(UUID().uuidString)"))
        #expect(ShareSelectionStore.load(defaults: suite).money == .shown)
        var selection = ShareSelection(format: .portrait, money: .hidden)
        ShareSelectionStore.save(selection, defaults: suite)
        #expect(suite.string(forKey: ShareMoney.storageKey) == "hidden")
        #expect(ShareSelectionStore.load(defaults: suite).money == .hidden)
        suite.set("sideways", forKey: ShareMoney.storageKey)
        #expect(ShareSelectionStore.load(defaults: suite).money == .shown)
        selection.money = .shown
        ShareSelectionStore.save(selection, defaults: suite)
        #expect(ShareSelectionStore.load(defaults: suite).money == .shown)
    }

    @Test("The work headline is the number a hidden share leads with")
    func workHeadline() throws {
        let rich = try #require(ShareFixtures.analytics(named: "rich"))
        #expect(rich.headline == rich.totalMoney)
        #expect(rich.workHeadline != rich.headline)
        #expect(rich.workHeadline.hasSuffix("tokens"))
        #expect(rich.workPerDayLine?.contains("a day, over") == true)
        #expect(rich.workPerDayLine?.contains("$") == false)
        for name in ["localOnly", "localSessions"] {
            let analytics = try #require(ShareFixtures.analytics(named: name))
            #expect(analytics.workHeadline == analytics.headline, "\(name) headline")
            #expect(analytics.workPerDayLine == analytics.perDayLine, "\(name) rate")
        }
        let turns = try #require(turnsOnly())
        #expect(turns.workHeadline == "12 turns")
        #expect(turns.headline == turns.workHeadline)
        #expect(turns.workPerDayLine == turns.perDayLine)
        #expect(turns.headline != turns.totalMoney)
    }

    @Test("Records and insights that are money are marked, and a hidden share drops them whole")
    func moneyRowsAreTyped() throws {
        let rich = try #require(ShareFixtures.analytics(named: "rich"))
        let moneyRecords = Set(rich.records.filter(\.isMoney).map(\.id))
        #expect(moneyRecords.contains("priciestSession"))
        #expect(moneyRecords.contains("priciestTurn"))
        #expect(moneyRecords.contains("busiestDay"))
        #expect(!moneyRecords.contains("streak"))
        #expect(!moneyRecords.contains("longestTurn"))
        #expect(rich.findings.contains { $0.isMoney && $0.topic == .cache })
        #expect(!rich.findings.contains { $0.isMoney && $0.topic == .clock })
        let selection = ShareSelection(
            format: .long, style: .midnight, money: .hidden,
            chosen: [.long: [.records, .insights]])
        let card = text(of: share(rich).card(selection))
        #expect(!card.contains("Priciest"))
        #expect(!card.contains("Caching kept"))
        #expect(!card.contains("Subagent runs"))
        #expect(card.contains("Streak"))
    }

    @Test("The clipboard text and the subject follow the price choice too")
    func textFollowsTheChoice() throws {
        let rich = try #require(ShareFixtures.analytics(named: "rich"))
        let package = share(rich)
        let hidden = ShareSelection(format: .post, style: .aurora, money: .hidden)
        for text in [package.subject(hidden), package.plainText(hidden), package.markdown(hidden)] {
            #expect(leaks(in: text).isEmpty, "hidden text leaks \(leaks(in: text)): \(text)")
        }
        #expect(package.plainText(hidden).contains(rich.workHeadline))
        #expect(package.subject(hidden) == "\(rich.window.surfaceTitle) · \(rich.workHeadline)")
        let shown = ShareSelection(format: .post, style: .aurora, money: .shown)
        #expect(package.plainText(shown).contains(rich.totalMoney))
        #expect(package.plainText(shown).contains("API-equivalent estimate · not a bill"))
        #expect(package.markdown(shown).contains(rich.totalMoney))
        #expect(package.subject(shown) == package.subject)
    }

    private func turnsOnly() -> UsageAnalytics? {
        let formatter = DateFormatter()
        formatter.calendar = ShareFixtures.calendar
        formatter.timeZone = ShareFixtures.calendar.timeZone
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd"
        let key = formatter.string(from: ShareFixtures.now)
        let day = UsageAnalyticsReport.Day(
            day: key, costUSD: 0, tokens: UsageAnalyticsReport.Tokens(), turns: 12,
            toolCalls: 0, sessions: 2)
        let report = UsageAnalyticsReport(
            since: ShareFixtures.now.addingTimeInterval(-30 * 86_400),
            generatedAt: ShareFixtures.now, days: 30,
            totals: UsageAnalyticsReport.Totals(
                tokens: UsageAnalyticsReport.Tokens(), turns: 12, sessions: 2, activeDays: 1),
            daily: [day], hourTurns: [], hourCostUSD: [])
        return UsageAnalytics(
            servers: [("studio", report)], window: .month, now: ShareFixtures.now,
            calendar: ShareFixtures.calendar)
    }
}
