import CodingAgentKit
import Foundation
import Testing

@testable import TailscodeCore

/// A turn's finished workflows rest in one line, and what that line says of them.
@Suite struct WorkflowGroupTests {
    private static let start = Date(timeIntervalSince1970: 1_700_000_000)

    private static func at(_ minutes: Double) -> Date { start.addingTimeInterval(minutes * 60) }

    private static func workflow(
        _ id: String, name: String = "translate", from: Double = 0, to: Double? = nil,
        input extra: [String: JSONValue] = [:], outcome: BackgroundOutcome.Status = .completed
    ) -> ToolCall {
        var input = extra
        if input.isEmpty { input["name"] = .string(name) }
        return ToolCall(
            id: id, name: "Workflow", status: .completed, input: .object(input),
            output: "Workflow launched in background. Task ID: task-\(id)\nSummary: Says what \(id) is for\n"
                + "Run ID: wf_\(id)",
            background: to.map {
                BackgroundOutcome(
                    taskID: "task-\(id)", status: outcome, summary: "over", reportedAt: at($0))
            },
            launchedAt: at(from))
    }

    private static func message(
        _ id: String, _ role: MessageRole = .assistant, _ calls: [ToolCall] = [], words: String? = nil
    ) -> ChatMessage {
        var parts = calls.map { MessagePart(id: $0.id, kind: .tool($0)) }
        if let words { parts.append(MessagePart(id: "words", kind: .text(words))) }
        return ChatMessage(
            id: id, role: role, agentType: .claudeCode, parts: parts, createdAt: start)
    }

    @Test func aTurnsFinishedRunsShareALineAcrossItsMessages() throws {
        let messages = [
            Self.message("u", .user, words: "translate it all"),
            Self.message("a", .assistant, [Self.workflow("one", to: 4)]),
            Self.message("seam", .system),
            Self.message("b", .assistant, [Self.workflow("two", to: 9), Self.workflow("three", to: 12)]),
        ]
        let groups = TurnWorkflowGathering.groups(in: messages)
        let line = try #require(groups["one"])
        #expect(line.callIDs == ["one", "two", "three"])
        #expect(groups["two"] == line && groups["three"] == line)
        #expect(line.id == "workflows:one")
    }

    @Test func aRunStillOutKeepsItsOwnCardAndTheLineKeepsItsName() {
        let still = [Self.workflow("one"), Self.workflow("two", to: 9), Self.workflow("three", to: 12)]
        let before = TurnWorkflowGathering.groups(in: [Self.message("a", .assistant, still)])
        #expect(before["one"] == nil)
        #expect(before["two"]?.callIDs == ["two", "three"])
        let ended = [Self.workflow("one", to: 20)] + still.dropFirst()
        let after = TurnWorkflowGathering.groups(in: [Self.message("a", .assistant, ended)])
        #expect(after["one"]?.callIDs == ["one", "two", "three"])
        #expect(after["one"]?.id == before["two"]?.id, "the line is the same row when a run joins it")
    }

    @Test func aLoneRunAndRunsOfTwoTurnsKeepTheirCards() {
        let messages = [
            Self.message("a", .assistant, [Self.workflow("one", to: 4)]),
            Self.message("u", .user, words: "again"),
            Self.message("b", .assistant, [Self.workflow("two", to: 9)]),
        ]
        #expect(TurnWorkflowGathering.groups(in: messages).isEmpty)
    }

    @Test func workReportedBackBeginsANewTurn() {
        let note = ChatMessage(
            id: "n", role: .system, agentType: .claudeCode,
            parts: [
                MessagePart(
                    id: "p", kind: .note(TranscriptNote(.workFinished("one", work: .agent, outcome: .completed))))
            ],
            createdAt: Self.start)
        let messages = [
            Self.message("a", .assistant, [Self.workflow("one", to: 4)]), note,
            Self.message("b", .assistant, [Self.workflow("two", to: 9)]),
        ]
        #expect(TurnWorkflowGathering.groups(in: messages).isEmpty)
    }

