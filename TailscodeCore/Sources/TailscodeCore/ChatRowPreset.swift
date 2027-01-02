import Foundation

/// How much room a chat takes in the list and what it says there, one choice for the whole list.
///
/// The four are told apart by their shape before a word is read: one line, two, as many as the
/// facts need, and large type with room round it. Each empties ink and never a decision: a turn
/// that waits, a failure, the unread dot, the title, a pin, a bookmark and a schedule are in all of
/// them. The raw values are read by every later version, added to and never renamed: `standard` and
/// `compact` are the two there were before there were four.
public enum ChatRowPreset: String, CaseIterable, Codable, Sendable {
    case line
    case compact
    case standard
    case roomy

    public var title: String {
        switch self {
        case .line: return Localized.text("One line")
        case .compact: return Localized.text("Two lines")
        case .standard: return Localized.text("Detailed")
        case .roomy: return Localized.text("Roomy")
        }
    }

    public var explanation: String {
        switch self {
        case .line:
            return Localized.text(
                "The most chats on a screen: a title and a time. Only a chat that waits or failed takes a second line.")
        case .compact:
            return Localized.text("A title, and under it the answer or the step, or else the project and the machine.")
        case .standard:
            return Localized.text(
                "The answer on two lines, then the project, the machine, the model, its effort and the time worked.")
        case .roomy:
            return Localized.text("Larger, with whole titles and up to five lines of every new answer.")
        }
    }

    public var shape: ChatRowShape {
        switch self {
        case .line:
            return ChatRowShape(titleLines: 1, figureLeads: true, place: .besideTitle, face: 0.6, air: 0.4)
        case .compact:
            return ChatRowShape(titleLines: 1, figureLeads: true, place: .whenQuiet, face: 0.84, air: 0.5)
        case .standard:
            return ChatRowShape(titleLines: 1, figureLeads: false, place: .always, face: 1, air: 1)
        case .roomy:
            return ChatRowShape(titleLines: 2, figureLeads: false, place: .always, face: 1.28, air: 1.5, type: 1.1)
        }
    }

    /// The news a row of this look has a line for. One line keeps it for what the person has to act
    /// on, a question or a failure, and leaves work and a silent machine to the face's corner and an
    /// answer to the unread dot.
    public func keeps(_ news: ChatRowNews?) -> ChatRowNews? {
        guard self == .line, let news else { return news }
        switch news.voice {
        case .asking, .failed: return news
        case .working, .away, .said: return nil
        }
    }
}

/// The build of a row under one look, read by every client so that one look is one shape on all of
/// them.
public struct ChatRowShape: Hashable, Sendable {
    /// Where the project and the machine stand.
    public enum Place: Hashable, Sendable {
        /// The project alone, after the title, while the title leaves it room whole.
        case besideTitle
        /// On the second line of a row with no news.
        case whenQuiet
        /// On a last line of their own.
        case always
    }

    /// The most lines a title may take at an ordinary type size.
    public let titleLines: Int
    /// Whether the time stands at the end of the title's line rather than the last one's.
    public let figureLeads: Bool
    public let place: Place
    /// The face's side against the client's own for a detailed row.
    public let face: Double
    /// The room above and below the words against the client's own for a detailed row.
    public let air: Double
    /// The title's size against the client's own for a detailed row.
    public var type: Double = 1

    /// Whether a row draws its last line.
    public func drawsPlace(news: Bool, largeType: Bool = false) -> Bool {
        switch place {
        case .always: return true
        case .whenQuiet: return largeType || !news
        case .besideTitle: return largeType
        }
    }
}
