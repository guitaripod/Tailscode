import Foundation

/// A file that is read rather than looked at or played: words in Markdown, or a page in HTML.
public enum DocumentKind: String, Sendable, CaseIterable {
    case markdown
    case page

    public static func of(path: String) -> DocumentKind? {
        guard let dot = path.lastIndex(of: "."), path[dot...].count > 1 else { return nil }
        switch path[path.index(after: dot)...].lowercased() {
        case "md", "markdown", "mdown", "mkd", "mdx": return .markdown
        case "html", "htm", "xhtml": return .page
        default: return nil
        }
    }

    public var symbol: String {
        switch self {
        case .markdown: return "doc.richtext"
        case .page: return "safari"
        }
    }

    public var word: String {
        switch self {
        case .markdown: return Localized.text("Markdown")
        case .page: return Localized.text("Web page")
        }
    }
}

/// What a document's card says before it is opened, read from its text and never by running it.
public struct DocumentGlance: Sendable, Equatable {
    public var kind: DocumentKind
    public var title: String
    /// Its first words that are not its title, or empty.
    public var excerpt: String
    /// How long it takes to read, for words.
    public var minutes: Int?
    public var bytes: Int

    public init(kind: DocumentKind, title: String, excerpt: String, minutes: Int?, bytes: Int) {
        self.kind = kind
        self.title = title
        self.excerpt = excerpt
        self.minutes = minutes
        self.bytes = bytes
    }

    public static func of(_ source: String, path: String) -> DocumentGlance {
        let name = ServerFileName.of(path)
        switch DocumentKind.of(path: path) ?? .markdown {
        case .markdown:
            return MarkdownDocument(source).glance(name: name, bytes: source.utf8.count)
        case .page:
            let head = PageHead(source)
            return DocumentGlance(
                kind: .page, title: head.title ?? name, excerpt: head.summary ?? "", minutes: nil,
                bytes: source.utf8.count)
        }
    }

    /// The line under the title: the file's name, and how long it is.
    public func line(name: String) -> String {
        let length = minutes.map(DocumentWords.minutes) ?? DownloadWords.size(bytes)
        return title == name ? "\(kind.word) · \(length)" : "\(name) · \(length)"
    }
}

/// What the reader says, in the same words wherever it stands.
public enum DocumentWords {
    public static func minutes(_ count: Int) -> String { Localized.text("%d min read", max(1, count)) }

    /// How many minutes a text takes: words where they are parted by spaces, characters where they
    /// are not.
    public static func reading(_ text: String) -> Int {
        var words = 0
        var dense = 0
        var inWord = false
        for scalar in text.unicodeScalars {
            if isDense(scalar) {
                dense += 1
                inWord = false
            } else if scalar.properties.isWhitespace {
                inWord = false
            } else if !inWord {
                words += 1
                inWord = true
            }
        }
        return max(1, Int((Double(words) / 230 + Double(dense) / 500).rounded()))
    }

    /// Whether a character is of a script written without spaces between its words.
    static func isDense(_ scalar: Unicode.Scalar) -> Bool {
        switch scalar.value {
        case 0x3040...0x30FF, 0x3400...0x4DBF, 0x4E00...0x9FFF, 0xF900...0xFAFF, 0x20000...0x2FA1F: return true
        default: return false
        }
    }
}
