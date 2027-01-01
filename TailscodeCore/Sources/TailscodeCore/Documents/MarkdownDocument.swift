import Foundation

/// A Markdown file read into the pieces a client draws: Core's one reading of it, so a plan looks the
/// same on every screen and no client parses Markdown of its own.
///
/// It reads what agents and READMEs are written in (CommonMark, GitHub's tables, task lists, boxed
/// notes, footnotes and folds, and the HTML people centre pictures with) and shows what it does not
/// know as the words it is. Nothing in a file can make it fail.
public struct MarkdownDocument: Sendable, Equatable {
    public private(set) var facts: [DocumentFact] = []
    public private(set) var blocks: [DocumentBlock] = []
    public private(set) var outline: [DocumentHeading] = []
    /// What the document calls itself, or nil.
    public private(set) var title: String?

    public init(_ source: String) {
        var lines = source.replacingOccurrences(of: "\r\n", with: "\n").components(separatedBy: "\n")
        if lines.first?.hasPrefix("\u{FEFF}") == true { lines[0].removeFirst() }
        (facts, lines) = Self.facts(lines)
        var parser = MarkdownParser(DocumentMarkup.resolved(lines))
        blocks = parser.document()
        outline = parser.outline
        title = facts.first { $0.name.lowercased() == "title" }?.value ?? outline.first?.title
    }

    public var plain: String { blocks.map(\.plain).joined(separator: "\n") }

    func glance(name: String, bytes: Int) -> DocumentGlance {
        let said = Self.firstWords(blocks)
        return DocumentGlance(
            kind: .markdown, title: title ?? name, excerpt: String(said.prefix(280)),
            minutes: DocumentWords.reading(plain), bytes: bytes)
    }

    private static func firstWords(_ blocks: [DocumentBlock]) -> String {
        for block in blocks {
            switch block.kind {
            case .paragraph, .item:
                let words = block.plain.split(whereSeparator: \.isNewline).joined(separator: " ")
                if !words.isEmpty { return words }
            case .quote(_, let inner):
                let words = firstWords(inner)
                if !words.isEmpty { return words }
            default: continue
            }
        }
        return ""
    }

    /// The `key: value` lines a file may open with between two `---`, and the lines after them.
    private static func facts(_ lines: [String]) -> ([DocumentFact], [String]) {
        guard lines.first?.trimmingCharacters(in: .whitespaces) == "---",
            let end = lines.dropFirst().prefix(80).firstIndex(where: {
                ["---", "..."].contains($0.trimmingCharacters(in: .whitespaces))
            })
        else { return ([], lines) }
        var facts: [DocumentFact] = []
        for line in lines[1..<end] {
            let bare = line.trimmingCharacters(in: .whitespaces)
            guard !bare.isEmpty, !bare.hasPrefix("#") else { continue }
            if let colon = bare.firstIndex(of: ":"), !bare.hasPrefix("- "), bare[..<colon].allSatisfy({ !$0.isWhitespace }) {
                let value = bare[bare.index(after: colon)...].trimmingCharacters(in: .whitespaces)
                facts.append(DocumentFact(name: String(bare[..<colon]), value: unquoted(value)))
            } else if !facts.isEmpty {
                let more = unquoted(bare.hasPrefix("- ") ? String(bare.dropFirst(2)) : bare)
                let held = facts[facts.count - 1].value
                facts[facts.count - 1].value = held.isEmpty ? more : held + ", " + more
            } else {
                return ([], lines)
            }
        }
        return (facts.filter { !$0.value.isEmpty }, Array(lines[(end + 1)...]))
    }

    private static func unquoted(_ value: String) -> String {
        if value.hasPrefix("["), value.hasSuffix("]") {
            return value.dropFirst().dropLast().split(separator: ",").map { unquoted($0.trimmingCharacters(in: .whitespaces)) }
                .joined(separator: ", ")
        }
        guard value.count > 1, let first = value.first, first == value.last, first == "\"" || first == "'" else {
            return [">", "|", ">-", "|-"].contains(value) ? "" : value
        }
        return String(value.dropFirst().dropLast())
    }
}

