import Foundation

/// One block of a reply's Markdown, as much as Clean needs to know about it: what it is, its words
/// without the marker, and how to write it back.
public struct CleanBlock: Sendable, Equatable {
    public enum Kind: Sendable, Equatable {
        case paragraph
        /// A `#` heading, or a line set wholly in bold, which agents use as one (level 0).
        case heading(Int)
        case item(depth: Int, marker: String)
        case code
        case table
        case quote
        case rule
    }

    public var kind: Kind
    /// The words without a list marker, heading hashes or quote marks; code and tables whole.
    public var body: String

    public init(kind: Kind, body: String) {
        self.kind = kind
        self.body = body
    }

    /// Never rewritten or cut by a model: code and tables are carried whole or left out whole.
    public var isVerbatim: Bool {
        switch kind {
        case .code, .table: true
        default: false
        }
    }

    public var isHeading: Bool {
        if case .heading = kind { return true }
        return false
    }

    public var isItem: Bool {
        if case .item = kind { return true }
        return false
    }

    public var depth: Int {
        if case .item(let depth, _) = kind { return depth }
        return 0
    }

    /// The block as Markdown.
    public var markdown: String {
        switch kind {
        case .paragraph, .code, .table: body
        case .heading(let level): level == 0 ? "**\(body)**" : String(repeating: "#", count: level) + " " + body
        case .item(let depth, let marker): String(repeating: "  ", count: depth) + marker + " " + body
        case .quote: body.split(separator: "\n", omittingEmptySubsequences: false).map { "> " + $0 }.joined(separator: "\n")
        case .rule: "---"
        }
    }
}

/// Reads a reply into blocks and sentences and writes blocks back, without a Markdown library: the
/// same few rules every client's renderer follows, and nothing that costs the size of a
/// conversation.
public enum CleanText {
    public static func blocks(_ text: String) -> [CleanBlock] {
        var blocks: [CleanBlock] = []
        var paragraph: [String] = []
        var fence: (marker: String, lines: [String])?
        var table: [String] = []
        var quote: [String] = []

        func flushParagraph() {
            guard !paragraph.isEmpty else { return }
            blocks.append(CleanBlock(kind: .paragraph, body: paragraph.joined(separator: "\n")))
            paragraph.removeAll()
        }
        func flushTable() {
            guard !table.isEmpty else { return }
            blocks.append(CleanBlock(kind: .table, body: table.joined(separator: "\n")))
            table.removeAll()
        }
        func flushQuote() {
            guard !quote.isEmpty else { return }
            blocks.append(CleanBlock(kind: .quote, body: quote.joined(separator: "\n")))
            quote.removeAll()
        }
        func flushAll() {
            flushParagraph()
            flushTable()
            flushQuote()
        }

        for raw in Self.lines(of: text) {
            let line = String(raw)
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if var open = fence {
                open.lines.append(line)
                if trimmed.hasPrefix(open.marker) && trimmed.allSatisfy({ $0 == open.marker.first }) {
                    blocks.append(CleanBlock(kind: .code, body: open.lines.joined(separator: "\n")))
                    fence = nil
                } else {
                    fence = open
                }
                continue
            }
            if trimmed.hasPrefix("```") || trimmed.hasPrefix("~~~") {
                flushAll()
                fence = (String(trimmed.prefix(3)), [line])
                continue
            }
            if trimmed.isEmpty {
                flushAll()
                continue
            }
            if trimmed.hasPrefix("|") {
                flushParagraph()
                flushQuote()
                table.append(line)
                continue
            }
            flushTable()
            if trimmed.hasPrefix(">") {
                flushParagraph()
                quote.append(String(trimmed.dropFirst()).trimmingCharacters(in: .whitespaces))
                continue
            }
            flushQuote()
            if let heading = Self.heading(trimmed) {
                flushParagraph()
                blocks.append(heading)
                continue
            }
            if ["---", "***", "___"].contains(trimmed) {
                flushParagraph()
                blocks.append(CleanBlock(kind: .rule, body: ""))
                continue
            }
            if let item = Self.item(line) {
                flushParagraph()
                blocks.append(item)
                continue
            }
            if paragraph.isEmpty, let last = blocks.last, last.isItem, line.first == " " || line.first == "\t" {
                blocks[blocks.count - 1].body += " " + trimmed
                continue
            }
            paragraph.append(trimmed)
        }
        if let open = fence { blocks.append(CleanBlock(kind: .code, body: open.lines.joined(separator: "\n"))) }
        flushAll()
        return blocks
    }

