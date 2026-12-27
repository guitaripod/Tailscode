import CodingAgentKit
import Foundation
import TailscodeCore
import Testing

@testable import Tailscode

/// A page of agents' cards is built once. Every word of the answer under them builds the transcript
/// again, so a message whose agents stand as they did hands its rows back, and an agent moving
/// changes its own card and builds nothing.
@MainActor
struct AgentRowMemoTests {
    private static let day = Date(timeIntervalSince1970: 1_700_000_000)

    private func work(_ turn: Int) -> ChatMessage {
        let calls = (0..<4).map { index in
            MessagePart(
                id: "c\(index)",
                kind: .tool(
                    ToolCall(
                        id: "call-\(turn)-\(index)", name: "Agent", status: .completed,
                        input: .object(["description": .string("Translate")]), output: "All \(index) done.")))
        }
        return ChatMessage(
            id: "work-\(turn)", role: .assistant, agentType: .claudeCode,
            parts: [MessagePart(id: "t", kind: .text("Splitting it up."))] + calls,
            createdAt: Self.day.addingTimeInterval(Double(turn) * 60),
            completedAt: Self.day.addingTimeInterval(Double(turn) * 60 + 30))
    }

    private func writing(_ words: Int) -> ChatMessage {
        ChatMessage(
            id: "answer", role: .assistant, agentType: .claudeCode,
            parts: [MessagePart(id: "t", kind: .text(String(repeating: "word ", count: words)))],
            createdAt: Self.day.addingTimeInterval(9_000), isStreaming: true)
    }

    private func placement(turns: Int, moved: String? = nil) -> ChatViewController.SubagentPlacement {
        var placement = ChatViewController.SubagentPlacement()
        for turn in 0..<turns {
            for index in 0..<4 {
                let id = "call-\(turn)-\(index)"
                placement.byToolUse[id] = SubagentCard(
                    agentID: "agent-\(id)", title: "Translate", agentType: "bulk", isActive: id == moved,
                    isCompleted: id != moved, updatedAt: Self.day, expanded: false, isLoading: false,
                    steps: [], report: nil)
            }
        }
        return placement
    }

    private func cards(in rows: [ChatRow]) -> [SubagentCard] {
        rows.compactMap { row in
            if case .subagent(let card) = row.content { return card }
            return nil
        }
    }

    @Test("A word under a page of agents builds none of their messages again")
    func wordsLeaveTheCardsAlone() {
        let memo = SegmentRowMemo()
        let settled = (0..<5).map(work)
        let first = ChatRowBuilder.makeRows(
            from: settled + [writing(3)], agents: placement(turns: 5), turnOpen: true, memo: memo)
        #expect(cards(in: first).count == 20)
        #expect(cards(in: first).allSatisfy { $0.answer?.hasSuffix("done.") == true })
        let built = memo.messageBuilds
        for words in 4..<14 {
            let rows = ChatRowBuilder.makeRows(
                from: settled + [writing(words)], agents: placement(turns: 5), turnOpen: true, memo: memo)
            #expect(cards(in: rows) == cards(in: first))
        }
        #expect(memo.messageBuilds == built)
        #expect(memo.messageHits == 50)
    }

    @Test("An agent that moves is drawn as it stands now, and nothing is built for it")
    func oneAgentMoves() {
        let memo = SegmentRowMemo()
        let messages = (0..<5).map(work) + [writing(3)]
        let first = ChatRowBuilder.makeRows(
            from: messages, agents: placement(turns: 5), turnOpen: true, memo: memo)
        let built = memo.messageBuilds
        let read = memo.answersRead
        let rows = ChatRowBuilder.makeRows(
            from: messages, agents: placement(turns: 5, moved: "call-2-1"), turnOpen: true, memo: memo)
        #expect(cards(in: rows).filter(\.isActive).map(\.agentID) == ["agent-call-2-1"])
        #expect(cards(in: rows).map(\.spawnSummary) == cards(in: first).map(\.spawnSummary))
        let settled = ChatRowBuilder.makeRows(
            from: messages, agents: placement(turns: 5), turnOpen: true, memo: memo)
        #expect(settled == first)
        #expect(memo.messageBuilds == built && memo.answersRead == read)
    }

    @Test("A call that is another agent's now has its message built again")
    func anotherAgentTakesTheCall() {
        let memo = SegmentRowMemo()
        let messages = [work(0), writing(3)]
        var placement = placement(turns: 1)
        _ = ChatRowBuilder.makeRows(from: messages, agents: placement, turnOpen: true, memo: memo)
        let built = memo.messageBuilds
        placement.byToolUse["call-0-1"] = placement.byToolUse["call-0-1"].map {
            SubagentCard(
                agentID: "another", title: $0.title, agentType: $0.agentType, isActive: true, isCompleted: false,
                updatedAt: $0.updatedAt, expanded: false, isLoading: false, steps: [], report: nil)
        }
        let rows = ChatRowBuilder.makeRows(from: messages, agents: placement, turnOpen: true, memo: memo)
        #expect(memo.messageBuilds == built + 1)
        #expect(rows.map(\.id).contains("agent:another") && !rows.map(\.id).contains("agent:agent-call-0-1"))
    }

