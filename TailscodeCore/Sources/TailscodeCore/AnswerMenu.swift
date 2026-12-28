import CodingAgentKit
import Foundation

/// What a secondary click on an answer offers, read once for every desk: what the click landed on
/// first (the words selected, a link, a code block, a table), then the whole answer, then what can
/// be done with it. A hover bar can only hold the commonest verbs and hangs from the answer's own
/// corner, which on a long answer is a screen away; this opens where the hand already is.
public struct AnswerMenu: Equatable, Sendable {
    /// The part of the answer the click landed on.
    public enum Block: Equatable, Sendable {
        case words(String)
        case code(String)
        case table(MarkdownTable)

        /// What a quote of it says.
        var quotable: String {
            switch self {
            case .words(let text), .code(let text): return text
            case .table(let table): return PlainReading.table(table)
            }
        }
    }

    public enum Act: Equatable, Sendable {
        case openLink(URL)
        case copyLink(URL)
        /// Words that go to the clipboard as they stand: the selection, a block of code, a table.
        case copyWords(String)
        case copyAnswer
        case copyPlain
        /// Text for the composer, already quoted; nothing is sent.
        case quote(String)
        case branch
    }

    public struct Item: Equatable, Sendable {
        public let title: String
        /// An SF Symbol, for a desk whose menus carry pictures.
        public let symbol: String
        public let act: Act
    }

    /// When the answer was written and by which model.
    public let heading: String
    public let sections: [[Item]]

    public static func make(
        for message: ChatMessage, block: Block?, selection: String? = nil, link: URL? = nil,
        branch: Bool, modelName: String? = nil, now: Date = Date()
    ) -> AnswerMenu {
        let verbs = MessageHover.verbs(for: message, isPrompt: false, canRevert: false, now: now)
        let chosen = said(selection)
        return AnswerMenu(
            heading: [verbs.stamp, said(modelName)].compactMap { $0 }.joined(separator: " · "),
            sections: [
                chosen.map { [copyWords($0, Localized.text("Copy Selection"), "doc.on.doc"), quote($0)] } ?? [],
                link.map(items) ?? [],
                block.flatMap(copy(of:)).map { [$0] } ?? [],
                whole(verbs, quoting: chosen == nil ? said(block?.quotable) : nil),
                branch
                    ? [Item(title: Localized.text("Try with another model…"), symbol: "arrow.triangle.branch", act: .branch)]
                    : [],
            ].filter { !$0.isEmpty })
    }

    private static func said(_ words: String?) -> String? {
        guard let words, !words.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }
        return words
    }

    private static func copyWords(_ words: String, _ title: String, _ symbol: String) -> Item {
        Item(title: title, symbol: symbol, act: .copyWords(words))
    }

    private static func quote(_ words: String) -> Item {
        Item(
            title: Localized.text("Quote in Reply"), symbol: "quote.opening",
            act: .quote(NeuralBrowse.replyQuote(words)))
    }

    private static func items(for link: URL) -> [Item] {
        let isChat = PeerChatRef.sessionID(in: link) != nil
        return [
            Item(title: Localized.text(isChat ? "Open chat" : "Open Link"), symbol: "arrow.up.right", act: .openLink(link)),
            Item(title: Localized.text("Copy Link"), symbol: "link", act: .copyLink(link)),
        ]
    }

    private static func copy(of block: Block) -> Item? {
        switch block {
        case .words: return nil
        case .code(let body): return copyWords(body, Localized.text("Copy Code"), "curlybraces")
        case .table(let table): return copyWords(PlainReading.table(table), Localized.text("Copy Table"), "tablecells")
        }
    }

    private static func whole(_ verbs: MessageHover.Verbs, quoting words: String?) -> [Item] {
        guard verbs.copy else { return [] }
        return [
            Item(title: Localized.text("Copy Answer"), symbol: "doc.on.doc", act: .copyAnswer),
            Item(title: PlainReading.title, symbol: "text.alignleft", act: .copyPlain),
        ] + (words.map { [quote($0)] } ?? [])
    }
}
