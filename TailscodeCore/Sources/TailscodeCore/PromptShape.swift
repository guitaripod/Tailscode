import Foundation

/// The two shapes of a phone's prompt box. While its words fit beside its buttons it is one line of
/// everything, a capsule, and takes no more from the conversation than that. From the second line
/// the words take the whole width and the buttons stand in a row under them, because a paragraph
/// squeezed between two buttons is a column.
///
/// The words are measured against the narrow line in both shapes, so which one a box is in never
/// depends on the shape it had, but for a little slack on the way back: a word typed and deleted at
/// the edge would otherwise move the whole box twice.
public enum PromptShape: Sendable, Equatable {
    case line
    case page

    /// The least a box is tall, holding one line.
    public static let least = 52.0
    /// How far from the box's edge its round buttons stand, which puts them on its corners' centre.
    public static let buttonInset = 9.0
    /// How far the words must come back from the end of the line for the box to close on them.
    public static let slack = 14.0
    /// The most characters that could fit on any one line, past which nobody measures them.
    public static let mostOnALine = 400

    /// The shape for words that take `width` on one line where the narrow line has `room` for them.
    ///
    /// - Parameters:
    ///   - breaks: whether the words hold a line break, or are too many for one line.
    ///   - holdsRow: whether something else stands in the row under the words.
    public func settled(width: Double, room: Double, breaks: Bool, holdsRow: Bool = false) -> PromptShape {
        if holdsRow || breaks { return .page }
        return width <= (self == .line ? room : room - Self.slack) ? .line : .page
    }

    /// The air over and under one line `height` tall in a box of one line.
    public static func air(line height: Double) -> Double {
        max(buttonInset, (least - height) / 2)
    }
}
