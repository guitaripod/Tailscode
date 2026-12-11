import Foundation

extension CleanLevel {
    /// The SF Symbol a stop wears on the dial; a client without SF Symbols maps the name to its own.
    public var symbol: String {
        switch self {
        case .everyWord: "text.justify.left"
        case .edited: "scissors"
        case .briefing: "list.bullet"
        case .telegram: "paperplane.fill"
        case .grunt: "bolt.fill"
        }
    }
}

extension CleanKeep {
    /// The SF Symbol a kept kind wears on its chip.
    public var symbol: String {
        switch self {
        case .code: "chevron.left.forwardslash.chevron.right"
        case .numbers: "number"
        case .files: "doc.text"
        case .links: "link"
        case .errors: "exclamationmark.triangle"
        }
    }
}

/// What a reply asks of its reader at every stop, read by the rules alone, so a dial can say under
/// each stop how much of the reply it keeps before the person moves to it. Remembered for the last
/// reply and recipe asked about, because a settings screen asks again on every refresh.
public enum CleanLadder {
    public struct Rung: Sendable, Equatable {
        public let level: CleanLevel
        public let words: Int
        /// The share of the reply's words the stop keeps, 0...1.
        public let kept: Double
    }

    private static let lock = NSLock()
    nonisolated(unsafe) private static var held: (text: String, recipe: CleanRecipe, rungs: [Rung])?

    public static func rungs(_ text: String, recipe: CleanRecipe = CleanSetting.current) -> [Rung] {
        if let held = lock.withLock({ held }), held.text == text, held.recipe == recipe { return held.rungs }
        let before = max(CleanText.words(text), 1)
        let rungs = CleanLevel.allCases.map { level in
            let words = level == .everyWord ? before : CleanDesk.rules(text, level: level, recipe: recipe).wordsAfter
            return Rung(level: level, words: words, kept: min(1, Double(words) / Double(before)))
        }
        lock.withLock { held = (text, recipe, rungs) }
        return rungs
    }
}

extension CleanReceipt {
    /// How long a reader takes over this many words, in seconds.
    public static func seconds(reading words: Int) -> Int {
        Int((Double(words) / readingWordsPerMinute * 60).rounded())
    }

    /// A reading time as a person says it: "45 s", "3 min 10 s".
    public static func duration(reading words: Int) -> String {
        let seconds = seconds(reading: words)
        return seconds < 60
            ? Localized.text("%ld s", seconds) : Localized.text("%ld min %ld s", seconds / 60, seconds % 60)
    }

    /// Minutes of reading the last seven days spared, at least one when any word was.
    public static func weekMinutes(at date: Date = Date()) -> Int {
        let saved = week(at: date)
        return saved == 0 ? 0 : max(1, Int((Double(saved) / readingWordsPerMinute).rounded()))
    }
}
