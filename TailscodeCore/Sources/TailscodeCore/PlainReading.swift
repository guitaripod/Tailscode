import CodingAgentKit
import Foundation

/// An answer's words with its markdown taken off, for a paste into a place that shows the marks as
/// punctuation: a mail, a chat, a form. What the marks said that a reader still needs is kept in
/// plain characters: a list stays a list, a link says its address after its words, a table is a line
/// per row with a tab between cells, and code is byte for byte what it was.
public enum PlainReading {
    /// What every client calls the verb, beside Copy.
    public static var title: String { Localized.text("Copy as Plain Text") }

    public static func words(_ markdown: String) -> String {
        MessageSegment.split(MarkdownBreaks.resolve(markdown)).compactMap { segment -> String? in
            switch segment {
            case .prose(let text): return prose(text)
            case .code(_, let body): return body
            case .table(let table): return self.table(table)
            case .picture: return nil
            }
        }
        .filter { !$0.isEmpty }
        .joined(separator: "\n\n")
    }

    /// A message's own words, thoughts and harness markup left out (`MessageHover.words`), unmarked.
    public static func words(of message: ChatMessage) -> String { words(MessageHover.words(of: message)) }

    public static func table(_ table: MarkdownTable) -> String {
        ([table.header] + table.rows.indices.map(table.cells(in:)))
            .map { $0.map(inline).joined(separator: "\t") }
            .joined(separator: "\n")
    }

    private static func prose(_ text: String) -> String {
        var lines: [String] = []
        for raw in text.components(separatedBy: "\n") {
            guard let line = line(raw) else { continue }
            if line.isEmpty, lines.last?.isEmpty != false { continue }
            lines.append(line)
        }
        while lines.last?.isEmpty == true { lines.removeLast() }
        return lines.joined(separator: "\n")
    }

    /// One line without the mark that leads it, or nil for a rule, which is nothing but a mark.
    private static func line(_ raw: String) -> String? {
        let indent = String(raw.prefix { $0 == " " || $0 == "\t" })
        var body = raw.trimmingCharacters(in: .whitespaces)
        guard !["---", "***", "___"].contains(body) else { return nil }
        while body.hasPrefix("> ") || body == ">" {
            body = String(body.dropFirst()).trimmingCharacters(in: .whitespaces)
        }
        let hashes = body.prefix { $0 == "#" }.count
        if (1...6).contains(hashes), body.dropFirst(hashes).first == " " {
            return inline(body.dropFirst(hashes).trimmingCharacters(in: .whitespaces))
        }
        guard let bullet = ["- ", "* ", "+ "].first(where: body.hasPrefix) else {
            return body.isEmpty ? "" : indent + inline(body)
        }
        let item = body.dropFirst(bullet.count).trimmingCharacters(in: .whitespaces)
        for (box, glyph) in [("[ ] ", "☐ "), ("[x] ", "☑ "), ("[X] ", "☑ ")] where item.hasPrefix(box) {
            return indent + glyph + inline(String(item.dropFirst(box.count)))
        }
        return indent + "- " + inline(item)
    }

    /// The marks inside a line. Code, escaped characters and addresses are lifted out before the
    /// emphasis is read and put back after it, so an underscore in a path or a link never reads as one.
    private static func inline(_ text: String) -> String {
        guard text.contains(where: { "`\\[<*_~".contains($0) }) else { return text }
        var held: [String] = []
        func hold(_ words: String) -> String {
            held.append(words)
            return "\(opening)\(held.count - 1)\(closing)"
        }
        var line = replacing(Pattern.literal, in: text) { groups in
            guard let code = groups[2] else { return hold(groups[3] ?? "") }
            let padded = code.count > 2 && code.hasPrefix(" ") && code.hasSuffix(" ")
            return hold(padded ? String(code.dropFirst().dropLast()) : code)
        }
        line = replacing(Pattern.link, in: line) { groups in
            hold(link(unstressed(groups[1] ?? ""), to: groups[2] ?? ""))
        }
        line = replacing(Pattern.bracketed, in: line) { groups in hold(groups[1] ?? "") }
        for span in Autolink.spans(in: line).reversed() {
            line.replaceSubrange(span.range, with: hold(span.text))
        }
        line = unstressed(line)
        for index in held.indices.reversed() {
            line = line.replacingOccurrences(of: "\(opening)\(index)\(closing)", with: held[index])
        }
        return line
    }

    private static func link(_ label: String, to address: String) -> String {
        guard !label.isEmpty else { return address }
        guard !address.isEmpty, !address.hasSuffix(label) else { return address.isEmpty ? label : address }
        return "\(label) (\(address))"
    }

    private static func unstressed(_ text: String) -> String {
        Pattern.emphasis.reduce(text) { words, pattern in replacing(pattern, in: words) { $0[1] ?? "" } }
    }

    private static func replacing(
        _ pattern: NSRegularExpression, in text: String, with words: ([String?]) -> String
    ) -> String {
        let source = text as NSString
        var result = ""
        var cursor = 0
        for match in pattern.matches(in: text, range: NSRange(location: 0, length: source.length)) {
            result += source.substring(with: NSRange(location: cursor, length: match.range.location - cursor))
            result += words(
                (0..<match.numberOfRanges).map { group in
                    let range = match.range(at: group)
                    return range.location == NSNotFound ? nil : source.substring(with: range)
                })
            cursor = match.range.location + match.range.length
        }
        return result + source.substring(from: cursor)
    }

    /// Private-use characters no agent writes, around the number of a run that was lifted out.
    private static let opening = "\u{E000}"
    private static let closing = "\u{E001}"

    private enum Pattern {
        /// A code span of any number of backticks, or a mark escaped with a backslash.
        static let literal = made(#"(?<!`)(`+)(?!`)(.+?)(?<!`)\1(?!`)|\\([`*_\[\]~#])"#)
        static let link = made(#"!?\[([^\[\]]*)\]\(\s*<?([^()\s<>]*(?:\([^()\s]*\)[^()\s<>]*)*)>?(?:\s+"[^"]*")?\s*\)"#)
        static let bracketed = made(#"<((?:https?://|mailto:)[^<>\s]+)>"#)
        /// Bold before italic, so two stars are never read as two italics. The marks touch what they
        /// stress and underscores stand outside a word, so `2 * 3 * 4` and `snake_case` keep theirs.
        static let emphasis = [
            made(#"\*\*(?=\S)(.+?)(?<=\S)\*\*"#),
            made(#"(?<![\p{L}\p{N}_])__(?=\S)(.+?)(?<=\S)__(?![\p{L}\p{N}_])"#),
            made(#"~~(?=\S)(.+?)(?<=\S)~~"#),
            made(#"(?<![\p{L}\p{N}*])\*(?=[^\s*])(.+?)(?<=[^\s*])\*(?!\*)"#),
            made(#"(?<![\p{L}\p{N}_])_(?=[^\s_])(.+?)(?<=[^\s_])_(?![\p{L}\p{N}_])"#),
        ]

        private static func made(_ pattern: String) -> NSRegularExpression {
            try! NSRegularExpression(pattern: pattern)
        }
    }
}