/// The reading itself, a line at a time.
private struct MarkdownParser {
    private(set) var outline: [DocumentHeading] = []
    private var lines: [String]
    private var targets: [String: String] = [:]
    private var anchors: [String: Int] = [:]
    /// The lists the line being read stands in: where each one's mark is.
    private var lists: [Int] = []
    private static let deepest = 12

    init(_ lines: [String]) {
        self.lines = lines
        takeTargets()
    }

    mutating func document() -> [DocumentBlock] { blocks(lines, level: 0) }

    /// Takes the lines that only say where a `[label]` leads out of the text, and keeps what they say.
    private mutating func takeTargets() {
        var fence: Substring?
        lines = lines.filter { line in
            let bare = line.drop { $0 == " " }
            if let open = fence {
                if DocumentMarkup.closes(bare, open) { fence = nil }
                return true
            }
            if let marker = DocumentMarkup.fenceMarker(bare) {
                fence = marker
                return true
            }
            guard line.count - bare.count < 4, bare.first == "[", !bare.hasPrefix("[^"),
                let close = bare.range(of: "]:"), !bare[..<close.lowerBound].dropFirst().contains("[")
            else { return true }
            let words = bare[close.upperBound...].split(whereSeparator: \.isWhitespace)
            guard let target = words.first, words.count == 1 || "\"'(".contains(words[1].first ?? " ") else { return true }
            let label = bare[bare.index(after: bare.startIndex)..<close.lowerBound].lowercased()
            targets[label] = target.trimmingCharacters(in: CharacterSet(charactersIn: "<>"))
            return false
        }
    }

    private mutating func blocks(_ lines: [String], level: Int) -> [DocumentBlock] {
        let outer = lists
        lists = []
        defer { lists = outer }
        var found: [DocumentBlock] = []
        var index = 0
        var afterBlank = true
        while index < lines.count {
            let line = lines[index]
            let bare = line.drop { $0 == " " || $0 == "\t" }
            guard !bare.allSatisfy(\.isWhitespace) else {
                afterBlank = true
                index += 1
                continue
            }
            defer { afterBlank = false }
            let indent = Self.indent(line)
            if let mark = Self.listMark(bare), indent < 4 || !lists.isEmpty {
                while let last = lists.last, indent <= last + 1 { lists.removeLast() }
                lists.append(indent)
                let depth = min(lists.count, 8)
                let (text, next) = gather(bare.dropFirst(mark.length), lines, from: index + 1)
                index = next
                let item = Self.task(text, mark.kind)
                if let marker = DocumentMarkup.fenceMarker(Substring(item.text)) {
                    let (code, end) = Self.code(lines, from: index, marker, indent: indent + 2)
                    found.append(DocumentBlock(.item(item.mark, ""), depth: depth))
                    found.append(DocumentBlock(.code(language: Self.language(item.text, marker), source: code), depth: depth))
                    index = end
                } else {
                    found.append(DocumentBlock(.item(item.mark, inline(item.text)), depth: depth))
                }
                continue
            }
            if afterBlank || Self.startsBlock(bare) {
                while let last = lists.last, indent <= last + 1 { lists.removeLast() }
            }
            let depth = min(lists.count, 8)
            if let marker = DocumentMarkup.fenceMarker(bare) {
                let (code, next) = Self.code(lines, from: index + 1, marker, indent: indent)
                found.append(DocumentBlock(.code(language: Self.language(String(bare), marker), source: code), depth: depth))
                index = next
            } else if afterBlank, lists.isEmpty, indent >= 4 {
                let (code, next) = Self.indented(lines, from: index)
                found.append(DocumentBlock(.code(language: nil, source: code)))
                index = next
            } else if let heading = Self.heading(bare) {
                var text = heading.text
                index += 1
                while text.isEmpty, index < lines.count, !lines[index].allSatisfy(\.isWhitespace) {
                    text = lines[index].trimmingCharacters(in: .whitespaces)
                    index += 1
                }
                if !text.isEmpty { found.append(self.heading(heading.level, text)) }
            } else if Self.isRule(bare) {
                found.append(DocumentBlock(.rule))
                index += 1
            } else if let scanned = MarkdownTable.scan(lines, from: index) {
                found.append(DocumentBlock(.table(resolved(scanned.table)), depth: depth))
                index = scanned.end
            } else if bare.first == ">", level < Self.deepest {
                let (inner, next) = Self.quoted(lines, from: index)
                index = next
                found.append(quote(inner, depth: depth, level: level))
            } else if bare.hasPrefix("<details>"), level < Self.deepest {
                let (summary, inner, next) = Self.fold(lines, from: index)
                index = next
                let words = summary.isEmpty ? Localized.text("Details") : inline(summary)
                found.append(DocumentBlock(.fold(summary: words, blocks(inner, level: level + 1)), depth: depth))
            } else if ["</details>", "<summary>", "</summary>", "<details>"].contains(where: bare.hasPrefix) {
                index += 1
            } else if let note = Self.footnote(bare) {
                let (text, next) = gather(note.text, lines, from: index + 1)
                index = next
                found.append(DocumentBlock(.footnote(label: note.label, text: inline(text))))
            } else {
                let (text, next) = gather(bare, lines, from: index + 1)
                index = next
                if let level = underline(lines, next), !text.isEmpty {
                    index += 1
                    found.append(heading(level, text))
                } else {
                    found += paragraph(text, depth: depth)
                }
            }
        }
        return found
    }

