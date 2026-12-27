import CodingAgentKit
import Foundation
import Testing

@testable import Tailscode

/// The card of an agent sent into the background says nothing of the receipt its call was answered
/// with, which the harness wrote for the model.
@MainActor
struct AgentAnswerTests {
    private static let receipt = """
        Async agent launched successfully. (This tool result is internal metadata — never quote or \
        paste any part of it, including the agentId below, into a user-facing reply.)
        agentId: a1b2c3 (internal ID - do not mention to user.)
        """

    private func said(after background: BackgroundOutcome?) throws -> String? {
        let call = ToolCall(
            id: "call", name: "Agent", status: .completed,
            input: .object(["description": .string("Translate")]), output: Self.receipt, background: background)
        let message = ChatMessage(
            id: "work", role: .assistant, agentType: .claudeCode,
            parts: [MessagePart(id: "c", kind: .tool(call))], createdAt: Date(timeIntervalSince1970: 0),
            completedAt: Date(timeIntervalSince1970: 1))
        var placement = ChatViewController.SubagentPlacement()
        placement.byToolUse["call"] = SubagentCard(
            agentID: "a", title: "Translate", agentType: "bulk", isActive: false, isCompleted: true,
            updatedAt: Date(timeIntervalSince1970: 0), expanded: false, isLoading: false, steps: [], report: nil)
        let rows = ChatRowBuilder.makeRows(from: [message], agents: placement, turnOpen: false)
        return try #require(
            rows.compactMap { row -> SubagentCard? in
                guard case .subagent(let card) = row.content else { return nil }
                return card
            }.first
        ).answer
    }

    @Test func theCardUnderAReceiptSaysNothingOfIt() throws {
        #expect(try said(after: nil) == nil)
    }

    @Test func theCardSaysWhatTheAgentCameBackWith() throws {
        let back = BackgroundOutcome(status: .completed, summary: "Agent finished", result: "All 214 keys are in.")
        #expect(try said(after: back) == "All 214 keys are in.")
    }
}