    /// The lines of a text, found by their bytes: walking a whole reply letter by letter for where
    /// its lines end cost more than reading them. A line feed behind a carriage return is one letter
    /// with it, so it parts nothing.
    static func lines(of text: String) -> [Substring] {
        let bytes = text.utf8
        var lines: [Substring] = []
        var start = bytes.startIndex
        var index = start
        var previous: UInt8 = 0
        while index < bytes.endIndex {
            let byte = bytes[index]
            let next = bytes.index(after: index)
            if byte == UInt8(ascii: "\n"), previous != UInt8(ascii: "\r") {
                lines.append(text[start..<index])
                start = next
            }
            previous = byte
            index = next
        }
        lines.append(text[start...])
        return lines
    }

    private static func heading(_ trimmed: String) -> CleanBlock? {
        if trimmed.hasPrefix("#") {
            let hashes = trimmed.prefix { $0 == "#" }.count
            let rest = trimmed.dropFirst(hashes)
            guard hashes <= 6, rest.first == " " else { return nil }
            return CleanBlock(kind: .heading(hashes), body: rest.trimmingCharacters(in: .whitespaces))
        }
        guard trimmed.count > 4, trimmed.hasPrefix("**"), trimmed.hasSuffix("**") || trimmed.hasSuffix("**:") else {
            return nil
        }
        var inner = trimmed.dropFirst(2)
        if inner.hasSuffix(":") { inner = inner.dropLast() }
        inner = inner.dropLast(2)
        guard !inner.contains("**") else { return nil }
        return CleanBlock(kind: .heading(0), body: String(inner))
    }

    private static func item(_ line: String) -> CleanBlock? {
        let indent = line.prefix { $0 == " " || $0 == "\t" }
        let width = indent.reduce(0) { $0 + ($1 == "\t" ? 4 : 1) }
        let rest = line.dropFirst(indent.count)
        var marker = ""
        if let first = rest.first, "-*+•".contains(first), rest.dropFirst().first == " " {
            marker = String(first)
        } else {
            let digits = rest.prefix { $0.isNumber }
            let after = rest.dropFirst(digits.count)
            guard !digits.isEmpty, digits.count <= 3, let dot = after.first, dot == "." || dot == ")",
                after.dropFirst().first == " "
            else { return nil }
            marker = String(digits) + String(dot)
        }
        let body = rest.dropFirst(marker.count).trimmingCharacters(in: .whitespaces)
        guard !body.isEmpty else { return nil }
        return CleanBlock(kind: .item(depth: min(4, width / 2), marker: marker), body: body)
    }

    /// Writes blocks back: list items close together, everything else a paragraph apart.
    public static func markdown(_ blocks: [CleanBlock]) -> String {
        var out = ""
        var previous: CleanBlock?
        for block in blocks {
            if let previous { out += previous.isItem && block.isItem ? "\n" : "\n\n" }
            out += block.markdown
            previous = block
        }
        return out
    }

    private static let abbreviations: Set<String> = [
        "e.g", "i.e", "etc", "vs", "approx", "mr", "mrs", "ms", "dr", "st", "cf", "al", "ca", "incl",
    ]

    /// Abbreviations that only stand before a number ("No. 5", "fig. 2"): before a word, "no." is
    /// the end of a sentence ("I'd say no. A chat…").
    private static let numberedAbbreviations: Set<String> = ["no", "fig", "vol", "nr"]

    /// A run of prose cut into sentences: a stop, a question or an exclamation mark, then a space
    /// and something that starts a sentence. A dot inside a version, a file name or an
    /// abbreviation does not end one. Read scalar by scalar, since every mark it looks for is a
    /// scalar of its own, and the rules cut each reply into sentences several times.
    public static func sentences(_ text: String) -> [String] {
        cut.value(of: text, readSentences)
    }

    private static let cut = CleanMemo<[String]>()

    private static func readSentences(_ text: String) -> [String] {
        let scalars = Array(text.unicodeScalars)
        var out: [String] = []
        var start = 0
        var index = 0
        var depth = 0
        var inCode = false
        while index < scalars.count {
            let scalar = scalars[index]
            if scalar == "`" { inCode.toggle() }
            if !inCode {
                if scalar == "(" { depth += 1 }
                if scalar == ")" { depth = max(0, depth - 1) }
            }
            if !inCode, depth == 0, Self.stops(scalar) {
                var end = index + 1
                while end < scalars.count, Self.stops(scalars[end]) || Self.closes(scalars[end]) { end += 1 }
                if end >= scalars.count {
                    index = end
                    break
                }
                if scalars[end].properties.isWhitespace {
                    var next = end
                    while next < scalars.count, scalars[next].properties.isWhitespace { next += 1 }
                    let opens = next >= scalars.count || Self.opensSentence(scalars[next])
                    if opens && !Self.endsAbbreviation(scalars, at: index, before: next) {
                        let sentence = Self.text(scalars[start..<end]).trimmingCharacters(in: .whitespacesAndNewlines)
                        if !sentence.isEmpty { out.append(sentence) }
                        start = next
                        index = next
                        continue
                    }
                }
            }
            index += 1
        }
        let tail = Self.text(scalars[min(start, scalars.count)...]).trimmingCharacters(in: .whitespacesAndNewlines)
        if !tail.isEmpty { out.append(tail) }
        return out
    }

