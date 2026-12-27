import UIKit

/// How much room words take in a label, remembered by the words.
///
/// A card met again on the way up a transcript says what it said on the way down, and measuring text
/// is most of what placing one costs. A page of cards is a few dozen strings, so a thousand is every
/// card a long chat holds; when a thousand have come in, the ones not met since the last time that
/// happened are let go, because the seconds an agent at work counts are new words every time and
/// never come back.
@MainActor
enum LabelFit {
    private struct Words: Hashable {
        let text: String
        let font: UIFont
        let width: CGFloat
        let lines: Int
    }

    private static let capacity = 1_024
    private static var recent: [Words: CGSize] = [:]
    private static var earlier: [Words: CGSize] = [:]
    private static let ruler = UILabel()
    /// How many times words were measured rather than remembered.
    private(set) static var measurements = 0

    static func size(of text: String?, font: UIFont, width: CGFloat, lines: Int = 1) -> CGSize {
        guard let text, !text.isEmpty, width > 0 else { return .zero }
        let words = Words(text: text, font: font, width: width, lines: lines)
        if let kept = recent[words] { return kept }
        let size = earlier[words] ?? measure(words)
        if recent.count >= capacity {
            earlier = recent
            recent = [:]
        }
        recent[words] = size
        return size
    }

    private static func measure(_ words: Words) -> CGSize {
        measurements += 1
        ruler.font = words.font
        ruler.numberOfLines = words.lines
        ruler.text = words.text
        var fitted = ruler.sizeThatFits(CGSize(width: words.width, height: .greatestFiniteMagnitude))
        fitted.width = min(fitted.width, words.width)
        return fitted
    }
}
