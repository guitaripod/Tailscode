import Foundation

/// What is certain about an idea before any model reads it. A small model gets these wrong now and then, and
/// each of them is plain to see in the words, so code sees it.
struct DeviceBriefReading: Sendable, Equatable {
    /// Whether there is something to be lettered on a design. A model told how letters look adds some of its
    /// own, so it is told only where there are any.
    enum Lettering: Sendable, Equatable {
        case none
        case perhaps
        case exactly([String])
    }

    /// The idea without what it is for: "a phone wallpaper of a forest" is a forest, and a model that is told
    /// about the phone describes one lying on a table.
    let subject: String
    /// Whether it names a thing somebody designs. Nil where the model has to tell.
    let isDesign: Bool?
    let lettering: Lettering

    init(_ words: String, quoted: [String], isEnglish: Bool) {
        let subject = Self.withoutPurpose(words)
        self.subject = subject
        let opening = subject.lowercased().split { !$0.isLetter }.prefix(4).map(String.init)
        isDesign =
            opening.contains("pattern") ? false : Self.designs.isDisjoint(with: opening) ? nil : true
        if !quoted.isEmpty {
            lettering = .exactly(quoted)
        } else if !isEnglish {
            lettering = .perhaps
        } else if let name = Self.name(in: subject) {
            lettering = .exactly([name])
        } else {
            let hasCapital = subject.dropFirst().contains(where: \.isUppercase)
            lettering = hasCapital || opening.contains("logo") ? .perhaps : .none
        }
    }

    private static let designs: Set<String> = [
        "logo", "logotype", "icon", "poster", "sticker", "flyer", "flier", "leaflet", "badge", "emblem", "invitation",
        "card", "cover", "banner", "label",
    ]

    /// Whether words say what sort of design something is, which a small model takes for its style.
    static func namesDesign(_ words: String) -> Bool {
        !designs.isDisjoint(with: words.lowercased().split { !$0.isLetter }.map(String.init))
    }

    private static func withoutPurpose(_ words: String) -> String {
        let screen = "(?:(?:i?phone|ipad|mobile|tablet|desktop|laptop|lock ?screen|home ?screen)\\s+)*(?:wallpaper|lock ?screen|screensaver)"
        let owner = "(?:\\s+(?:for|on)\\s+(?:my|an?|the)\\s+\\S+?)?"
        var left = words
        for pattern in ["^(?:an?\\s+|my\\s+)?\(screen)\(owner)(?:\\s+(?:of|with|showing)\\b|\\s*[,:.-]|$)\\s*", ",\\s*\(screen)\(owner)\\s*$"] {
            left = left.replacingOccurrences(of: pattern, with: "", options: [.regularExpression, .caseInsensitive])
        }
        return left.trimmingCharacters(in: .whitespaces).isEmpty ? words : left
    }

    /// The one name an English idea gives without quotation marks: "a bakery called Crumb", "my gym Iron Bear".
    /// It is words with capitals that nothing follows, or that a comma does, and not a place or a day, which
    /// come after "in" or a number. Two names, or none, are left to the model.
    private static func name(in words: String) -> String? {
        let pattern = #"(?<=\p{Ll}\s)(\p{Lu}[\p{L}\d'’&-]*(?:\s+(?:&|and|of|the)?\s*\p{Lu}[\p{L}\d'’&-]*)*)(?=\s*(?:[,.;:!?]|$))"#
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return nil }
        let places: Set<String> = ["in", "at", "from", "to", "near", "of", "on", "by", "the", "this", "next", "every", "style"]
        let found = regex.matches(in: words, range: NSRange(words.startIndex..., in: words)).compactMap { match -> String? in
            guard let range = Range(match.range(at: 1), in: words) else { return nil }
            let before = words[..<range.lowerBound].split(whereSeparator: \.isWhitespace).last.map { $0.lowercased() }
            return before.map(places.contains) == true ? nil : String(words[range])
        }
        return found.count == 1 ? found[0] : nil
    }
}
