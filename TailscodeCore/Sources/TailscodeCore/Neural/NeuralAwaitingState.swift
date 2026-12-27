import CodingAgentKit
import Foundation

extension NeuralAwaiting {
    /// What a conversation waits on the person for, and what its machine did to the newest turn,
    /// read from the state a client holds. Every client's Ironwit reads by this one rule.
    ///
    /// Only what the state still holds open waits. A question the person answered in a message
    /// never gets a result, so its call stays open in the transcript for good and its own status
    /// says nothing. A request that carries its call's id marks that call. One that does not is
    /// given to the newest running call it can mean: a question to a call that asks, a permission
    /// to a call of the tool it names or else to the newest one not yet given any.
    ///
    /// - Parameter stalled: whether the client found the running turn stuck.
    public init(_ state: ConversationState, stalled: Bool = false) {
        self.init(
            approvals: Set(state.pendingPermissions.map(\.id)),
            answers: Set(state.pendingQuestions.map(\.id)))
        if let interruption = state.interruption {
            interrupted.insert(interruption.turnID)
            if interruption.resumedAt == nil, let last = state.messages.last(where: { $0.role == .assistant }) {
                interrupted.insert(last.id)
            }
        }
        guard stalled || !approvals.isEmpty || !answers.isEmpty else { return }
        let running = Self.runningCalls(in: state.messages)
        let ids = Set(running.map(\.id))
        for question in state.pendingQuestions where !ids.contains(question.id) {
            if let call = running.first(where: { Self.asks($0) && !answers.contains($0.id) }) {
                answers.insert(call.id)
            }
        }
        for permission in state.pendingPermissions where !ids.contains(permission.id) {
            let free = running.filter { !approvals.contains($0.id) && !answers.contains($0.id) }
            let named = permission.toolName.flatMap { tool in
                free.first { $0.name.caseInsensitiveCompare(tool) == .orderedSame }
            }
            if let call = named ?? free.first { approvals.insert(call.id) }
        }
        if stalled, let call = running.first { self.stalled.insert(call.id) }
    }

    /// Whether a call is an agent's way of asking: Claude Code's `AskUserQuestion`, opencode's
    /// `question`.
    private static func asks(_ call: ToolCall) -> Bool {
        call.asksUserQuestion || call.name.caseInsensitiveCompare("question") == .orderedSame
    }

    /// The calls still running since the person last spoke, newest first, looked for in the newest
    /// messages only: this runs for every token that streams in while something waits.
    private static func runningCalls(in messages: [ChatMessage]) -> [ToolCall] {
        var calls: [ToolCall] = []
        for message in messages.suffix(4).reversed() {
            if message.role == .user { break }
            for part in message.parts.reversed() {
                guard case .tool(let call) = part.kind else { continue }
                if call.status == .running || call.status == .pending { calls.append(call) }
            }
        }
        return calls
    }
}