    /// The lines of one paragraph as one text: a line the author only wrapped goes on, one broken on
    /// purpose ends.
    private func gather(_ first: Substring, _ lines: [String], from start: Int) -> (String, Int) {
        var text = Self.part(first)
        var index = start
        while index < lines.count {
            let bare = lines[index].drop { $0 == " " || $0 == "\t" }
            guard !bare.allSatisfy(\.isWhitespace), !Self.startsBlock(bare), underline(lines, index) == nil,
                MarkdownTable.scan(lines, from: index) == nil
            else { break }
            let next = Self.part(bare)
            if let last = text.unicodeScalars.last, let head = next.unicodeScalars.first,
                last != "\n", !(DocumentWords.isDense(last) && DocumentWords.isDense(head))
            {
                text += " "
            }
            text += next
            index += 1
        }
        while text.last == "\n" { text.removeLast() }
        return (text, index)
    }

    private static func part(_ line: Substring) -> String {
        let words = line.trimmingCharacters(in: .whitespaces)
        if words.hasSuffix("\\"), !words.hasSuffix("\\\\") { return String(words.dropLast()) + "\n" }
        return line.hasSuffix("  ") && !words.isEmpty ? words + "\n" : words
    }

    /// The level of the heading the line before `index` is, when that line only underlines it.
    private func underline(_ lines: [String], _ index: Int) -> Int? {
        guard index < lines.count else { return nil }
        let bare = lines[index].trimmingCharacters(in: .whitespaces)
        guard bare.count >= 2, Self.indent(lines[index]) < 4, lists.isEmpty else { return nil }
        if bare.allSatisfy({ $0 == "=" }) { return 1 }
        return bare.allSatisfy { $0 == "-" } ? 2 : nil
    }

    private mutating func heading(_ level: Int, _ text: String) -> DocumentBlock {
        let words = inline(text)
        let plain = DocumentText.plain(words)
        let base = DocumentText.anchor(plain)
        let seen = anchors[base, default: 0]
        anchors[base] = seen + 1
        let anchor = seen == 0 ? base : "\(base)-\(seen)"
        outline.append(DocumentHeading(level: level, title: plain, anchor: anchor))
        return DocumentBlock(.heading(level: level, text: words, anchor: anchor))
    }