    @Test func aRunIsOverByItsCallAloneAndNeverByItsAgents() {
        #expect(!WorkflowRunAssembly.isOver(Self.workflow("one")))
        #expect(WorkflowRunAssembly.isOver(Self.workflow("one", to: 3)))
        #expect(WorkflowRunAssembly.isOver(ToolCall(id: "e", name: "Workflow", status: .error)))
        #expect(!WorkflowRunAssembly.isOver(ToolCall(id: "r", name: "Workflow", status: .running)))
        #expect(
            WorkflowRunAssembly.isOver(
                ToolCall(id: "held", name: "Workflow", status: .completed, output: "{\"done\": true}")),
            "a tool that held the turn until its run was done is over when it answers")
    }

    @Test func rowsFoldAtTheFirstRunAndKeepEverythingElse() {
        let one = Self.workflow("one", to: 4)
        let two = Self.workflow("two", to: 9)
        let messages = [Self.message("a", .assistant, [one, two])]
        let calls = ["w1": one, "w2": two]
        let rows = TurnWorkflowGathering.gathered(
            ["brain", "w1", "prose", "w2", "end"], messages: messages,
            member: { row in calls[row].map { FoldedWorkflows.Member(key: row, call: $0) } },
            line: { $0.group.id + "=" + $0.members.map(\.key).joined(separator: "+") })
        #expect(rows == ["brain", "workflows:one=w1+w2", "prose", "end"])
        let folded = FoldedWorkflows(
            group: WorkflowGroup(id: "g", callIDs: ["one"]), members: [.init(key: "w1", call: one)])
        #expect(!folded.isOpen { _ in false })
        #expect(folded.isOpen { $0 == "g" })
        #expect(folded.isOpen { $0 == "w1" }, "a card being read holds its line open")
    }

    @Test func theLineCountsRunsSideBySideOnceAndNamesWhatDidNotFinish() {
        let calls = [
            Self.workflow("one", name: "a", from: 0, to: 10),
            Self.workflow("two", name: "b", from: 5, to: 12),
            Self.workflow("three", name: "c", from: 60, to: 63, outcome: .stopped),
            Self.workflow("four", name: "d", from: 70, to: 75),
        ]
        let messages = [Self.message("a", .assistant, calls)]
        let runs = WorkflowRunAssembly.runs(messages: messages, agents: [])
        let group = WorkflowGroup(id: "g", callIDs: calls.map(\.id))
        let reading = WorkflowGroupReading(group, runs: runs)
        #expect(reading.title == "4 workflows")
        #expect(WorkflowGroupReading.time(of: runs) == 20 * 60)
        #expect(reading.detail == WorkflowRun.duration(1200) + " \u{00B7} 1 stopped")
        #expect(reading.names == "a, b and 2 more")
        #expect(reading.icon == .finished, "one run that was stopped is a word and never the mark")
        let stopped = WorkflowGroupReading(group, runs: [runs[2]])
        #expect(stopped.icon == .stopped)
        #expect(WorkflowGroupReading(group, runs: []).detail.isEmpty)
    }

    @Test func aRunLaunchedAgainFromItsScriptIsNamedDescribedAndToldApart() {
        let script = """
            export const meta = { name: 'proofread-app-texts', description: 'Reads every text once',
              phases: [{ title: 'Read' }] }
            """
        let path = JSONValue.string("/x/workflows/scripts/proofread-app-texts-wf_one.js")
        let calls = [
            Self.workflow("one", to: 4, input: ["script": .string(script), "args": .string(#"{"slug":"macro"}"#)]),
            Self.workflow("two", to: 9, input: ["scriptPath": path, "args": .string(#"{"slug":"pay-day"}"#)]),
            Self.workflow("three", to: 12, input: ["scriptPath": path, "args": .object(["slug": .string("strata")])]),
        ]
        let runs = WorkflowRunAssembly.runs(messages: [Self.message("a", .assistant, calls)], agents: [])
        #expect(
            runs.map(\.name) == [
                "proofread-app-texts \u{00B7} macro", "proofread-app-texts \u{00B7} pay-day",
                "proofread-app-texts \u{00B7} strata",
            ])
        #expect(runs[1].summary == "Reads every text once")
        #expect(runs[1].phases.map(\.title) == ["Read"])
        let alone = WorkflowRunAssembly.runs(
            messages: [Self.message("a", .assistant, [calls[1]])], agents: [])
        #expect(alone.first?.name == "proofread-app-texts")
        #expect(alone.first?.summary == "Says what two is for", "the launch says it when no script is held")
    }

    @Test func runsThatShareANameAndNothingElseKeepIt() {
        let calls = [Self.workflow("one", to: 4), Self.workflow("two", to: 9)]
        let runs = WorkflowRunAssembly.runs(messages: [Self.message("a", .assistant, calls)], agents: [])
        #expect(runs.map(\.name) == ["translate", "translate"])
    }

    @Test func aRunIsTimedFromItsLaunchAndSaysItsLengthOnce() {
        let run = WorkflowRunAssembly.runs(
            messages: [Self.message("a", .assistant, [Self.workflow("one", from: 5, to: 9.5)])],
            agents: []
        )[0]
        #expect(run.elapsed(at: Self.at(600)) == 270, "from its own call and not from its message")
        #expect(!run.headline(at: Self.at(600)).contains(WorkflowRun.duration(270)))
    }
}
