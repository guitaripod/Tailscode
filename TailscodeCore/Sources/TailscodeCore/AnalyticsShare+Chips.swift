import Foundation

/// What the share sheet says before a card is drawn: the value on each module's chip, the model
/// the month turned on, and the two sentences its signature tile carries.
extension AnalyticsShare {
    /// One short value per module, in the module's own unit, for the chip that switches it: a
    /// count for the lists, the peak for the charts, the share for the two single-model stories.
    /// Nothing here names a price, so a chip reads the same whether prices are written or not.
    static func chips(_ analytics: UsageAnalytics) -> [ShareModule: String] {
        var out: [ShareModule: String] = [:]
        out[.activity] = activityChip(analytics)
        if let peak = analytics.peakDay, peak.share > 0 { out[.daily] = peak.title }
        if let busiest = analytics.weekdays.max(by: { $0.share < $1.share }), busiest.share > 0 {
            out[.week] = busiest.label
        }
        if let peak = Card.peakHour(analytics) { out[.hours] = "\(peak.label):00" }
        if let work = analytics.localWork { out[.local] = StatusFacts.share(work.share) }
        if !analytics.models.isEmpty {
            out[.models] = UsageAnalytics.count(analytics.models.count)
        }
        if let spotlight = spotlight(analytics) {
            out[.signature] = spotlight.share ?? spotlight.tokens ?? spotlight.name
        }
        if !analytics.providers.isEmpty {
            out[.providers] = UsageAnalytics.count(analytics.providers.count)
        }
        if !analytics.projects.isEmpty {
            out[.projects] = UsageAnalytics.count(analytics.projects.count)
        }
        if !analytics.tools.isEmpty { out[.tools] = UsageAnalytics.count(analytics.tools.count) }
        let tokens = analytics.tiers.reduce(0) { $0 + $1.tokens }
        if tokens > 0 { out[.tokens] = StatusFacts.tokens(tokens) }
        if !analytics.records.isEmpty {
            out[.records] = UsageAnalytics.count(analytics.records.count)
        }
        let standouts = standouts(analytics, money: .hidden).count
        if standouts > 0 { out[.insights] = UsageAnalytics.count(standouts) }
        return out
    }

    /// The activity chip in turns where the servers counted them and in tokens where they did
    /// not; a ledger that kept only conversations still says its tokens rather than an empty chip.
    private static func activityChip(_ analytics: UsageAnalytics) -> String {
        let turns = analytics.days.reduce(0) { $0 + $1.turns }
        if turns > 0 { return UsageAnalytics.count(turns) }
        let tokens = analytics.days.reduce(0) { $0 + $1.tokens }
        return StatusFacts.tokens(tokens)
    }

    /// The model that did the most of the window, with everything the signature tile says about
    /// it, read from the account's own rows. Nil where no model has a row.
    static func spotlight(_ analytics: UsageAnalytics) -> ModelSpotlight? {
        guard let model = analytics.models.first else { return nil }
        let tokens = measured(model.detail, format: "%@ tokens")
        let turns = measured(model.detail, format: "%@ turns")
        return ModelSpotlight(
            name: model.label,
            share: workShare(analytics, tokens: tokens, turns: turns),
            tokens: tokens, turns: turns, days: activeDays(analytics), door: model.door,
            speed: speed(of: model, in: analytics))
    }

    /// One measured phrase out of a row's detail, wherever the translated clause puts the
    /// number. The detail is Core's own words, so reading a count back out of it is not a guess.
    private static func measured(_ detail: String, format: String) -> String? {
        for clause in detail.components(separatedBy: " · ") {
            if let part = Card.split(clause, format: format) { return part.value }
        }
        return nil
    }

    /// The model's part of the window, in the same unit the headline counts in: its tokens
    /// against the window's tokens, or its turns where no server counted tokens. Both numbers
    /// are the ones already printed, so the percentage can never disagree with them.
    private static func workShare(
        _ analytics: UsageAnalytics, tokens: String?, turns: String?
    ) -> String? {
        if let whole = Card.split(analytics.workHeadline, format: "%@ tokens"),
            let total = number(whole.value), total > 0,
            let part = tokens.flatMap(number)
        {
            return StatusFacts.share(min(1, part / total))
        }
        if let whole = Card.split(analytics.workHeadline, format: "%@ turns"),
            let total = number(whole.value), total > 0,
            let part = turns.flatMap(number)
        {
            return StatusFacts.share(min(1, part / total))
        }
        return nil
    }