    /// A paragraph, or the pictures it is made of when it holds nothing else. Badges stay words, in
    /// one line, because they are drawn for a desk and a row of them would be a page on a phone.
    private func paragraph(_ text: String, depth: Int) -> [DocumentBlock] {
        let words = inline(text)
        return Self.images(words).map { pictures($0, depth: depth) }
            ?? [DocumentBlock(.paragraph(words), depth: depth)]
    }

    private func pictures(_ images: [DocumentImage], depth: Int) -> [DocumentBlock] {
        let badges = images.filter { Self.isBadge($0.source) && !$0.alt.isEmpty }
        let rest = images.filter { !Self.isBadge($0.source) }
        let line = badges.map { badge in badge.link.map { "[\(badge.alt)](\($0))" } ?? badge.alt }
        return (line.isEmpty ? [] : [DocumentBlock(.paragraph(line.joined(separator: " · ")), depth: depth)])
            + rest.map { DocumentBlock(.image($0), depth: depth) }
    }

    private static func isBadge(_ source: String) -> Bool {
        let source = source.lowercased()
        return source.contains("shields.io") || source.contains("badge")
    }

    /// The pictures a text is, each bare or the face of a link, or nil when it holds anything else.
    private static func images(_ text: String) -> [DocumentImage]? {
        var found: [DocumentImage] = []
        var rest = text[...]
        while true {
            rest = rest.drop(while: \.isWhitespace)
            guard !rest.isEmpty else { return found.isEmpty ? nil : found }
            if rest.hasPrefix("!["), let image = MarkdownLink.leading(rest.dropFirst()) {
                found.append(DocumentImage(source: image.target, alt: DocumentText.plain(image.label)))
                rest = image.rest
            } else if rest.hasPrefix("[!["), let link = MarkdownLink.leading(rest),
                let image = MarkdownLink.leading(link.label.dropFirst()), image.rest.allSatisfy(\.isWhitespace)
            {
                found.append(
                    DocumentImage(source: image.target, alt: DocumentText.plain(image.label), link: link.target))
                rest = link.rest
            } else {
                return nil
            }
        }
    }

    private mutating func quote(_ inner: [String], depth: Int, level: Int) -> DocumentBlock {
        let first = inner.first?.trimmingCharacters(in: .whitespaces) ?? ""
        let callout = first.hasPrefix("[!") && first.hasSuffix("]")
            ? DocumentCallout(rawValue: first.dropFirst(2).dropLast().lowercased()) : nil
        let words = callout == nil ? inner : Array(inner.dropFirst())
        return DocumentBlock(.quote(callout, blocks(words, level: level + 1)), depth: depth)
    }

    private func resolved(_ table: MarkdownTable) -> MarkdownTable {
        guard !targets.isEmpty else { return table }
        return MarkdownTable(
            header: table.header.map(inline), alignments: table.alignments, rows: table.rows.map { $0.map(inline) })
    }

    /// A text with its `[words][label]` links led where the document says, its footnote marks made
    /// links to their notes, and its bare web addresses made links.
    private func inline(_ text: String) -> String {
        guard text.contains("[") || text.contains("://") else { return text }
        var out = ""
        var rest = text[...]
        while let first = rest.first {
            if first == "`" {
                let ticks = rest.prefix { $0 == "`" }
                let after = rest.dropFirst(ticks.count)
                let end = after.range(of: String(ticks))?.upperBound ?? after.startIndex
                out += rest[..<end]
                rest = rest[end...]
            } else if first == "[", let (words, length) = bracket(rest) {
                out += words
                rest = rest.dropFirst(length)
            } else if first == "h", let address = Self.address(rest), !["(", "<", "\"", "'", "="].contains(out.last ?? " ") {
                out += "[\(address)](\(address))"
                rest = rest.dropFirst(address.count)
            } else {
                out.append(first)
                rest = rest.dropFirst()
            }
        }
        return out
    }

