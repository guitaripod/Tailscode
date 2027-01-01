import Foundation

/// A stretch of a document drawn as one row: words that can be selected together, or one thing that
/// is not words. A row keeps its name while what it says is the same, so a file written again while it
/// is read moves only what changed.
public struct DocumentPassage: Sendable, Equatable, Identifiable {
    public enum Content: Sendable, Equatable {
        case facts([DocumentFact])
        case words([DocumentBlock])
        case code(language: String?, source: String)
        case table(MarkdownTable)
        case image(DocumentImage)
        case quote(DocumentCallout?, [DocumentBlock])
        case fold(summary: String, isOpen: Bool)
        case rule
    }

    public let id: String
    public let content: Content
    /// The heading it opens with, for a list of them and for a link that leads to it.
    public let anchor: String?
    public let level: Int?
    /// How many folds it is inside of.
    public let inset: Int

    /// What a search looks through, in the words the row shows.
    public var plain: String {
        switch content {
        case .facts(let facts): return facts.map { "\($0.name) \($0.value)" }.joined(separator: "\n")
        case .words(let blocks), .quote(_, let blocks): return blocks.map(\.plain).joined(separator: "\n")
        case .code(let language, let source): return DocumentBlock(.code(language: language, source: source)).plain
        case .table(let table): return DocumentBlock(.table(table)).plain
        case .image(let image): return image.alt
        case .fold(let summary, _): return DocumentText.plain(summary)
        case .rule: return ""
        }
    }
}

extension MarkdownDocument {
    /// The rows of the document, the insides of a fold among them only while it is open.
    public func passages(opened: Set<String> = []) -> [DocumentPassage] {
        var maker = PassageMaker(opened: opened)
        let told = facts.filter { $0.name.lowercased() != "title" || $0.value != outline.first?.title }
        if !told.isEmpty { maker.add(.facts(told)) }
        maker.add(blocks, inset: 0)
        return maker.passages
    }

    /// The folds that stand around a heading, which have to be open for it to be seen.
    public func folds(around anchor: String) -> Set<String> {
        var opened = Set<String>()
        for _ in 0..<12 {
            let standing = passages(opened: opened)
            if standing.contains(where: { $0.anchor == anchor }) { return opened }
            let closed = standing.compactMap { passage -> String? in
                if case .fold(_, false) = passage.content { return passage.id }
                return nil
            }
            guard !closed.isEmpty else { return [] }
            for id in closed where passages(opened: opened.union([id])).contains(where: { $0.anchor == anchor }) {
                return opened.union([id])
            }
            opened.formUnion(closed)
        }
        return opened
    }
}

private struct PassageMaker {
    let opened: Set<String>
    private(set) var passages: [DocumentPassage] = []
    private var seen: [String: Int] = [:]
    /// The longest stretch of words in one row: one text that holds a whole book is laid out whole
    /// before its first line is seen.
    private static let mostBlocks = 14
    private static let mostCharacters = 2600

    init(opened: Set<String>) { self.opened = opened }

    mutating func add(_ blocks: [DocumentBlock], inset: Int) {
        var words: [DocumentBlock] = []
        var size = 0
        func isFull() -> Bool { words.count >= Self.mostBlocks || size >= Self.mostCharacters }
        func flush(_ maker: inout PassageMaker) {
            if !words.isEmpty { maker.add(.words(words), inset: inset) }
            words = []
            size = 0
        }
        for block in blocks {
            switch block.kind {
            case .heading:
                flush(&self)
                words = [block]
            case .paragraph(let text), .item(_, let text), .footnote(_, let text):
                if isFull() { flush(&self) }
                words.append(block)
                size += text.utf8.count
            case .code(let language, let source):
                flush(&self)
                add(.code(language: language, source: source), inset: inset)
            case .table(let table):
                flush(&self)
                add(.table(table), inset: inset)
            case .image(let image):
                flush(&self)
                add(.image(image), inset: inset)
            case .quote(let callout, let inner):
                flush(&self)
                add(.quote(callout, inner), inset: inset)
            case .rule:
                flush(&self)
                add(.rule, inset: inset)
            case .fold(let summary, let inner):
                flush(&self)
                let id = name("fold" + summary)
                let isOpen = opened.contains(id)
                passages.append(
                    DocumentPassage(
                        id: id, content: .fold(summary: summary, isOpen: isOpen), anchor: nil, level: nil, inset: inset))
                if isOpen { add(inner, inset: inset + 1) }
            }
        }
        flush(&self)
    }

    mutating func add(_ content: DocumentPassage.Content, inset: Int = 0) {
        var anchor: String?
        var level: Int?
        if case .words(let blocks) = content, case .heading(let depth, _, let name)? = blocks.first?.kind {
            anchor = name
            level = depth
        }
        passages.append(
            DocumentPassage(id: name("\(content)"), content: content, anchor: anchor, level: level, inset: inset))
    }

    /// A name made from what a row says, and from how many before it said the same.
    private mutating func name(_ words: String) -> String {
        var hash: UInt64 = 0xcbf2_9ce4_8422_2325
        for byte in words.utf8 { hash = (hash ^ UInt64(byte)) &* 0x100_0000_01b3 }
        let base = String(hash, radix: 36)
        let count = seen[base, default: 0]
        seen[base] = count + 1
        return count == 0 ? base : "\(base)-\(count)"
    }
}