    /// A count the way the cards print it, "8.4M" and "12,400", back as a number. Only the
    /// suffixes ``StatusFacts/tokens(_:)`` writes are read.
    private static func number(_ text: String) -> Double? {
        let cleaned = text.replacingOccurrences(of: ",", with: "")
            .trimmingCharacters(in: .whitespaces)
        guard let last = cleaned.last else { return nil }
        let scale: Double
        let body: String
        switch last {
        case "k", "K": scale = 1_000; body = String(cleaned.dropLast())
        case "M": scale = 1_000_000; body = String(cleaned.dropLast())
        case "B": scale = 1_000_000_000; body = String(cleaned.dropLast())
        default: scale = 1; body = cleaned
        }
        guard let value = Double(body) else { return nil }
        return value * scale
    }

    /// The days of the window that had any work in them, where the chart is drawn one bar per
    /// day: on a quarter or a year the bars are weeks and months, so the count is not a day
    /// count and is left out rather than misnamed.
    private static func activeDays(_ analytics: UsageAnalytics) -> Int? {
        guard analytics.window.grain == .day else { return nil }
        let count = analytics.days.filter { $0.share > 0 }.count
        return count > 0 ? count : nil
    }

    /// The speed the ledger has measured for this model. The models list carries the hosted
    /// rate a provider published; a speed is a reading of the person's own hardware, so it is
    /// taken from the local work's rows, where the ledger's reading is written.
    private static func speed(
        of model: UsageAnalytics.Meter, in analytics: UsageAnalytics
    ) -> String? {
        guard model.door == .local else { return model.speed }
        return analytics.localWork?.models.first { $0.label == model.label }?.speed ?? model.speed
    }

    /// The one-model line a caption carries, in the first person so a post reads as the person's
    /// own sentence rather than a report about them.
    static func signatureCaption(_ analytics: UsageAnalytics) -> String? {
        guard let spotlight = spotlight(analytics) else { return nil }
        guard let share = spotlight.share else {
            return Localized.text("%@ did the most work of any model", spotlight.name)
        }
        return Localized.text("%@ did %@ of my work", spotlight.name, share)
    }

    /// The one-model sentence for people who cannot see the picture: the name, its share, the
    /// numbers under it and the door it ran through.
    static func signatureAlt(_ analytics: UsageAnalytics) -> String? {
        guard let spotlight = spotlight(analytics) else { return nil }
        var out = "\(ShareModule.signature.title): \(spotlight.name). \(spotlight.shareLine)."
        let facts = spotlight.stats.map { "\($0.value) \($0.label)" }
        if !facts.isEmpty { out += " " + facts.joined(separator: ", ") + "." }
        if let door = spotlight.doorLine { out += " " + door + "." }
        return out
    }

    /// What the signature tile says about one model, and what the caption and description say
    /// about it: the same words in both, so a picture and its post never disagree.
    struct ModelSpotlight: Sendable, Equatable {
        let name: String
        /// Its share of the window's work, "68%", where both numbers were printed.
        let share: String?
        let tokens: String?
        let turns: String?
        /// Days of the window with work in them, where the chart counts days.
        let days: Int?
        let door: ModelDoorKind?
        let speed: String?

        /// The numbers under the name: the work, the turns, and the days it had to run in.
        var stats: [Stat] {
            var out: [Stat] = []
            if let tokens { out.append(Stat(value: tokens, label: Localized.text("tokens"))) }
            if let turns { out.append(Stat(value: turns, label: Localized.text("turns"))) }
            if let days, days > 1 {
                out.append(
                    Stat(value: UsageAnalytics.count(days), label: Localized.text("days")))
            }
            return out
        }

        /// How much of the month this one model was, and how many days the month ran in. A month
        /// with one active day has no spread to name, so the sentence stops at the share.
        var shareLine: String {
            guard let share else {
                return Localized.text("Did the most work of any model")
            }
            guard let days, days > 1 else { return Localized.text("%@ of your work", share) }
            return Localized.text("%@ of your work across %d active days", share, days)
        }

        /// The door the tokens went through and the speed the ledger measured, in one line. The
        /// free tier is worded without the word a price would use, so a hidden-price card can
        /// carry it like any other door.
        var doorLine: String? {
            guard let door else { return speed }
            let phrase: String
            switch door {
            case .local: phrase = Localized.text("Ran on your own machine")
            case .subscription: phrase = Localized.text("Through a plan you already pay for")
            case .key: phrase = Localized.text("Through an API key")
            case .gateway: phrase = Localized.text("Through a gateway")
            case .agent: return speed
            case .free: phrase = Localized.text("On a tier the provider gives away")
            }
            guard let speed else { return phrase }
            return Localized.text("%@ · %@", phrase, speed)
        }
    }
}