    private func bracket(_ text: Substring) -> (String, Int)? {
        if let link = MarkdownLink.leading(text) {
            let length = text.count - link.rest.count
            return (String(text.prefix(length)), length)
        }
        guard let close = text.firstIndex(of: "]") else { return nil }
        let label = text[text.index(after: text.startIndex)..<close]
        let after = text[text.index(after: close)...]
        if label.hasPrefix("^"), label.count > 1, !label.contains(" ") {
            let name = label.dropFirst()
            return ("[\\[\(name)\\]](#\(MarkdownDocument.noteAnchor(String(name))))", label.count + 2)
        }
        if after.first == "[", let end = after.firstIndex(of: "]") {
            let named = after[after.index(after: after.startIndex)..<end]
            guard let target = targets[(named.isEmpty ? label : named).lowercased()] else { return nil }
            return ("[\(label)](\(target))", label.count + 2 + named.count + 2)
        }
        guard after.first != "(", let target = targets[label.lowercased()] else { return nil }
        return ("[\(label)](\(target))", label.count + 2)
    }

    private static func address(_ text: Substring) -> String? {
        guard text.hasPrefix("https://") || text.hasPrefix("http://") else { return nil }
        var word = text.prefix { !$0.isWhitespace && !"<>\"`|*".contains($0) }
        while let last = word.last, ".,;:!?'])_".contains(last) {
            if last == ")", word.filter({ $0 == "(" }).count >= word.filter({ $0 == ")" }).count { break }
            word = word.dropLast()
        }
        return word.count > 10 ? String(word) : nil
    }
}

extension MarkdownDocument {
    static func noteAnchor(_ label: String) -> String { "fn-" + DocumentText.anchor(label) }
}

/// What a single line is.
extension MarkdownParser {
    static func indent(_ line: String) -> Int {
        var width = 0
        for character in line {
            if character == " " { width += 1 } else if character == "\t" { width += 4 - width % 4 } else { break }
        }
        return width
    }

    static func startsBlock(_ bare: Substring) -> Bool {
        guard let first = bare.first else { return false }
        switch first {
        case "#": return heading(bare) != nil
        case ">": return true
        case "`", "~": return DocumentMarkup.fenceMarker(bare) != nil
        case "-", "*", "_", "+": return isRule(bare) || listMark(bare) != nil
        case "0"..."9": return listMark(bare) != nil
        case "<": return ["<details>", "</details>", "<summary>", "</summary>"].contains { bare.hasPrefix($0) }
        case "[": return footnote(bare) != nil
        default: return false
        }
    }

    static func heading(_ bare: Substring) -> (level: Int, text: String)? {
        let marks = bare.prefix { $0 == "#" }.count
        guard (1...6).contains(marks) else { return nil }
        let after = bare.dropFirst(marks)
        guard after.isEmpty || after.first?.isWhitespace == true else { return nil }
        var text = after.trimmingCharacters(in: .whitespaces)[...]
        let tail = text.reversed().prefix { $0 == "#" }.count
        if tail > 0, text.dropLast(tail).last?.isWhitespace ?? true { text = text.dropLast(tail) }
        return (marks, text.trimmingCharacters(in: .whitespaces))
    }

    static func isRule(_ bare: Substring) -> Bool {
        guard let first = bare.first, "-*_".contains(first) else { return false }
        return bare.filter { $0 == first }.count >= 3 && bare.allSatisfy { $0 == first || $0.isWhitespace }
    }

    static func listMark(_ bare: Substring) -> (kind: DocumentBlock.ListMark, length: Int)? {
        guard let first = bare.first, !isRule(bare) else { return nil }
        if "-*+•".contains(first) {
            let after = bare.dropFirst()
            return after.isEmpty || after.first?.isWhitespace == true ? (.bullet, 1) : nil
        }
        let digits = bare.prefix { $0.isASCII && $0.isNumber }
        guard (1...9).contains(digits.count), let number = Int(digits) else { return nil }
        let after = bare.dropFirst(digits.count)
        guard after.first == "." || after.first == ")", after.dropFirst().first?.isWhitespace ?? true else { return nil }
        return (.number(number), digits.count + 1)
    }

