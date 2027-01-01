import Foundation

/// A conversation's own window, drawn as the limits are.
extension PaceRow {
    /// The conversation's own window, with its tail the next five turns at the recent pace.
    public static func context(fill: ContextFill, burn: ContextBurn?) -> PaceRow {
        var tailEnd: Double?
        if let growth = burn?.growth, burn?.turnsLeft != nil, let window = fill.window, window > 0 {
            let reach = Double(growth * ContextBurn.recentTurns) / Double(window)
            tailEnd = min(1, (fill.fraction ?? 0) + reach)
        }
        var news: News?
        if let burn, burn.isNews, let turnsLeft = burn.turnsLeft {
            var body = Localized.text(
                "at the last five turns' pace, about %@ each",
                StatusFacts.tokens(burn.growth ?? 0))
            if let notable = burn.notableAddition {
                body +=
                    ". "
                    + Localized.text(
                        "The biggest turn added %@, %d%% of what is left.",
                        StatusFacts.tokens(notable.addition.tokens),
                        Int((notable.share * 100).rounded()))
            }
            news = News(lead: RangeWords.turnsChip(turnsLeft), body: body, tone: burn.tone)
        }
        let detail = [fill.model.map(ModelBadge.shortName), fill.window.map(StatusFacts.tokens)]
            .compactMap { $0 }.joined(separator: " · ")
        return PaceRow(
            id: "context", kind: .context, slug: nil, title: Localized.text("Context"),
            detail: detail,
            amount: fill.percent.map { "\($0)%" } ?? StatusFacts.tokens(fill.used),
            fill: fill.fraction ?? 0, tick: nil, tickApproximate: false, tailEnd: tailEnd,
            tailIsNews: burn?.isNews ?? false, tone: max(fill.tone, burn?.tone ?? .quiet),
            tailTone: burn?.isNews == true ? .attention : .quiet, news: news, verdict: nil,
            note: nil, dimmed: false)
    }
}
