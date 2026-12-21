import Foundation

/// The running agents the arena has no fight for: nobody watches them first-hand, or the arena is
/// already full. They sit in the stands, a seat each after the fighters' cards, and a press on one
/// peeks at it and offers to watch it, so every running agent stays one press away.
public enum ArenaStands {
    /// The seats in the wall's order, and how many more running agents did not fit.
    public static func seats(_ wall: AgentWall) -> (seats: [WallChip], more: Int) {
        (wall.listed.filter { $0.outcome == nil }, wall.listedOverflow)
    }

    /// The word a seat wears where a fighter's card wears its move.
    public static var label: String { Localized.text("In the stands") }

    /// "+3 more", after the last seat; nil when every running agent has one.
    public static func more(_ count: Int) -> String? {
        count > 0 ? Localized.text("+%lld more", count) : nil
    }

    /// What a screen reader says for a seat.
    public static func spoken(_ chip: WallChip) -> String {
        [chip.title, chip.words, chip.machine, label].filter { !$0.isEmpty }.joined(separator: ", ")
    }
}