    private static func text(_ scalars: ArraySlice<Unicode.Scalar>) -> String {
        var view = String.UnicodeScalarView()
        view.append(contentsOf: scalars)
        return String(view)
    }

    private static func stops(_ scalar: Unicode.Scalar) -> Bool {
        switch scalar {
        case ".", "!", "?", "\u{2026}": return true
        default: return false
        }
    }

    private static func closes(_ scalar: Unicode.Scalar) -> Bool {
        switch scalar {
        case "\"", "'", "\u{201D}", "\u{2019}", ")", "*": return true
        default: return false
        }
    }

    private static func opensSentence(_ scalar: Unicode.Scalar) -> Bool {
        switch scalar {
        case "\"", "'", "\u{201C}", "\u{2018}", "*", "`", "[", "(", "_": return true
        default: break
        }
        let properties = scalar.properties
        return properties.isUppercase || properties.numericType != nil
            || (properties.isAlphabetic && !properties.isLowercase)
    }

    private static func endsAbbreviation(_ scalars: [Unicode.Scalar], at index: Int, before next: Int) -> Bool {
        guard scalars[index] == "." else { return false }
        var start = index
        while start > 0, scalars[start - 1].properties.isAlphabetic || scalars[start - 1] == "." { start -= 1 }
        let word = text(scalars[start..<index]).lowercased()
        if abbreviations.contains(word) { return true }
        if numberedAbbreviations.contains(word) { return next < scalars.count && scalars[next].properties.numericType != nil }
        return index - start == 1 && scalars[start].properties.isAlphabetic && index >= 2 && scalars[index - 2] == "."
    }

    /// Words a person reads: anything between spaces that holds a letter or a digit.
    public static func words(_ text: String) -> Int { counted.value(of: text) { count($0, upTo: .max) } }

    private static let counted = CleanMemo<Int>()

    /// Whether a text has more than `limit` words, told as soon as it does rather than by counting
    /// them all.
    static func hasMore(than limit: Int, _ text: String) -> Bool { count(text, upTo: limit + 1) > limit }

    private static func count(_ text: String, upTo limit: Int) -> Int {
        var count = 0
        var counted = false
        for scalar in text.unicodeScalars {
            if isSpace(scalar) {
                counted = false
            } else if !counted, isReadable(scalar) {
                count += 1
                counted = true
                if count >= limit { return count }
            }
        }
        return count
    }

    /// Nearly every scalar of a reply is ASCII, where asking a character set costs many times the
    /// comparison.
    private static func isSpace(_ scalar: Unicode.Scalar) -> Bool {
        guard scalar.isASCII else { return CharacterSet.whitespacesAndNewlines.contains(scalar) }
        return scalar == " " || (9...13).contains(scalar.value)
    }

    private static func isReadable(_ scalar: Unicode.Scalar) -> Bool {
        guard scalar.isASCII else { return CharacterSet.alphanumerics.contains(scalar) }
        return ("a"..."z").contains(scalar) || ("A"..."Z").contains(scalar) || ("0"..."9").contains(scalar)
    }

    /// The prose words of blocks: code and tables are not reading.
    public static func proseWords(_ blocks: [CleanBlock]) -> Int {
        blocks.filter { !$0.isVerbatim }.reduce(0) { $0 + words($1.body) }
    }

    /// The text without Markdown emphasis, for a model and for comparing facts. Most sentences hold
    /// none, which their bytes say without the text being searched twice.
    public static func plain(_ text: String) -> String {
        guard holdsEmphasis(text) else { return text }
        return text.replacingOccurrences(of: "**", with: "").replacingOccurrences(of: "__", with: "")
    }

    /// Whether two stars or two underscores stand side by side.
    private static func holdsEmphasis(_ text: String) -> Bool {
        var previous: UInt8 = 0
        for byte in text.utf8 {
            if byte == previous, byte == UInt8(ascii: "*") || byte == UInt8(ascii: "_") { return true }
            previous = byte
        }
        return false
    }

    /// Small words a clipped line never ends on: an article or a joint with nothing after it.
    private static let danglers: Set<String> = [
        "a", "an", "the", "of", "to", "and", "or", "but", "in", "on", "for", "with", "as", "at", "by", "is", "are", "that",
    ]

