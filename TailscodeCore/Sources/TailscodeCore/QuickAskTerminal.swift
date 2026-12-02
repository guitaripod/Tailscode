import Foundation

/// The quick ask's shell, as the card makes room for it: a drawer raised over the list the
/// question leaves, the same server-held terminal the conversation's own pane shows rather than a
/// process on this machine. It opens from the foot of the card and goes back the way it came, so
/// the question and its foot of keys are where they were before it arrived.
///
/// The size is a share of the list rather than a number, because the card is the person's to size:
/// a drawer given a fixed height would fill a small card to its question and leave a tall one
/// almost all list. It never takes the whole list, so the edge it rose from stays in view and a
/// press on the line under it is still a press on the list.
public enum QuickAskTerminal {
    /// The share of the list the drawer asks for when the share is worth more than the minimum.
    public static let share: Double = 0.5

    /// What a drawer is worth raising at all: fewer rows than this make a shell that shows one
    /// line and no answer, and the card is better off with its list.
    public static let minimumHeight: Double = 180

    /// The list never gives its last two points away, so the drawer can always be told from the
    /// list it covers and a press at its top edge still lands on the list behind it.
    public static let listKept: Double = 2

    /// How tall the drawer stands in a list of `room` points: half the list, less for a card too
    /// short to carry that, and never more than the list itself less its edge.
    public static func height(room: Double) -> Double {
        guard room > listKept else { return 0 }
        return min(room - listKept, max(minimumHeight, room * share)).rounded()
    }

    /// The word on the chip and the drawer, and what a screen reader hears.
    public static var chip: String { Localized.text("Terminal") }

    public static var close: String { Localized.text("Close the terminal") }

    public static var usage: String { Localized.text("A shell on the machine that answers") }
}
