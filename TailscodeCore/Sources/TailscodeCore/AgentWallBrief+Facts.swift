import Foundation

/// A watched session's brief, from what its conversation says.
extension WallBrief {
    /// The brief of a watched session, from what its conversation says.
    public static func read(_ facts: AgentFacts) -> WallBrief {
        WallBrief(
            facts: line(tools: facts.toolCount, files: facts.edits),
            plan: facts.plan.flatMap(WallPlan.init(board:)), said: facts.said,
            files: facts.edits)
    }
}

extension WallPlan {
    /// Nil for a board with nothing on it, or one that is finished: a plan worth showing is one
    /// still being worked through.
    public init?(board: TaskBoard) {
        guard !board.isEmpty, board.doneCount < board.items.count else { return nil }
        done = board.doneCount
        total = board.items.count
        let current = board.current
        self.current = current.map { $0.activeForm ?? $0.subject }
        next = board.items.filter { $0.status == .pending && $0.id != current?.id }.map(\.subject)
    }
}
