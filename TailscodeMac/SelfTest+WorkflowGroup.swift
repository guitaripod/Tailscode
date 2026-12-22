import AppKit
import CodingAgentKit
import TailscodeCore

extension SelfTest {
    /// A turn's finished workflows rest in one line and a run still out keeps its card: the rows, the
    /// words on the line, the cards behind it, and a card being read holding the line open.
    static func checkWorkflowGroup() throws -> Int {
        var checks = 0
        func expect(_ condition: Bool, _ label: String) throws {
            guard condition else { throw SelfTestFailure("workflow group case failed: \(label)") }
            checks += 1
        }
        let now = Date(timeIntervalSince1970: 1_700_000_000)
        let messages = WorkflowGroupSample.messages(endingAt: now)
        let rows = TranscriptRow.rows(for: messages)
        let lines = rows.compactMap { row -> FoldedWorkflows? in
            guard case .workflowGroup(let folded) = row.kind else { return nil }
            return folded
        }
        try expect(lines.count == 1, "one turn has one line, not \(lines.count)")
        let folded = lines[0]
        try expect(folded.members.count == 3, "which holds the three that are over")
        let cards = rows.flatMap { row -> [ToolCall] in
            guard case .workflow = row.kind else { return [] }
            return row.workflowCalls
        }
        try expect(cards.map(\.id) == ["wg4"], "and the one still out keeps its card")
        let laid = TranscriptRowBuilder.referenceRows(for: messages, turnOpen: true)
        try expect(
            laid.contains { $0.key == folded.group.id },
            "a chat lays them out as the plain transcript does")

        let runs = WorkflowRunAssembly.runs(
            messages: messages, agents: WorkflowGroupSample.agents(endingAt: now))
        let context = TranscriptContext()
        context.workflowNow = now
        context.workflowRuns = Dictionary(uniqueKeysWithValues: runs.map { ($0.id, $0) })
        let closed = said(by: WorkflowGroupView.make(folded, key: folded.group.id, context: context))
        let reading = folded.reading(context.workflowRuns)
        try expect(
            closed.contains { $0.contains(reading.title) } && closed.contains(reading.detail),
            "the line says \(reading.title), \(reading.detail), and not \(closed)")
        try expect(!closed.contains("dutch-catalog"), "and names no run while it is closed")
        context.expanded.set(folded.members[1].key, open: true)
        let open = said(by: WorkflowGroupView.make(folded, key: folded.group.id, context: context))
        try expect(
            open.contains("translate-strings") && open.contains("dutch-catalog"),
            "a card being read holds the line open over every card in it")
        return checks
    }

    private static func said(by view: NSView) -> [String] {
        guard !view.isHidden else { return [] }
        return ((view as? NSTextField).map { [$0.stringValue] } ?? []) + view.subviews.flatMap(said)
    }
}
