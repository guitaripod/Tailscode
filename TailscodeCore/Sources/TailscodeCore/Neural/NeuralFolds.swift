import Foundation

/// What of an account a person has open: its work lines, and the cards of the steps in them.
///
/// An account is read like a page, so nothing on it opens or folds by itself. A press changes what
/// is under it and nothing above it; what was opened stays open until it is pressed again; and a
/// running turn adds to the page without unfolding the line it writes into. The one thing that may
/// open a line without a press on it is the cursor arriving from somewhere else (a row of the list,
/// a node of the head, a key), because that is the person asking to see that step. The line stays
/// open after the cursor moves on, and only the visited step's card goes with it, so a walk with
/// the arrows does not leave a card open on every step it passed.
public struct NeuralFolds: Sendable, Equatable {
    /// The work lines that are open, by item id.
    public private(set) var lines: Set<String> = []
    /// The steps whose cards a press opened.
    public private(set) var cards: Set<String> = []
    /// The step whose card stands because the cursor came to it from elsewhere.
    public private(set) var visited: String?

    public init() {}

    public func isOpen(line: String) -> Bool { lines.contains(line) }
    public func showsCard(of step: String) -> Bool { visited == step || cards.contains(step) }

    /// The steps of a line whose cards are open, in the line's order.
    public func openCards(in steps: [String]) -> [String] {
        guard visited != nil || !cards.isEmpty else { return [] }
        return steps.filter { showsCard(of: $0) }
    }

    /// A press on a work line. Folding it puts away the cards inside, so it opens again as an index
    /// of its steps.
    public mutating func toggle(line: String, steps: [String]) {
        guard lines.remove(line) != nil else {
            lines.insert(line)
            return
        }
        cards.subtract(steps)
        if let step = visited, steps.contains(step) { visited = nil }
    }

    /// A press on a step's row: its card opens under it, or closes. Answers with whether it is open.
    @discardableResult
    public mutating func press(step: String) -> Bool {
        if showsCard(of: step) {
            cards.remove(step)
            if visited == step { visited = nil }
            return false
        }
        cards.insert(step)
        return true
    }

    /// The cursor came to `step`, of the work line `line`, from outside the account; nil for a
    /// cursor let go of or one on something that is not work.
    public mutating func visit(step: String?, line: String?) {
        guard let step, let line else {
            visited = nil
            return
        }
        lines.insert(line)
        visited = cards.contains(step) ? nil : step
    }

    public mutating func open(lines all: [String]) { lines.formUnion(all) }

    /// Every line folded and every card put away.
    public mutating func foldAll() { self = NeuralFolds() }

    public static var openAllLabel: String { Localized.text("Open every line") }
    public static var foldAllLabel: String { Localized.text("Fold every line") }
}
