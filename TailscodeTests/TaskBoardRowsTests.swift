import AgentTestSupport
import CodingAgentKit
import Foundation
import Testing
import TailscodeCore
import UIKit

@testable import Tailscode

@Suite("Task board rows")
@MainActor
struct TaskBoardRowsTests {
    private func call(_ name: String, input: [String: JSONValue], output: String? = nil) -> MessagePart {
        MessagePart(
            id: UUID().uuidString,
            kind: .tool(
                ToolCall(
                    id: UUID().uuidString, name: name, status: .completed,
                    input: .object(input), output: output)))
    }

    @Test func earlierBoardCallsLeaveNoEmptyTodoRows() {
        let first = call(
            "todo", input: ["op": .string("init")],
            output: "  - [ ] First\n  - [ ] Second (in progress)")
        let snapshot = call(
            "TodoWrite",
            input: [
                "todos": .array([
                    .object(["content": .string("First"), "status": .string("completed")]),
                    .object(["content": .string("Second"), "status": .string("pending")]),
                ])
            ])
        let latest = call(
            "todo", input: ["op": .string("done")],
            output: "  - [X] First\n  - [X] Second")
        let message = ChatMessage(
            id: "assistant", role: .assistant, agentType: .omp,
            parts: [first, snapshot, latest],
            createdAt: Date(timeIntervalSince1970: 1_000), completedAt: Date(timeIntervalSince1970: 1_001))
        let rows = ChatRowBuilder.makeRows(
            from: [message], agents: ChatViewController.SubagentPlacement())
        let boards = rows.compactMap { row -> TaskBoard? in
            if case .taskBoard(let board) = row.content { return board }
            return nil
        }
        #expect(boards.count == 1)
        #expect(boards.first?.doneCount == 2)
        let shownTools = rows.flatMap { row -> [ToolCall] in
            guard case .activity(let steps) = row.content else { return [] }
            return steps.compactMap { step in
                if case .tool(let call) = step { return call }
                return nil
            }
        }
        let boardNames: Set<String> = ["todo", "TodoWrite"]
        #expect(shownTools.allSatisfy { !boardNames.contains($0.name) })
        #expect(rows.count == 1)
    }
}
