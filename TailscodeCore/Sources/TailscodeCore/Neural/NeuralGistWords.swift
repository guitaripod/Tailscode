import Foundation

/// Every word a telling's surfaces say, so the three clients say the same thing. A model's own
/// words wear `mark` wherever they stand beside words the app wrote.
public enum NeuralGistWords {
    public static let mark = "\u{2726}"

    public static var title: String { Localized.text("In short") }

    /// "Told 46", "Told 9 of 46".
    public static func told(_ count: Int, of total: Int? = nil) -> String {
        guard let total, total != count else { return Localized.text("Told %lld", count) }
        return Localized.text("Told %1$lld of %2$lld", count, total)
    }

    public static func steps(_ count: Int) -> String {
        count == 1 ? Localized.text("1 step") : Localized.text("%lld steps", count)
    }

    public static func range(_ from: Int, _ to: Int) -> String {
        from == to ? Localized.text("step %lld", from) : Localized.text("steps %1$lld\u{2013}%2$lld", from, to)
    }

    public static func place(_ number: Int, of count: Int) -> String {
        Localized.text("stage %1$lld of %2$lld", number, count)
    }

    public static func byline(writer: String, place: String) -> String {
        guard !place.isEmpty else { return writer }
        return Localized.text("%@ on %@", writer, place)
    }

    public static func reading(writer: String, steps: Int) -> String {
        Localized.text("%1$@ is reading %2$lld steps\u{2026}", writer, steps)
    }

    /// What the mark means, for a tooltip and a screen reader.
    public static func provenance(writer: String, place: String) -> String {
        Localized.text(
            "Written by %@ from this turn's notes and steps. The numbers are counted, not written.",
            byline(writer: writer, place: place))
    }

    /// What an outline is, where a model's telling would name its writer.
    public static var outlineProvenance: String {
        Localized.text("From what was asked and what the agent said along the way. The numbers are counted.")
    }

    public static var backToShort: String { Localized.text("In short") }
    public static var stagesHint: String { Localized.text("stages") }
    public static var openStageHint: String { Localized.text("what it told you there") }
    public static var toggleHint: String { Localized.text("in short / told") }
    public static var neighbourHint: String { Localized.text("stage before / after") }
    public static var nowLabel: String { Localized.text("NOW") }

    public static var settingTitle: String { Localized.text("Tell each turn in short") }

    public static var settingSubtitle: String {
        Localized.text(
            "Ironwit opens on what a turn is for, what is happening and the stages so far, written from the agent's own notes. The counts beside them are counted, never written."
        )
    }
}