    /// The clauses of a long sentence that hold these numbers, word for word, as a sentence of their
    /// own: clauses side by side stay joined, one too short to say anything takes the clause before
    /// it, and the sentence comes back whole when that is most of it.
    static func clauses(of sentence: String, holding numbers: Set<String>) -> String {
        let parts = Self.clauseParts(sentence)
        var kept = Set<Int>()
        for (index, part) in parts.enumerated() where !CleanFacts(part).numbers.isDisjoint(with: numbers) {
            kept.insert(index)
            if index > 0, words(part) < 4 { kept.insert(index - 1) }
        }
        var runs: [String] = []
        for index in kept.sorted() {
            if kept.contains(index - 1), !runs.isEmpty {
                runs[runs.count - 1] += " " + parts[index]
            } else {
                runs.append(parts[index])
            }
        }
        let said = runs.map(Self.standingAlone).joined(separator: " ")
        let holdsAll = numbers.isSubset(of: CleanFacts(said).numbers)
        guard !said.isEmpty, holdsAll, words(said) * 4 < words(sentence) * 3 else { return sentence }
        return said
    }

    /// A sentence cut after each comma, semicolon, colon or dash that stands outside brackets,
    /// quotes and code.
    private static func clauseParts(_ sentence: String) -> [String] {
        var parts: [String] = []
        var current: [Substring] = []
        var depth = 0
        var isQuoted = false
        var isCode = false
        for word in sentence.split(separator: " ", omittingEmptySubsequences: true) {
            for character in word {
                switch character {
                case "`": isCode.toggle()
                case "\"" where !isCode: isQuoted.toggle()
                case "\u{201C}" where !isCode: isQuoted = true
                case "\u{201D}" where !isCode: isQuoted = false
                case "(", "[": if !isCode { depth += 1 }
                case ")", "]": if !isCode { depth = max(0, depth - 1) }
                default: break
                }
            }
            current.append(word)
            guard depth == 0, !isQuoted, !isCode, let last = word.last, ",;:—–".contains(last) || word == "-" else { continue }
            parts.append(current.joined(separator: " "))
            current = []
        }
        if !current.isEmpty { parts.append(current.joined(separator: " ")) }
        return parts
    }

    /// A clause as a sentence: no joining word before it, no comma after it, a capital and a stop.
    private static func standingAlone(_ clause: String) -> String {
        var out = clause
        for joint in ["and ", "but ", "or ", "so "] where out.hasPrefix(joint) {
            out = String(out.dropFirst(joint.count))
            break
        }
        while let last = out.last, ",;:-—– ".contains(last) { out.removeLast() }
        if out.components(separatedBy: "**").count % 2 == 0 { out = out.replacingOccurrences(of: "**", with: "") }
        guard let first = out.first else { return "" }
        out = first.uppercased() + out.dropFirst()
        if let last = out.last, !".!?".contains(last) { out += "." }
        return out
    }

    /// The sentence held to `limit` words: whole when it fits, otherwise cut at the last clause
    /// boundary (a comma, semicolon, colon or dash) that leaves at least half of `limit`, and only
    /// failing that at a word (`clip`).
    public static func clause(_ text: String, words limit: Int) -> String {
        let parts = text.split(separator: " ", omittingEmptySubsequences: true)
        guard parts.count > limit else { return text }
        let floor = max(3, limit / 2)
        for end in stride(from: limit, through: floor, by: -1) {
            let last = parts[end - 1]
            let breaks = last.hasSuffix(",") || last.hasSuffix(";") || last.hasSuffix(":")
                || (end < parts.count && ["—", "–", "-"].contains(String(parts[end])))
            guard breaks else { continue }
            let kept = parts.prefix(end).joined(separator: " ")
            guard kept.filter({ $0 == "(" }).count == kept.filter({ $0 == ")" }).count else { continue }
            return clip(kept + " x", words: end)
        }
        return clip(text, words: limit)
    }

    /// The first `limit` words of a sentence, cut at a word, never inside an open parenthesis or on a dangling article, and closed with an ellipsis.
    public static func clip(_ text: String, words limit: Int) -> String {
        let parts = text.split(separator: " ", omittingEmptySubsequences: true)
        guard parts.count > limit else { return text }
        var kept = Array(parts.prefix(limit))
        if let open = kept.lastIndex(where: { $0.contains("(") }), !kept[open...].contains(where: { $0.contains(")") }), open > 0 {
            kept.removeSubrange(open...)
        }
        while kept.count > 1, let last = kept.last, danglers.contains(last.lowercased()) { kept.removeLast() }
        var cut = kept.joined(separator: " ")
        while let last = cut.last, ",;:-–(".contains(last) { cut.removeLast() }
        let opens = cut.components(separatedBy: "**").count - 1
        if opens % 2 == 1 { cut += "**" }
        return cut + "\u{2026}"
    }
}
