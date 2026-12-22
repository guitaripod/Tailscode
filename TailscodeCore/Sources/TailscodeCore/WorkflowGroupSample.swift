import CodingAgentKit
import Foundation

/// One long turn that handed work to workflows four times, for a harness that checks or
/// photographs how the finished ones fold: three over, across two messages, and one still out.
public enum WorkflowGroupSample {
    public static func messages(endingAt now: Date) -> [ChatMessage] {
        func at(_ minutes: Double) -> Date { now.addingTimeInterval(minutes * 60) }
        func call(_ id: String, _ name: String, from: Double, to: Double?) -> ToolCall {
            ToolCall(
                id: id, name: "Workflow", status: .completed,
                input: .object(["name": .string(name)]),
                output: "Workflow launched in background. Task ID: task-\(id)\nRun ID: wf_\(id)",
                background: to.map {
                    BackgroundOutcome(
                        taskID: "task-\(id)", status: .completed, summary: "Workflow completed",
                        result: "Every text of \(name) is done.", reportedAt: at($0))
                },
                launchedAt: at(from))
        }
        func answer(_ id: String, _ words: String, _ calls: [ToolCall], at minutes: Double) -> ChatMessage {
            ChatMessage(
                id: id, role: .assistant, agentType: .claudeCode,
                parts: [MessagePart(id: "words", kind: .text(words))]
                    + calls.map { MessagePart(id: $0.id, kind: .tool($0)) },
                createdAt: at(minutes))
        }
        return [
            ChatMessage(
                id: "group-user", role: .user, agentType: .claudeCode,
                parts: [MessagePart(id: "t", kind: .text("Translate every app into Dutch"))],
                createdAt: at(-92)),
            answer(
                "group-first", "The catalogs come first.",
                [call("wg1", "translate-strings", from: -90, to: -85.5)], at: -91),
            answer(
                "group-second", "Two apps are left to read through.",
                [
                    call("wg2", "dutch-catalog", from: -60, to: -48),
                    call("wg3", "proofread-inventory", from: -40, to: -31),
                    call("wg4", "proofread-app-texts", from: -3, to: nil),
                ], at: -61),
        ]
    }

    /// Two agents a run, reported under the run that spawned them.
    public static func agents(endingAt now: Date) -> [SubagentSummary] {
        [("wg1", -86.0, false), ("wg2", -49, false), ("wg3", -32, false), ("wg4", 0, true)]
            .flatMap { run, minutes, isOut in
                (1...2).map { index in
                    SubagentSummary(
                        id: "\(run)-\(index)", title: "Reads batch \(index)",
                        agentType: WorkflowRunAssembly.agentType,
                        updatedAt: now.addingTimeInterval(minutes * 60), isActive: isOut,
                        isCompleted: !isOut, startedAt: now.addingTimeInterval(minutes * 60 - 120),
                        workflowRunID: "wf_\(run)")
                }
            }
    }
}
