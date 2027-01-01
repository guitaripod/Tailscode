import Foundation

/// One piece of a Markdown document, with the list it stands in.
public struct DocumentBlock: Sendable, Equatable {
    public indirect enum Kind: Sendable, Equatable {
        case heading(level: Int, text: String, anchor: String)
        /// Words with their inline Markdown still in them, and a newline only where the author broke
        /// the line on purpose.
        case paragraph(String)
        case item(ListMark, String)
        case code(language: String?, source: String)
        case table(MarkdownTable)
        case image(DocumentImage)
        case quote(DocumentCallout?, [DocumentBlock])
        case fold(summary: String, [DocumentBlock])
        case footnote(label: String, text: String)
        case rule
    }

    public enum ListMark: Sendable, Equatable {
        case bullet
        case number(Int)
        case task(done: Bool)
    }

    public var kind: Kind
    /// How many lists deep it stands: 0 outside any.
    public var depth: Int

    public init(_ kind: Kind, depth: Int = 0) {
        self.kind = kind
        self.depth = depth
    }

    /// Its words alone, as they are counted, searched and named.
    public var plain: String {
        switch kind {
        case .heading(_, let text, _), .paragraph(let text), .item(_, let text), .footnote(_, let text):
            return DocumentText.plain(text)
        case .code(_, let source): return source
        case .table(let table):
            return ([table.header] + table.rows).map { $0.map(DocumentText.plain).joined(separator: " ") }
                .joined(separator: "\n")
        case .image(let image): return image.alt
        case .quote(_, let blocks): return blocks.map(\.plain).joined(separator: "\n")
        case .fold(let summary, let blocks):
            return ([DocumentText.plain(summary)] + blocks.map(\.plain)).joined(separator: "\n")
        case .rule: return ""
        }
    }
}

public struct DocumentImage: Sendable, Equatable {
    public var source: String
    public var alt: String
    /// Where a press leads, when the picture is the face of a link.
    public var link: String?

    public init(source: String, alt: String, link: String? = nil) {
        self.source = source
        self.alt = alt
        self.link = link
    }
}

/// GitHub's five kinds of boxed note.
public enum DocumentCallout: String, Sendable, CaseIterable {
    case note, tip, important, warning, caution

    public var title: String {
        switch self {
        case .note: return Localized.text("Note")
        case .tip: return Localized.text("Tip")
        case .important: return Localized.text("Important")
        case .warning: return Localized.text("Warning")
        case .caution: return Localized.text("Caution")
        }
    }

    public var symbol: String {
        switch self {
        case .note: return "info.circle"
        case .tip: return "lightbulb"
        case .important: return "exclamationmark.bubble"
        case .warning: return "exclamationmark.triangle"
        case .caution: return "exclamationmark.octagon"
        }
    }
}

public struct DocumentHeading: Sendable, Equatable, Identifiable {
    public var level: Int
    public var title: String
    public var anchor: String
    public var id: String { anchor }
}

/// A line of the table a document opens with (`key: value` between two rules).
public struct DocumentFact: Sendable, Equatable {
    public var name: String
    public var value: String

    public init(name: String, value: String) {
        self.name = name
        self.value = value
    }
}
