import Foundation

/// The HTML people write into Markdown, turned into the Markdown that says the same, so a README
/// centred with tags reads as its words and its pictures rather than as tags.
///
/// Only tags known here are touched: `Array<Int>` in a sentence stays what it is. Fenced code and
/// code spans keep their bytes. `<details>` and `<summary>` stay, each on a line of its own, for the
/// parser to fold.
enum DocumentMarkup {
    static func resolved(_ lines: [String]) -> [String] {
        var out: [String] = []
        out.reserveCapacity(lines.count)
        var fence: Substring?
        var inComment = false
        for line in lines {
            let bare = line.drop { $0 == " " || $0 == "\t" }
            if !inComment, let marker = fenceMarker(bare) {
                if let open = fence {
                    if closes(bare, open) { fence = nil }
                } else {
                    fence = marker
                }
                out.append(line)
                continue
            }
            guard fence == nil, inComment || line.contains("<") else {
                out.append(line)
                continue
            }
            let (text, stillIn) = read(line, inComment: inComment)
            inComment = stillIn
            out += text.components(separatedBy: "\n")
        }
        return out
    }

    /// The run of three or more backticks or tildes a fence opens or closes with.
    static func fenceMarker(_ line: Substring) -> Substring? {
        guard let first = line.first, first == "`" || first == "~" else { return nil }
        let marker = line.prefix { $0 == first }
        guard marker.count >= 3, first == "~" || !line.dropFirst(marker.count).contains("`") else { return nil }
        return marker
    }

    static func closes(_ line: Substring, _ open: Substring) -> Bool {
        let marker = line.prefix { $0 == open.first }
        return marker.count >= open.count && line.dropFirst(marker.count).allSatisfy(\.isWhitespace)
    }

    private static func read(_ line: String, inComment: Bool) -> (String, Bool) {
        var out = ""
        var rest = Substring(line)
        var href: [String] = []
        if inComment {
            guard let end = rest.range(of: "-->") else { return ("", true) }
            rest = rest[end.upperBound...]
        }
        while let first = rest.first {
            if first == "`" {
                let ticks = rest.prefix { $0 == "`" }
                let after = rest.dropFirst(ticks.count)
                let end = after.range(of: String(ticks))?.upperBound ?? after.startIndex
                out += rest[..<end]
                rest = rest[end...]
                continue
            }
            guard first == "<" else {
                out.append(first)
                rest = rest.dropFirst()
                continue
            }
            if rest.hasPrefix("<!--") {
                guard let end = rest.range(of: "-->") else { return (out, true) }
                rest = rest[end.upperBound...]
                continue
            }
            guard let tag = Tag(rest), let words = markdown(tag, href: &href) else {
                out.append(first)
                rest = rest.dropFirst()
                continue
            }
            out += words
            rest = rest.dropFirst(tag.length)
        }
        return (out, false)
    }

    private static func markdown(_ tag: Tag, href: inout [String]) -> String? {
        switch tag.name {
        case "br": return tag.closes ? "" : "  \n"
        case "b", "strong": return "**"
        case "i", "em": return "*"
        case "code", "kbd", "samp", "tt": return "`"
        case "del", "s", "strike": return "~~"
        case "hr": return "\n---\n"
        case "li": return tag.closes ? "" : "\n- "
        case "h1", "h2", "h3", "h4", "h5", "h6":
            return tag.closes ? "\n" : "\n" + String(repeating: "#", count: Int(String(tag.name.last ?? "1")) ?? 1) + " "
        case "a":
            if tag.closes { return href.popLast().map { $0.isEmpty ? "" : "](\($0))" } ?? "" }
            href.append(tag.attributes["href"] ?? "")
            return href.last?.isEmpty == false ? "[" : ""
        case "img":
            guard let source = tag.attributes["src"], !source.isEmpty else { return "" }
            return "![\(tag.attributes["alt"] ?? "")](\(source.contains(" ") ? "<\(source)>" : source))"
        case "details", "summary":
            return "\n<\(tag.closes ? "/" : "")\(tag.name)>\n"
        case "p", "div", "span", "center", "sub", "sup", "u", "small", "big", "font", "ul", "ol", "picture",
            "source", "table", "thead", "tbody", "tr", "td", "th", "section", "article", "header", "footer",
            "blockquote", "video", "figure", "figcaption", "mark", "ins", "abbr", "dl", "dt", "dd", "nobr", "wbr":
            return ""
        default: return nil
        }
    }

    /// One tag at the head of a text.
    struct Tag {
        let name: String
        let closes: Bool
        let attributes: [String: String]
        let length: Int

        init?(_ text: Substring) {
            guard text.first == "<", let end = Self.end(of: text) else { return nil }
            var body = text[text.index(after: text.startIndex)..<end]
            closes = body.hasPrefix("/")
            if closes { body = body.dropFirst() }
            let name = body.prefix { $0.isASCII && ($0.isLetter || $0.isNumber) }
            guard name.first?.isLetter == true else { return nil }
            let after = body.dropFirst(name.count)
            guard after.isEmpty || after.first == "/" || after.first?.isWhitespace == true else { return nil }
            self.name = name.lowercased()
            attributes = Self.attributes(after)
            length = text.distance(from: text.startIndex, to: end) + 1
        }