    /// A server of Claude Code hands a running turn over as one message, so the words come in the
    /// message that sent the agents.
    @Test("A word of the answer in the message that sent the agents reads none of what they answered again")
    func wordsBesideTheCards() {
        let memo = SegmentRowMemo()
        func turn(words: Int, last: String = "All 3 done.") -> ChatMessage {
            var parts = work(0).parts
            parts[4] = MessagePart(
                id: "c3", kind: .tool(ToolCall(id: "call-0-3", name: "Agent", status: .completed, output: last)))
            return ChatMessage(
                id: "work-0", role: .assistant, agentType: .claudeCode,
                parts: parts + [MessagePart(id: "a", kind: .text(String(repeating: "word ", count: words)))],
                createdAt: Self.day, isStreaming: true)
        }
        func answers(_ message: ChatMessage) -> [String?] {
            cards(
                in: ChatRowBuilder.makeRows(
                    from: [message], agents: placement(turns: 1), turnOpen: true, memo: memo)
            ).map(\.answer)
        }
        for words in 1..<12 {
            #expect(answers(turn(words: words)) == ["All 0 done.", "All 1 done.", "All 2 done.", "All 3 done."])
        }
        #expect(memo.answersRead == 4)
        #expect(answers(turn(words: 12, last: "One failed.")).last == "One failed.")
        #expect(memo.answersRead == 5)
    }

    /// The brain of the first message's turn, standing before its first call and leaving every part
    /// of the message to the chat.
    private func brains(stamp: Int, anchor: String = "work-0:c0") -> BrainLayout {
        let table = BrainLayout.Table()
        let outline = NeuralTurnOutline(
            id: "work-0", stepCount: 4, anchor: anchor, anchorMessageID: "work-0", answerPartIDs: [],
            boardPartIDs: [], keptPartIDs: ["work-0:t", "work-0:c0", "work-0:c1", "work-0:c2", "work-0:c3"],
            messageIDs: ["work-0", "answer"], partCount: 6, outcome: .running, startedAt: nil, endedAt: nil,
            modelID: nil, effort: nil)
        table.set(
            BrainLayout.Turn(
                id: "work-0", anchor: anchor, anchorMessageID: "work-0", outline: outline,
                row: BrainRow(turnID: "work-0", stamp: stamp, isOpen: false, isLatest: true, showsRows: false)))
        return BrainLayout(table: table)
    }

    private func brainStamps(in rows: [ChatRow]) -> [Int] {
        rows.compactMap { row in
            if case .brain(let brain) = row.content { return brain.stamp }
            return nil
        }
    }

    @Test("A step of the turn changes the brain's row and builds none of the agents beside it again")
    func aStepLeavesTheCardsAlone() {
        let memo = SegmentRowMemo()
        let messages = [work(0), writing(3)]
        func rows(stamp: Int, anchor: String = "work-0:c0") -> [ChatRow] {
            ChatRowBuilder.makeRows(
                from: messages, agents: placement(turns: 1), turnOpen: true, memo: memo,
                brains: brains(stamp: stamp, anchor: anchor))
        }
        let first = rows(stamp: 1)
        #expect(brainStamps(in: first) == [1] && cards(in: first).count == 4)
        let built = memo.messageBuilds
        for stamp in 2..<6 {
            let next = rows(stamp: stamp)
            #expect(brainStamps(in: next) == [stamp])
            #expect(next.map(\.id) == first.map(\.id))
            #expect(cards(in: next) == cards(in: first))
        }
        #expect(memo.messageBuilds == built)
        let moved = rows(stamp: 6, anchor: "work-0:c2")
        #expect(memo.messageBuilds == built + 1)
        #expect(brainStamps(in: moved) == [6] && moved.map(\.id) != first.map(\.id))
    }

    /// Where a chat reports no usage, how full its window is comes from counting its own words.
    @Test("A word of the answer leaves the brain's row as it was, however the window's fill is known")
    func wordsLeaveTheBrainAlone() throws {
        let store = BrainStore()
        let work = ChatMessage(
            id: "work", role: .assistant, agentType: .claudeCode,
            parts: [
                MessagePart(
                    id: "c", kind: .tool(ToolCall(id: "call", name: "Bash", status: .completed, output: "ok")))
            ],
            createdAt: Self.day, completedAt: Self.day.addingTimeInterval(30))
        func row(words: Int) -> BrainRow? {
            let context = NeuralBrainContext(
                fill: ContextFill(used: 40_000 + words, window: 200_000, model: nil, basis: .estimated))
            return store.prepare(
                messages: [work, writing(words)], running: true, awaiting: .none, context: { _ in context }
            ).turn(startingAt: "work")?.row
        }
        let first = try #require(row(words: 200))
        for words in 201..<220 { #expect(row(words: words) == first) }
        #expect(row(words: 9_000) != first)
    }

    @Test("Agents the server stops listing give their calls back to the steps")
    func agentsLeave() {
        let memo = SegmentRowMemo()
        let messages = (0..<2).map(work) + [writing(3)]
        _ = ChatRowBuilder.makeRows(from: messages, agents: placement(turns: 2), turnOpen: true, memo: memo)
        let rows = ChatRowBuilder.makeRows(from: messages, agents: .init(), turnOpen: true, memo: memo)
        #expect(cards(in: rows).isEmpty)
        let back = ChatRowBuilder.makeRows(from: messages, agents: placement(turns: 2), turnOpen: true, memo: memo)
        #expect(cards(in: back).count == 8)
    }

    @Test("An agent's own transcript is gathered once until it is another one")
    func digestsAreKept() {
        var digests = ChatViewController.AgentDigests()
        let first = digests.digest(of: "a", from: [work(0)])
        #expect(first.steps.count == 4 && first.report == "Splitting it up.")
        #expect(digests.digest(of: "a", from: [work(0)]).steps == first.steps)
        #expect(digests.digest(of: "a", from: [work(0), work(1)]).steps.count == 8)
        #expect(digests.digest(of: "a", from: nil).steps.isEmpty)
    }
}
