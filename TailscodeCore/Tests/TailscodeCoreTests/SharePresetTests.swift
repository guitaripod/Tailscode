import CodingAgentKit
import Foundation
import Testing
@testable import TailscodeCore

@Suite("Share presets")
struct SharePresetTests {
    private func share(_ analytics: UsageAnalytics) -> AnalyticsShare {
        AnalyticsShare(analytics, now: ShareFixtures.now, calendar: ShareFixtures.calendar)
    }

    private func rich() throws -> UsageAnalytics {
        try #require(ShareFixtures.analytics(named: "rich"))
    }

    private static let moneyWords = ["estimate", "bill", "spent", "free", "unpriced", "no price"]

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

    @Test("The two intimate modules sit where the brief puts them")
    func placement() throws {
        #expect(ShareModule.signature.title == "Main character")
        #expect(ShareModule.signature.symbolName == "person.crop.circle")
        #expect(ShareModule.hours.title == "Your hours")
        #expect(ShareModule.hours.symbolName == "clock")
        let models = try #require(ShareModule.priority.firstIndex(of: .models))
        #expect(ShareModule.priority[models + 1] == .signature)
        let week = try #require(ShareModule.priority.firstIndex(of: .week))
        #expect(ShareModule.priority[week + 1] == .hours)
        #expect(!ShareFormat.post.curated.contains(.signature))
        #expect(!ShareFormat.post.curated.contains(.hours))
        #expect(!ShareFormat.long.curated.contains(.signature))
        #expect(ShareModule.signature.footprint(in: .post).height > ShareModule.hours.footprint(in: .post).height)
        #expect(
            ShareModule.signature.unavailableReason(in: try #require(sessionLess()))
                == "No model usage in this window")
        let quiet = try #require(ShareFixtures.analytics(named: "localSessions"))
        #expect(ShareModule.hours.unavailableReason(in: quiet) == "No turn times in this window")
    }

    @Test("Every preset fits every format, fills only what the account has and keeps canonical order")
    func presetsFit() {
        for preset in SharePreset.all {
            #expect(!preset.id.isEmpty)
            #expect(!preset.title.isEmpty)
            #expect(!preset.tagline.isEmpty)
            #expect(!preset.symbolName.isEmpty)
            #expect(!preset.modules.isEmpty)
            #expect(Set(preset.modules).isSubset(of: Set(ShareModule.selectable)))
            for fixture in ShareFixtures.all() {
                for format in ShareFormat.allCases {
                    let modules = preset.modules(for: format, in: fixture.analytics)
                    let context = "\(preset.id)/\(fixture.name)/\(format.rawValue)"
                    #expect(ShareSelection.canonical(modules) == modules, "\(context) order")
                    #expect(modules.allSatisfy { $0.isAvailable(in: fixture.analytics) }, "\(context)")
                    if let capacity = format.capacity {
                        #expect(modules.count <= capacity, "\(context) \(modules.count)")
                    }
                    var selection = ShareSelection(format: format, style: .paper)
                    selection.apply(preset, in: fixture.analytics)
                    #expect(selection.money == preset.money, "\(context) money")
                    #expect(selection.format == format, "\(context) format")
                    #expect(selection.style == CardStyle.paper, "\(context) style")
                    #expect(selection.fit(fixture.analytics).shown == modules, "\(context) fit")
                }
            }
        }
    }

    @Test("A preset that names the person's own machine is on offer exactly when something ran there")
    func availability() throws {
        #expect(SharePreset.local.isAvailable(in: try rich()))
        let hosted = try #require(ShareFixtures.analytics(named: "oneModel"))
        #expect(hosted.localWork == nil)
        #expect(!SharePreset.local.isAvailable(in: hosted))
        for preset in SharePreset.all where preset.id != SharePreset.local.id {
            #expect(preset.isAvailable(in: hosted), "\(preset.id)")
        }
        #expect(SharePreset.local.modules(for: .post, in: hosted).isEmpty == false)
        #expect(!SharePreset.local.modules(for: .post, in: hosted).contains(.local))
    }

    @Test("Everything holds every module the account has, on the one format that holds them all")
    func everything() throws {
        for fixture in ShareFixtures.all() {
            let available = ShareModule.selectable.filter { $0.isAvailable(in: fixture.analytics) }
            let all = SharePreset.everything.modules(for: .long, in: fixture.analytics)
            #expect(all == ShareSelection.canonical(available), "\(fixture.name)")
        }
        let rich = try rich()
        #expect(SharePreset.everything.modules(for: .post, in: rich).count == ShareFormat.post.capacity)
    }

