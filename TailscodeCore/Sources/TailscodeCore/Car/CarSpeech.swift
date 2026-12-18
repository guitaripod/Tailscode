import Foundation

/// Text made fit to be heard: what an agent wrote is markdown full of code, paths and links, and none of that can be
/// listened to at the wheel. Code and links are dropped, a path is said by its file's name, marks are taken out, and an
/// account is cut to its first sentences.
public enum CarSpeech {
    /// The most words a told answer takes before it is cut at a sentence's end.
    public static let toldWordLimit = 26

    /// Prose to be heard: no code, no links, no paths, no markdown, at most `limit` words, ending on a sentence where it
    /// can.
    public static func plain(_ text: String, limit: Int = toldWordLimit) -> String {
        var kept: [String] = []
        var fenced = false
        for line in text.components(separatedBy: .newlines) {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed.hasPrefix("```") || trimmed.hasPrefix("~~~") {
                fenced.toggle()
                continue
            }
            if fenced || trimmed.hasPrefix("|") || trimmed.hasPrefix("    ") { continue }
            kept.append(trimmed)
        }
        var words: [String] = []
        for raw in kept.joined(separator: " ").split(whereSeparator: \.isWhitespace) {
            if let word = spoken(String(raw)) { words.append(word) }
        }
        var sentence = words.joined(separator: " ")
        sentence = inlineCode(sentence)
        sentence = sentence.replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespaces)
        return cut(sentence, limit: limit)
    }

    /// A shell command as it is read out: every word of it, with its punctuation said the way a person would say it.
    public static func command(_ command: String) -> String {
        let flat = command.replacingOccurrences(of: "\\\\\\n", with: " ", options: .regularExpression)
            .split(whereSeparator: \.isWhitespace).joined(separator: " ")
        var said = flat
        for (mark, word) in [
            ("&&", " and then "), ("||", " or else "), ("|", " piped to "), (";", " then "), (">>", " appended to "),
            ("2>&1", ""), (">", " into "),
        ] {
            said = said.replacingOccurrences(of: mark, with: word)
        }
        return said.replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespaces)
    }

    /// A file as it is said: its name, never the folders above it.
    public static func file(_ path: String) -> String {
        let name = (path as NSString).lastPathComponent
        return name.isEmpty ? path : name
    }

    /// A chat's title as it is said before what happened in it: at most eight words, and never a path.
    public static func title(_ title: String) -> String {
        let words = title.split(whereSeparator: \.isWhitespace).compactMap { spoken(String($0)) }
        let short = words.prefix(8).joined(separator: " ")
        return short.isEmpty ? Localized.text("A chat") : short
    }

    public static func words(in text: String) -> Int {
        text.split(whereSeparator: \.isWhitespace).count
    }

    /// One word as it is said, or nil when it is not said at all: a link, a bare mark.
    private static func spoken(_ word: String) -> String? {
        var word = word
        for mark in ["**", "__", "~~"] { word = word.replacingOccurrences(of: mark, with: "") }
        while let first = word.first, "#>*-+•".contains(first), word.count > 1 || "#>*•".contains(first) {
            word.removeFirst()
        }
        if word.isEmpty { return nil }
        let lowered = word.lowercased()
        if lowered.hasPrefix("http://") || lowered.hasPrefix("https://") || lowered.hasPrefix("www.") {
            return nil
        }
        if let open = word.firstIndex(of: "["), let close = word.firstIndex(of: "]"), open < close {
            word = String(word[word.index(after: open)..<close])
        }
        if word.hasPrefix("(http") { return nil }
        let core = word.trimmingCharacters(in: CharacterSet(charactersIn: "`.,;:!?()\"'"))
        if core.contains("/"), core.count > 2, !core.hasPrefix("/") || core.dropFirst().contains("/") {
            let tail = word.hasSuffix(".") || word.hasSuffix(",") ? String(word.last!) : ""
            return file(core) + tail
        }
        return word
    }

    /// Inline code: a short span is said as words, a long one is dropped.
    private static func inlineCode(_ text: String) -> String {
        guard text.contains("`") else { return text }
        var result = ""
        var span = ""
        var inside = false
        for character in text {
            if character == "`" {
                if inside {
                    if words(in: span) <= 3 { result += span }
                    span = ""
                }
                inside.toggle()
            } else if inside {
                span.append(character)
            } else {
                result.append(character)
            }
        }
        if inside { result += span }
        return result
    }

    /// Cuts at the last sentence that ends within `limit` words, or at `limit` words when the first sentence is longer.
    static func cut(_ text: String, limit: Int) -> String {
        let words = text.split(separator: " ")
        guard words.count > limit else { return text }
        var end = 0
        for (index, word) in words.prefix(limit).enumerated() where word.hasSuffix(".") || word.hasSuffix("!")
            || word.hasSuffix("?")
        {
            end = index + 1
        }
        if end > 0 { return words.prefix(end).joined(separator: " ") }
        return words.prefix(limit).joined(separator: " ") + "…"
    }
}
