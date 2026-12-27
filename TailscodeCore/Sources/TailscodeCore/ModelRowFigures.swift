import Foundation

/// The two figures a row of the model list carries at its end where no inspector stands beside the
/// list: how much the model holds, and what a million tokens in and out cost.
public struct ModelRowFigures: Sendable, Hashable {
    /// How much the model holds at once, `1M` or `200k`.
    public let window: String?
    /// Tokens in and out by the million, `$3/$15`, or that they cost nothing.
    public let price: String?
    public let spoken: String
    private let tokens: Int?

    init?(window: Int?, input: Double?, output: Double?) {
        tokens = window
        self.window = window.flatMap { $0 > 0 ? Self.round($0) : nil }
        var said: [String] = []
        if let window = self.window { said.append(window + " " + Localized.text("context")) }
        if let output {
            let out = ModelIntelWords.price(output)
            price = output == 0 || input == nil ? out : Self.pair(input ?? 0, output)
            said.append(output == 0 ? out : Localized.text("%@ per 1M out", out))
        } else {
            price = nil
        }
        guard !said.isEmpty else { return nil }
        spoken = said.joined(separator: ". ")
    }

    /// A row's second line without the window these figures already say at its end.
    public func trimming(_ detail: String) -> String {
        guard let tokens else { return detail }
        let said = ModelIntelWords.context(tokens)
        let parts = detail.components(separatedBy: " · ")
        guard parts.contains(said) else { return detail }
        return parts.filter { $0 != said }.joined(separator: " · ")
    }

    /// A count of tokens in as few characters as name it, without a decimal that says nothing. A
    /// window counted in powers of two is the round number it is sold as.
    static func round(_ tokens: Int) -> String {
        if tokens >= 950_000 {
            let millions = (Double(tokens) / 1_000_000 * 10).rounded() / 10
            return millions == millions.rounded() ? "\(Int(millions))M" : String(format: "%.1fM", millions)
        }
        guard tokens >= 1_000 else { return "\(tokens)" }
        let isBinary = tokens % 1_024 == 0 && tokens % 1_000 != 0
        return "\(tokens / (isBinary ? 1_024 : 1_000))k"
    }

    /// Two prices in the fewest characters that tell them apart from others: no zero that says
    /// nothing, and the currency said once, on the side the person's own way of writing puts it.
    static func pair(_ input: Double, _ output: Double) -> String {
        joined(short(input), short(output))
    }

    static func joined(_ input: String, _ output: String) -> String {
        output.first?.isNumber == true ? bare(input) + "/" + output : input + "/" + bare(output)
    }

    /// A price without the zeros at the end of its cents.
    static func short(_ perMillion: Double) -> String {
        let text = Money.estimate(perMillion)
        guard let last = text.lastIndex(where: \.isNumber),
            let point = text[...last].lastIndex(where: { $0 == "." || $0 == "," }),
            text.distance(from: point, to: last) == 2
        else { return text }
        var kept = String(text[...last])
        while kept.last == "0" { kept.removeLast() }
        if kept.last == "." || kept.last == "," { kept.removeLast() }
        return kept + text[text.index(after: last)...]
    }

    /// A price without its currency, nor the full stop that belongs to one: `6,99 kr.` is `6,99`.
    private static func bare(_ price: String) -> String {
        guard let first = price.firstIndex(where: \.isNumber), let last = price.lastIndex(where: \.isNumber) else {
            return price
        }
        return price[first...last].filter { $0.isNumber || $0 == "." || $0 == "," }
    }
}

extension ModelChooser {
    /// What a row can say of its model in figures: the window its own catalog states, else the one
    /// OpenRouter lists, and OpenRouter's price, nothing where the row goes through a free door.
    /// A model on somebody's own hardware has no price, and under Free now the heading has said it.
    public func figures(for row: ModelChooserRow) -> ModelRowFigures? {
        guard let candidate = row.candidate, let selection = row.selection else { return nil }
        let facts = intelReading.facts(of: candidate)
        let gift = intelReading.free[selection.rawValue]
        let own = candidate.offers.first { $0.selection == selection }?.model.contextWindow
        let isPriced = !candidate.isLocal && row.sectionID != Self.freeID
        return ModelRowFigures(
            window: own ?? candidate.primary.model.contextWindow ?? gift?.contextLength
                ?? facts?.contextLength,
            input: isPriced ? (gift == nil ? facts?.inputPrice : 0) : nil,
            output: isPriced ? (gift == nil ? facts?.outputPrice : 0) : nil)
    }
}