    @Test("A preset's modules and its price choice survive a restart")
    func storage() throws {
        let analytics = try rich()
        let suite = try #require(UserDefaults(suiteName: "share-preset-\(UUID().uuidString)"))
        var selection = ShareSelection(format: .portrait, style: .ember)
        selection.apply(SharePreset.wrapped, in: analytics)
        ShareSelectionStore.save(selection, defaults: suite)
        let loaded = ShareSelectionStore.load(defaults: suite)
        #expect(loaded.format == .portrait)
        #expect(loaded.money == .hidden)
        #expect(loaded.requested(for: analytics) == SharePreset.wrapped.modules(for: .portrait, in: analytics))
        var spend = ShareSelection(format: .square, style: .ink)
        spend.apply(SharePreset.spend, in: analytics)
        ShareSelectionStore.save(spend, defaults: suite)
        #expect(ShareSelectionStore.load(defaults: suite).money == .shown)
        #expect(
            ShareSelectionStore.load(defaults: suite).requested(for: analytics)
                == SharePreset.spend.modules(for: .square, in: analytics))
    }

    @Test("The dice are loaded but fair: the same seed rolls the same picture on every desk")
    func surpriseIsDeterministic() throws {
        let analytics = try rich()
        for format in ShareFormat.allCases {
            let first = ShareSurprise.roll(for: analytics, format: format, seed: 42)
            let second = ShareSurprise.roll(for: analytics, format: format, seed: 42)
            #expect(first.modules == second.modules, "\(format)")
            #expect(first.money == second.money, "\(format)")
            #expect(ShareSelection.canonical(first.modules) == first.modules)
            #expect(first.modules.allSatisfy { $0.isAvailable(in: analytics) })
            if let capacity = format.capacity {
                #expect(first.modules.count <= capacity)
            }
        }
    }

    @Test("A roll never lands on the set already on screen while another one exists, and seeds differ")
    func surpriseDiffers() throws {
        let analytics = try rich()
        for format in ShareFormat.allCases {
            let current = ShareSelection(format: format).fit(analytics).shown
            var seen = Set<String>()
            for seed in UInt64(0)..<48 {
                let roll = ShareSurprise.roll(
                    for: analytics, format: format, seed: seed, current: current)
                #expect(
                    ShareSelection.canonical(roll.modules) != ShareSelection.canonical(current),
                    "\(format) seed \(seed) repeated \(current)")
                #expect(!roll.modules.isEmpty)
                seen.insert(roll.modules.map(\.rawValue).joined(separator: ","))
            }
            #expect(seen.count > 1, "\(format) rolled one picture")
        }
    }

    @Test("A chip wears a real, money-free fact for every module the account can fill")
    func chipFacts() throws {
        for fixture in ShareFixtures.all() {
            let package = share(fixture.analytics)
            for module in ShareModule.selectable where module.isAvailable(in: fixture.analytics) {
                let fact = package.chipFacts[module]
                #expect(fact != nil, "\(fixture.name) \(module) has no chip fact")
                #expect(fact?.isEmpty == false, "\(fixture.name) \(module) has an empty chip fact")
                #expect(
                    leaks(in: fact ?? "").isEmpty,
                    "\(fixture.name) \(module) chip leaks \(leaks(in: fact ?? "")): \(fact ?? "")")
            }
            #expect(package.chipFacts[.hero] == nil)
        }
        let rich = try rich()
        let package = share(rich)
        #expect(package.chipFacts[.models] == "\(rich.models.count)")
        let peak = try #require(rich.hours.max { $0.turns < $1.turns })
        #expect(package.chipFacts[.hours] == "\(peak.label):00")
        #expect(package.chipFacts[.records] == "\(rich.records.count)")
        #expect(package.chipFacts[.signature]?.hasSuffix("%") == true)
        #expect(package.chipFacts == share(rich).chipFacts)
    }

    @Test("A hidden-price card drawn from a preset never says a price, in any of its words")
    func presetsStayMoneyFree() throws {
        for fixture in ShareFixtures.all() {
            let package = share(fixture.analytics)
            for preset in SharePreset.all where preset.money == .hidden {
                guard preset.isAvailable(in: fixture.analytics) else { continue }
                for format in ShareFormat.allCases {
                    var selection = ShareSelection(format: format, style: .aurora)
                    selection.apply(preset, in: fixture.analytics)
                    let card = package.card(selection)
                    var text = card.blocks.map(ShareTestSupport.dump).joined(separator: "\n")
                    if let footer = card.footer {
                        text += "\n\(footer.left)\n\(footer.right)"
                    }
                    let context = "\(fixture.name)/\(preset.id)/\(format.rawValue)"
                    #expect(leaks(in: text).isEmpty, "\(context) leaks \(leaks(in: text))")
                    #expect(leaks(in: package.caption(selection)).isEmpty, "\(context) caption")
                    #expect(leaks(in: package.altText(selection)).isEmpty, "\(context) alt")
                }
            }
        }
    }

    private func sessionLess() -> UsageAnalytics? {
        let formatter = DateFormatter()
        formatter.calendar = ShareFixtures.calendar
        formatter.timeZone = ShareFixtures.calendar.timeZone
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd"
        let key = formatter.string(from: ShareFixtures.now)
        let day = UsageAnalyticsReport.Day(
            day: key, costUSD: 4, tokens: UsageAnalyticsReport.Tokens(output: 1_000), turns: 3,
            toolCalls: 0, sessions: 1)
        let report = UsageAnalyticsReport(
            since: ShareFixtures.now.addingTimeInterval(-30 * 86_400),
            generatedAt: ShareFixtures.now, days: 30,
            totals: UsageAnalyticsReport.Totals(
                tokens: UsageAnalyticsReport.Tokens(output: 1_000), turns: 3, sessions: 1,
                activeDays: 1),
            daily: [day], hourTurns: [], hourCostUSD: [])
        return UsageAnalytics(
            servers: [("studio", report)], window: .month, now: ShareFixtures.now,
            calendar: ShareFixtures.calendar)
    }
}
