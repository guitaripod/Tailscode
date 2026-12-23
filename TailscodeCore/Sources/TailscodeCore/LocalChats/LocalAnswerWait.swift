import CodingAgentKit
import Foundation

/// What waits for this computer's server: the steer that asked for it, and which chat it is for.
///
/// It goes on by itself when the server answers, so it has to be the same steer by then. A box that
/// was written in since holds a draft and no answer, and a pane that shows another chat holds
/// somebody else's words.
public struct LocalAnswerWait: Sendable, Equatable {
    /// The chat that was answered; nil for a new chat, or for nothing at all.
    public let entry: SessionEntry?
    /// What the box held when it was sent on its way; nil where the press sent something else, such
    /// as the answer to a question.
    public let words: String?
    /// What goes out where no box shows it, in one line for the card to quote.
    public let said: String?
    /// The whole of what goes out, where that is words alone: they are sent without the pane they were
    /// typed in, should that one show another chat by then. A command takes its pane.
    public let message: String?
    private let press: LocalAnswerCard.Asked

    /// - Parameters:
    ///   - said: what the press sent, where that is not what the box held.
    ///   - message: nil for what is more than words, such as a file beside them.
    public init(answering entry: SessionEntry, words: String?, said: String? = nil, message: String? = nil) {
        self.entry = entry
        self.words = words
        self.said = words == nil ? Self.line(said) : nil
        self.message = message.flatMap { $0.hasPrefix("/") ? nil : $0 }
        press = .answer
    }

    private init(press: LocalAnswerCard.Asked, said: String? = nil) {
        entry = nil
        words = nil
        message = nil
        self.said = Self.line(said)
        self.press = press
    }

    /// An answer that no box holds: a nudge to a chat no pane shows, or to several at once.
    public static func steer(_ said: String?) -> LocalAnswerWait { LocalAnswerWait(press: .answer, said: said) }
    /// Words to be asked later: what opens then is where their time is picked, so the card does not say
    /// that they go out.
    public static let later = LocalAnswerWait(press: .draft)
    public static let newChat = LocalAnswerWait(press: .newChat)
    public static let nothing = LocalAnswerWait(press: .nothing)

    public var chat: LiveKey? { entry.map { LiveKey(profileID: $0.profileID, sessionID: $0.session.id) } }

    /// Whether anything goes out once the server is there, which is what starts a copy's Pro week.
    public var steers: Bool { press != .nothing }

    /// What goes out, in one line for a sentence said away from its chat.
    var quote: String { said ?? Self.line(words.map(PasteFold.glance)) ?? "" }

    /// The answer as it is sent with no pane to send it; nil for what takes its pane.
    public var errand: LocalAnswerErrand? {
        guard let entry, let message else { return nil }
        return LocalAnswerErrand(entry: entry, message: message, words: words, quote: quote)
    }

    /// Whether what was sent is still what is kept as its chat's draft, so nobody wrote on since. What
    /// stood in no box always is.
    public func isKept(as draft: (LiveKey) -> String = LocalAnswerWait.draft) -> Bool {
        guard let words, let chat else { return true }
        return draft(chat) == words
    }

    /// The kept draft of a chat no pane may show.
    public static func draft(of chat: LiveKey) -> String {
        DraftStore.text(for: .chat(profileID: chat.profileID, sessionID: chat.sessionID))
    }

    /// - Parameter words: what the box of that chat holds now.
    public func asked(now words: String?) -> LocalAnswerCard.Asked {
        press == .answer && self.words != nil && self.words != words ? .draft : press
    }

    /// Whether the steer goes on by itself in the pane that shows `chat` with `words` in its box.
    public func goesOn(in chat: LiveKey?, words: String?) -> Bool {
        switch asked(now: words) {
        case .answer: return self.chat == chat
        case .newChat: return true
        case .draft: return press == .draft
        case .nothing: return false
        }
    }

    /// The answers picked on a question's card as one line, in the order the questions stand.
    public static func line(of answers: [[String]]) -> String { answers.joined().joined(separator: ", ") }

    static let lineLimit = 60

    private static func line(_ said: String?) -> String? {
        let words = said?.split(whereSeparator: \.isWhitespace).joined(separator: " ") ?? ""
        guard words.count > lineLimit else { return words.isEmpty ? nil : words }
        return words.prefix(lineLimit - 1).trimmingCharacters(in: .whitespaces) + "…"
    }
}
