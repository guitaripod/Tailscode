import Foundation

/// A chip in a message box is one character of its words, and what makes that character a model is
/// an attribute the words alone do not hold. Whatever writes a box again from words (a dictated take,
/// a quote, a draft enhanced, the ink) seats the chips in them again here, or the `@` is lost and the
/// message leaves for somebody else.
public enum ChipSeats {
    /// The character a chip stands as: U+FFFC, the object replacement character.
    public static let letter: Character = "\u{FFFC}"

    /// Words as they may be sent or read: without a character whose chip is gone.
    public static func bare(_ words: String) -> String {
        words.contains(letter) ? words.filter { $0 != letter } : words
    }

    /// Words written anew from `old`, with the chips of `old` among them: the ones it opened with still
    /// open them, since those are whom the message is for, and the rest stand at the end.
    public static func keeping(_ words: String, from old: String) -> String {
        let wanted = old.count { $0 == letter }
        guard wanted > 0, words.count(where: { $0 == letter }) != wanted else { return words }
        let opening = old.prefix { $0 == letter || $0.isWhitespace }.count { $0 == letter }
        let head = String(repeating: "\(letter) ", count: opening)
        let tail = String(repeating: " \(letter)", count: wanted - opening)
        return head + bare(words).trimmingCharacters(in: .whitespacesAndNewlines) + tail
    }

    #if canImport(Darwin)
        private static let key = NSAttributedString.Key("NSAttachment")

        private static func chips(in words: NSAttributedString, range: NSRange? = nil) -> [(location: Int, chip: Any)] {
            var found: [(Int, Any)] = []
            words.enumerateAttribute(key, in: range ?? NSRange(location: 0, length: words.length)) { value, range, _ in
                if let value { found.append((range.location, value)) }
            }
            return found
        }

        /// Sets every attribute of `range` to `attributes` and leaves its chips where they stand.
        public static func ink(
            _ words: NSMutableAttributedString, _ attributes: [NSAttributedString.Key: Any], in range: NSRange
        ) {
            let standing = chips(in: words, range: range)
            words.setAttributes(attributes, range: range)
            for item in standing { words.addAttribute(key, value: item.chip, range: NSRange(location: item.location, length: 1)) }
        }

        /// Gives the chip characters of `words` their chips back, out of the first of `sources` that
        /// holds enough of them. Where the words hold fewer than it does, one stretch was written over:
        /// what stands before it takes the first chips and what stands after it the last.
        public static func seat(_ words: NSMutableAttributedString, from sources: [NSAttributedString]) {
            let text = words.string as NSString
            let seats = (0..<text.length).filter { text.character(at: $0) == 0xFFFC }
            guard !seats.isEmpty else { return }
            let held = sources.map { (words: $0, chips: chips(in: $0)) }
            guard let source = held.first(where: { $0.chips.count >= seats.count }) ?? held.max(by: { $0.chips.count < $1.chips.count })
            else { return }
            let common = (source.words.string.commonPrefix(with: words.string, options: .literal) as NSString).length
            let first = seats.prefix { $0 < common }.count
            let spare = max(0, source.chips.count - seats.count)
            for (index, seat) in seats.enumerated() {
                let from = index < first ? index : index + spare
                guard source.chips.indices.contains(from) else { continue }
                words.addAttribute(key, value: source.chips[from].chip, range: NSRange(location: seat, length: 1))
            }
        }
    #endif
}
