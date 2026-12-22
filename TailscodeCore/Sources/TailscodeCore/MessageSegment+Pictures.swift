import CodingAgentKit
import Foundation

extension MessageSegment {
    /// An answer's segments with the pictures its web addresses name drawn where they were written.
    ///
    /// A line that is only addresses of pictures (behind a bullet or a number, in brackets or code)
    /// is those pictures: the line goes and they stand in its place, so photos listed under four
    /// headings stay under their own. An address inside a sentence keeps its words, and its picture
    /// comes after the paragraph or list that holds it. A markdown picture is only its picture. An
    /// address shows once in a text however often it is written. Fenced code shows nothing.
    ///
    /// While the text is still being written a picture waits until its line, or the paragraph
    /// around it, is finished, and a line that is so far only an address is held back whole, so no
    /// address is typed out to be taken away again and no half of one is asked for. Every segment
    /// already offered keeps its place as the text grows.
    ///
    /// - Parameter pictures: whether addresses are drawn at all, which is the link previews' switch.
    public static func blocks(
        _ text: String, sealed: Bool = true, pictures: Bool = LinkEmbedsSetting.isEnabled
    ) -> [MessageSegment] {
        let segments = split(text, sealed: sealed)
        guard pictures, text.utf8.contains(UInt8(ascii: ":")), text.contains("http") else { return segments }
        var placing = PicturePlacing()
        for (index, segment) in segments.enumerated() {
            let isTail = !sealed && index == segments.count - 1
            switch segment {
            case .prose(let prose):
                placing.place(prose, tail: isTail ? PicturePlacing.Tail(of: text, in: prose) : .closed)
            case .table(let table):
                placing.segments.append(segment)
                if !isTail { placing.place(table) }
            case .code, .picture:
                placing.segments.append(segment)
            }
        }
        return placing.segments
    }
}

/// One text's segments as its pictures are put among them.
private struct PicturePlacing {
    /// How finished the end of the prose is, where the text is still being written.
    enum Tail {
        case closed
        /// The last line is whole, and the paragraph it is in may go on.
        case openBlock
        case openLine

        static func of(_ text: String, in prose: String) -> Tail {
            let end = text.reversed().prefix(while: \.isWhitespace).count(where: \.isNewline)
            if end > 1 { return .closed }
            if end == 1 { return .openBlock }
            let last = { (words: String) in
                words[(words.lastIndex(where: \.isNewline).map(words.index(after:)) ?? words.startIndex)...]
                    .trimmingCharacters(in: .whitespaces)
            }
            return last(text) == last(prose) ? .openLine : .closed
        }

        init(of text: String, in prose: String) { self = Self.of(text, in: prose) }
    }

    var segments: [MessageSegment] = []
    private var seen: Set<String> = []
    private var lines: [Substring] = []
    private var waiting: [FileReference] = []

    mutating func place(_ prose: String, tail: Tail) {
        let written = prose.split(separator: "\n", omittingEmptySubsequences: false)
        for (index, line) in written.enumerated() {
            if case .openLine = tail, index == written.count - 1 {
                if !WebPictureLine.mayBecomeAlone(line) { lines.append(line) }
                continue
            }
            guard !line.allSatisfy(\.isWhitespace) else {
                flushWaiting()
                lines.append(line)
                continue
            }
            guard line.utf8.contains(UInt8(ascii: ":")), let reading = WebPictureLine(line) else {
                lines.append(line)
                continue
            }
            if reading.isAlone {
                flushProse()
                flushWaiting()
                for picture in reading.pictures { stand(picture) }
            } else {
                lines.append(Substring(reading.words))
                waiting += reading.pictures.compactMap { show($0) }
            }
        }
        if case .closed = tail { flushWaiting() } else { waiting = [] }
        flushProse()
    }

    mutating func place(_ table: MarkdownTable) {
        for cell in table.header + table.rows.joined() {
            guard let reading = WebPictureLine(cell[...]) else { continue }
            waiting += reading.pictures.compactMap { show($0) }
        }
        flushWaiting()
    }

    /// A picture on a line of its own, or, when the site has refused it, its address as a segment
    /// in the same place, so what follows keeps the name it had.
    private mutating func stand(_ picture: WebPictureLine.Named) {
        if let file = show(picture) {
            segments.append(.picture(file))
        } else if !seen.contains(picture.address) {
            segments.append(.prose(picture.asLink))
        }
    }

    private mutating func show(_ picture: WebPictureLine.Named) -> FileReference? {
        guard seen.count < WebPicture.limit, !WebPicture.isRefused(picture.address),
            seen.insert(picture.address).inserted
        else { return nil }
        return WebPicture.reference(picture.address, label: picture.label)
    }

