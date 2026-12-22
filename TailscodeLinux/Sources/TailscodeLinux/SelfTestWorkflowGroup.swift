import CAdw
import CGtkShim
import CodingAgentKit
import Foundation
import TailscodeCore

extension SelfTest {
    /// Every check of a workflow's card and of the line finished ones rest in, each said on its own
    /// line, answering how many failed.
    static func reportWorkflows() -> Int {
        let checks: [(name: String, claims: String, run: () throws -> Int)] = [
            ("workflow card", "run shapes read correctly", checkWorkflowCard),
            ("workflow card window", "claims hold for a 660-agent run", checkWorkflowCardWindow),
            ("workflow group", "claims hold for the runs a turn finished", checkWorkflowGroup),
        ]
        var failures = 0
        for check in checks {
            do {
                report("\(check.name): \(try check.run()) \(check.claims)")
            } catch {
                report("\(check.name): \(error)")
                failures += 1
            }
        }
        return failures
    }

    /// A turn's finished workflows rest in one line and a run still out keeps its card: the rows, the
    /// words on the line, the cards behind it, and a card being read holding the line open.
    static func checkWorkflowGroup() throws -> Int {
        guard gtk_init_check() != 0 else { return 0 }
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

        let runs = WorkflowRunAssembly.runs(
            messages: messages, agents: WorkflowGroupSample.agents(endingAt: now))
        let context = TranscriptContext()
        context.liveNow = now
        for run in runs { context.workflowRuns[run.id] = run }
        let closed = said(by: WorkflowCardView.makeGroup(folded, key: folded.group.id, context: context))
        let reading = folded.reading(context.workflowRuns)
        try expect(
            closed.contains(reading.title) && closed.contains(reading.detail),
            "the line says \(reading.title), \(reading.detail), and not \(closed)")
        try expect(!closed.contains("dutch-catalog"), "and names no run while it is closed")
        context.expanded.set(folded.members[1].key, open: true)
        let open = said(by: WorkflowCardView.makeGroup(folded, key: folded.group.id, context: context))
        try expect(
            open.contains("translate-strings") && open.contains("dutch-catalog"),
            "a card being read holds the line open over every card in it")
        return checks
    }

    private static func said(by widget: UnsafeMutablePointer<GtkWidget>) -> [String] {
        var words: [String] = []
        let instance = UnsafeMutableRawPointer(widget).assumingMemoryBound(to: GTypeInstance.self)
        if g_type_check_instance_is_a(instance, gtk_label_get_type()) != 0, let text = gtk_label_get_text(op(widget)) {
            words.append(String(cString: text))
        }
        var child = gtk_widget_get_first_child(widget)
        while let current = child {
            words += said(by: current)
            child = gtk_widget_get_next_sibling(current)
        }
        return words
    }
}