        /// The `>` that ends the tag, past any inside a quoted value.
        private static func end(of text: Substring) -> Substring.Index? {
            var quote: Character?
            for index in text.indices {
                let character = text[index]
                if let open = quote {
                    if character == open { quote = nil }
                } else if character == "\"" || character == "'" {
                    quote = character
                } else if character == ">" {
                    return index
                }
            }
            return nil
        }

        private static func attributes(_ text: Substring) -> [String: String] {
            var found: [String: String] = [:]
            var rest = text
            while true {
                rest = rest.drop { $0.isWhitespace || $0 == "/" }
                let name = rest.prefix { !$0.isWhitespace && $0 != "=" && $0 != "/" }
                guard !name.isEmpty else { return found }
                rest = rest.dropFirst(name.count).drop(while: \.isWhitespace)
                guard rest.first == "=" else {
                    found[name.lowercased()] = ""
                    continue
                }
                rest = rest.dropFirst().drop(while: \.isWhitespace)
                let value: Substring
                if let quote = rest.first, quote == "\"" || quote == "'" {
                    let inner = rest.dropFirst()
                    value = inner.prefix { $0 != quote }
                    rest = inner.dropFirst(value.count + 1)
                } else {
                    value = rest.prefix { !$0.isWhitespace }
                    rest = rest.dropFirst(value.count)
                }
                found[name.lowercased()] = PageHead.decoded(String(value))
            }
        }
    }
}

/// What a page says it is, read from its source and never by running it.
public struct PageHead: Sendable, Equatable {
    public var title: String?
    public var summary: String?
    /// Whether the page says how wide it wants to be drawn.
    public var hasViewport = false

    public init(_ source: String) {
        let head = Substring(source.prefix(200_000))
        title = Self.element("title", in: head) ?? Self.element("h1", in: head)
        for tag in Self.tags("meta", in: head) {
            let name = (tag.attributes["name"] ?? tag.attributes["property"] ?? "").lowercased()
            if name == "viewport" { hasViewport = true }
            if summary == nil, name == "description" || name == "og:description",
                let content = tag.attributes["content"].map(Self.tidied), !content.isEmpty
            {
                summary = content
            }
        }
        if summary == nil { summary = Self.element("p", in: head) }
    }

    private static func tags(_ name: String, in text: Substring) -> [DocumentMarkup.Tag] {
        var found: [DocumentMarkup.Tag] = []
        var rest = text
        while found.count < 40, let open = rest.range(of: "<" + name, options: .caseInsensitive) {
            if let tag = DocumentMarkup.Tag(rest[open.lowerBound...]), tag.name == name { found.append(tag) }
            rest = rest[open.upperBound...]
        }
        return found
    }

    /// The words of the first element of a kind that has any.
    private static func element(_ name: String, in text: Substring) -> String? {
        var rest = text
        while let open = rest.range(of: "<" + name, options: .caseInsensitive) {
            let at = rest[open.lowerBound...]
            guard let tag = DocumentMarkup.Tag(at), tag.name == name else {
                rest = rest[open.upperBound...]
                continue
            }
            let inner = at.dropFirst(tag.length)
            guard let close = inner.range(of: "</" + name, options: .caseInsensitive) else { return nil }
            let words = tidied(withoutTags(inner[..<close.lowerBound]))
            if !words.isEmpty { return String(words.prefix(300)) }
            rest = inner[close.upperBound...]
        }
        return nil
    }

    private static func withoutTags(_ text: Substring) -> String {
        var out = ""
        var depth = 0
        for character in text {
            if character == "<" {
                depth += 1
            } else if character == ">", depth > 0 {
                depth -= 1
            } else if depth == 0 {
                out.append(character)
            }
        }
        return out
    }

    private static func tidied(_ text: String) -> String {
        decoded(text).split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }

    private static let entities = [
        "amp": "&", "lt": "<", "gt": ">", "quot": "\"", "apos": "'", "nbsp": " ", "mdash": "—", "ndash": "–",
        "hellip": "…", "middot": "·", "copy": "©", "rsquo": "’", "lsquo": "‘", "ldquo": "“", "rdquo": "”",
    ]

    static func decoded(_ text: String) -> String {
        guard text.contains("&") else { return text }
        var out = ""
        var rest = Substring(text)
        while let amp = rest.firstIndex(of: "&") {
            out += rest[..<amp]
            let after = rest[rest.index(after: amp)...]
            guard let end = after.prefix(12).firstIndex(of: ";"), let read = character(after[..<end]) else {
                out.append("&")
                rest = after
                continue
            }
            out += read
            rest = after[after.index(after: end)...]
        }
        return out + rest
    }

    private static func character(_ name: Substring) -> String? {
        if let known = entities[String(name)] { return known }
        guard name.first == "#" else { return nil }
        let digits = name.dropFirst()
        let code = digits.first == "x" || digits.first == "X" ? UInt32(digits.dropFirst(), radix: 16) : UInt32(digits)
        return code.flatMap(Unicode.Scalar.init).map { String(Character($0)) }
    }
}