    private mutating func flushWaiting() {
        guard !waiting.isEmpty else { return }
        flushProse()
        segments += waiting.map(MessageSegment.picture)
        waiting = []
    }

    private mutating func flushProse() {
        let joined = lines.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
        if !joined.isEmpty { segments.append(.prose(joined)) }
        lines = []
    }
}

/// One line of prose read for the pictures it names.
struct WebPictureLine {
    struct Named: Equatable {
        let address: String
        let label: String?

        /// The picture as the link it is when it cannot be drawn.
        var asLink: String {
            guard let label, !label.isEmpty else { return address }
            return "[\(label)](\(address))"
        }
    }

    let pictures: [Named]
    /// The line without its markdown pictures; an address written plainly stays in its sentence.
    let words: String
    /// Whether the line says nothing but where its pictures are.
    let isAlone: Bool

    /// Nil for a line that names no picture.
    init?(_ line: Substring) {
        guard line.contains("://") else { return nil }
        let marked = Self.markdownPictures(in: line)
        var rest = marked.bare
        let spans = Autolink.spans(in: rest).filter { WebPicture.names($0.url, asPicture: false) }
        pictures = marked.pictures + spans.map { Named(address: $0.url, label: nil) }
        guard !pictures.isEmpty else { return nil }
        words = marked.words
        for span in spans.reversed() { rest.removeSubrange(span.range) }
        isAlone = !Self.withoutMarker(rest[...]).contains { $0.isLetter || $0.isNumber }
    }

    /// Whether a line still being typed may turn out to be nothing but an address, from its first
    /// character on: a bullet, a bracket or the `h` of one drawn now would be taken away again.
    static func mayBecomeAlone(_ line: Substring) -> Bool {
        var words = withoutMarker(line)
        if words.count <= 4, !words.contains(where: \.isLetter) { return true }
        if words.hasPrefix("![") {
            guard let close = words.range(of: "](") else { return true }
            words = words[close.upperBound...]
        } else {
            words = words.drop { "<`\"'*_(".contains($0) }
            guard words.hasPrefix("http") || "http".hasPrefix(words) else { return false }
        }
        return !words.contains(where: \.isWhitespace)
    }

    /// The line without the bullet or number that makes it an item of a list.
    private static func withoutMarker(_ line: Substring) -> Substring {
        let words = line.drop(while: \.isWhitespace)
        for bullet in ["- ", "* ", "+ ", "• "] where words.hasPrefix(bullet) { return words.dropFirst(2) }
        let digits = words.prefix { $0.isASCII && $0.isNumber }
        let after = words.dropFirst(digits.count)
        guard (1...3).contains(digits.count), let mark = after.first, mark == "." || mark == ")",
            after.dropFirst().first?.isWhitespace ?? true
        else { return words }
        return after.dropFirst(2)
    }

    /// The markdown pictures of a line, the line without any of them, and the line as it reads:
    /// one the site has refused keeps its markup there, which renders as a link. One that is the
    /// face of a link is left alone, because the link's own address would be lost with it.
    private static func markdownPictures(in line: Substring) -> (pictures: [Named], bare: String, words: String) {
        guard line.contains("![") else { return ([], String(line), String(line)) }
        var pictures: [Named] = []
        var bare = ""
        var words = ""
        var rest = line
        func keep(through end: Substring.Index) {
            bare += rest[..<end]
            words += rest[..<end]
            rest = rest[end...]
        }
        while let open = rest.range(of: "![") {
            let before = rest[..<open.lowerBound]
            guard before.last != "[", before.count(where: { $0 == "`" }).isMultiple(of: 2),
                let middle = rest[open.upperBound...].range(of: "]("),
                let end = closing(of: rest[middle.upperBound...])
            else {
                keep(through: open.upperBound)
                continue
            }
            let target = rest[middle.upperBound..<end].prefix { !$0.isWhitespace }
            let address = String(target.hasPrefix("<") ? target.dropFirst().prefix { $0 != ">" } : target)
            let after = rest.index(after: end)
            guard WebPicture.names(address, asPicture: true) else {
                keep(through: after)
                continue
            }
            pictures.append(Named(address: address, label: String(rest[open.upperBound..<middle.lowerBound])))
            let refused = WebPicture.isRefused(address)
            words += refused ? rest[..<after] : before.last?.isWhitespace == true ? before.dropLast() : before
            bare += before
            rest = rest[after...]
        }
        return (pictures, bare + rest, words + rest)
    }

    /// The bracket that ends a markdown target, past any the address itself opened.
    private static func closing(of target: Substring) -> Substring.Index? {
        var depth = 0
        for index in target.indices {
            if target[index] == "(" { depth += 1 }
            guard target[index] == ")" else { continue }
            if depth == 0 { return index }
            depth -= 1
        }
        return nil
    }
}