    static func task(
        _ text: String, _ mark: DocumentBlock.ListMark
    ) -> (mark: DocumentBlock.ListMark, text: String) {
        for (box, done) in [("[ ]", false), ("[x]", true), ("[X]", true)]
        where text.hasPrefix(box) && text.dropFirst(3).first?.isWhitespace ?? true {
            return (.task(done: done), text.dropFirst(3).trimmingCharacters(in: .whitespaces))
        }
        return (mark, text)
    }

    static func footnote(_ bare: Substring) -> (label: String, text: Substring)? {
        guard bare.hasPrefix("[^"), let close = bare.range(of: "]:") else { return nil }
        let label = bare[bare.index(bare.startIndex, offsetBy: 2)..<close.lowerBound]
        guard !label.isEmpty, !label.contains(where: { $0.isWhitespace || $0 == "]" }) else { return nil }
        return (String(label), bare[close.upperBound...].drop(while: \.isWhitespace))
    }

    static func language(_ line: String, _ marker: Substring) -> String? {
        let word = line.drop { $0 == " " }.dropFirst(marker.count).split(whereSeparator: { $0.isWhitespace || $0 == "{" || $0 == "," })
            .first.map(String.init)
        return word?.isEmpty == false ? word : nil
    }

    static func code(_ lines: [String], from start: Int, _ marker: Substring, indent: Int) -> (String, Int) {
        var body: [Substring] = []
        var index = start
        while index < lines.count {
            let line = lines[index]
            if DocumentMarkup.closes(line.drop { $0 == " " || $0 == "\t" }, marker) { return (body.joined(separator: "\n"), index + 1) }
            body.append(line.dropFirst(min(indent, line.prefix { $0 == " " }.count)))
            index += 1
        }
        return (body.joined(separator: "\n"), index)
    }

    static func indented(_ lines: [String], from start: Int) -> (String, Int) {
        var body: [String] = []
        var index = start
        while index < lines.count, indent(lines[index]) >= 4 || lines[index].allSatisfy(\.isWhitespace) {
            let line = lines[index]
            body.append(line.hasPrefix("\t") ? String(line.dropFirst()) : String(line.dropFirst(4)))
            index += 1
        }
        while body.last?.allSatisfy(\.isWhitespace) == true { body.removeLast() }
        return (body.joined(separator: "\n"), index)
    }

    static func quoted(_ lines: [String], from start: Int) -> ([String], Int) {
        var inner: [String] = []
        var index = start
        while index < lines.count {
            let bare = lines[index].drop { $0 == " " || $0 == "\t" }
            if bare.first == ">" {
                let after = bare.dropFirst()
                inner.append(String(after.first == " " ? after.dropFirst() : after))
            } else if bare.allSatisfy(\.isWhitespace) || startsBlock(bare) || inner.last?.allSatisfy(\.isWhitespace) ?? true {
                break
            } else {
                inner.append(String(bare))
            }
            index += 1
        }
        return (inner, index)
    }

    static func fold(_ lines: [String], from start: Int) -> (String, [String], Int) {
        var summary: [String] = []
        var inner: [String] = []
        var index = start + 1
        var depth = 1
        var inSummary = false
        while index < lines.count {
            let bare = lines[index].trimmingCharacters(in: .whitespaces)
            index += 1
            if bare == "<details>" { depth += 1 }
            if bare == "</details>" {
                depth -= 1
                if depth == 0 { break }
            }
            if depth == 1, bare == "<summary>" {
                inSummary = true
            } else if depth == 1, bare == "</summary>" {
                inSummary = false
            } else if inSummary {
                summary.append(bare)
            } else {
                inner.append(lines[index - 1])
            }
        }
        return (summary.filter { !$0.isEmpty }.joined(separator: " "), inner, index)
    }
}
