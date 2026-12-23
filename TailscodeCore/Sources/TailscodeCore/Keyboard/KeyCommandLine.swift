import Foundation

/// The line under `:`. A few letters find what this chat can be told to do and anything the app does,
/// so one key and a name reach everything.
public struct KeyCommandLine: Sendable {
    /// One of the chat's own commands, as its menu lists it.
    public struct Command: Equatable, Sendable {
        public let name: String
        public let details: String

        public init(name: String, details: String) {
            self.name = name
            self.details = details
        }
    }

    public enum Answer: Equatable, Sendable {
        /// The chat's own, by its place in the list that was handed over.
        case command(Int)
        case action(KeySheet.Row)
    }

    private let names: [NameMatch]
    private let sheet: KeySheet
    private let awaitingApproval: Bool
    private let inAConversation: Bool

    /// What would do nothing here is not offered. The answers to an approval are there only while one is
    /// waiting, because by name they are easily met on the way to something else, and what is about a
    /// chat's box or its words only in a pane that holds a chat.
    public init(commands: [Command], sheet: KeySheet, awaitingApproval: Bool = false, inAConversation: Bool = true) {
        names = commands.map { NameMatch(title: $0.name, note: $0.details) }
        self.sheet = sheet
        self.awaitingApproval = awaitingApproval
        self.inAConversation = inAConversation
    }

    /// What the typed words find, the closest first. With nothing typed that is the chat's own commands in
    /// their order, or in a pane with none everything the app does, and with a slash in front only the
    /// chat's own are looked through.
    public func answers(to query: String) -> [Answer] {
        let typed = NameMatch.typed(query)
        guard !typed.words.isEmpty else {
            guard names.isEmpty else { return names.indices.map(Answer.command) }
            return sheet.everything.filter(offers).map(Answer.action)
        }
        let own = names.enumerated().compactMap { index, name in
            name.weight(of: typed.words).map { (answer: Answer.command(index), weight: $0) }
        }
        let others =
            query.trimmingCharacters(in: .whitespaces).hasPrefix("/")
            ? []
            : sheet.weighed(query, naming: true).filter { offers($0.row) }
                .map { (answer: Answer.action($0.row), weight: $0.weight) }
        return (own + others).enumerated()
            .sorted { ($1.element.weight, $0.offset) < ($0.element.weight, $1.offset) }
            .map(\.element.answer)
    }

    private func offers(_ row: KeySheet.Row) -> Bool {
        guard let action = row.action, inAConversation || !action.isAboutAConversation else { return false }
        return awaitingApproval || ShortcutRegistry.definition(row.id)?.approval != true
    }
}

/// How well a few typed words name something, by its title and by a note that goes with it.
struct NameMatch: Sendable {
    private let title: String
    private let heads: [String]
    private let note: String

    init(title: String, note: String) {
        self.title = Self.plain(title)
        heads = self.title.split { !$0.isLetter && !$0.isNumber }.map(String.init)
        self.note = Self.plain(note)
    }

    /// Nothing when one of the words is nowhere in it.
    func weight(of words: [String]) -> Int? {
        guard let first = words.first else { return nil }
        var total = title.hasPrefix(first) ? 20 : 0
        for word in words {
            if heads.contains(where: { $0.hasPrefix(word) }) {
                total += 40
            } else if title.contains(word) {
                total += 20
            } else if note.contains(word) {
                total += 5
            } else {
                return nil
            }
        }
        return total
    }

    static func plain(_ text: String) -> String {
        text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
    }

    /// What was typed, as it is and as the words to look for. A colon or a slash in front is how a
    /// command is begun, not part of its name.
    static func typed(_ query: String) -> (whole: String, words: [String]) {
        let whole = query.trimmingCharacters(in: .whitespaces)
        let bare = whole.count > 1 && (whole.hasPrefix(":") || whole.hasPrefix("/")) ? String(whole.dropFirst()) : whole
        return (whole, plain(bare).split(separator: " ").map(String.init))
    }
}
