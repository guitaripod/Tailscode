import AppKit
import CodingAgentKit
import TailscodeCore

extension AgentsChecks {
    /// A session nobody watches says so in its peek, and offers to watch it.
    static func aListedAgentSaysSo(_ expect: (Bool, String) throws -> Void) async throws {
        ColosseumStyleStore.save(ColosseumStyle(room: .board))
        defer { ColosseumStyleStore.save(.standard) }
        let feed = DemoFeed()
        let controller = AgentsFixtures.controller(feed)
        await AgentsFixtures.settle(controller)
        guard let listed = feed.board.working.first(where: { !$0.isWatched }) else {
            throw SelfTestFailure("agents: the demo board has a listed row")
        }
        guard let chip = controller.stage?.buttons.button(.chip, of: listed.id)?.control else {
            throw SelfTestFailure("agents: a listed agent has a place in the stands")
        }
        controller.press(chip)
        let peek = await AgentsFixtures.look(controller)
        try expect(controller.look.key == listed.id, "a press on its place looks closer at it")
        try expect(peek.texts.contains(AgentsWords.listedOnly), "a listed agent is read as listed only")
        try expect(peek.texts.contains(Localized.text("Watch this one")), "and offers to watch it")
        peek.onWatch?(listed.id)
        try expect(feed.watched == [listed.id], "which the tower is asked to do")
        controller.closeNow()
    }

    /// What a call is about, under the words: the whole command, or the path with what changed, and
    /// no tool's name.
    static func theObjectSitsUnderWhatItIsDoing(_ expect: (Bool, String) throws -> Void) async throws {
        let feed = DemoFeed()
        let controller = AgentsFixtures.controller(feed)
        await AgentsFixtures.settle(controller)
        guard let row = feed.board.working.first else { throw SelfTestFailure("agents: a working row") }
        controller.look(at: row.id)
        let facts = AgentDemo.facts(now: Date())
        controller.look.peek.apply(facts: facts)
        let peek = await AgentsFixtures.look(controller)
        try expect(facts.object.map { peek.texts.contains($0.text) } ?? true, "what the call is about is shown under the line")
        try expect(facts.tool.map { !peek.texts.contains($0) } ?? true, "and a tool's name is not")
        let command = "cd build\nrm -rf cache\nswift build -c release\necho done"
        let running = ToolCall(
            id: "bash", name: "Bash", status: .running, input: .object(["command": .string(command)]))
        let turn = ChatMessage(
            id: "a-bash", role: .assistant, agentType: .claudeCode,
            parts: [MessagePart(id: "p-bash", kind: .tool(running))],
            createdAt: Date().addingTimeInterval(-30), isStreaming: true)
        let ran = AgentFacts.read(
            state: ConversationState(
                messages: [AgentsFixtures.message("go"), turn], status: .running,
                hasLoadedTranscript: true),
            agents: [], now: Date())
        try expect(ran.object?.kind == .command && ran.object?.text == command, "Core reads the whole command, every line")
        peek.apply(facts: ran)
        _ = await AgentsFixtures.look(controller)
        try expect(peek.texts.contains(command), "and the closer look shows every line of it")
        let faults = AgentsFixtures.problems(in: peek.view, label: "closer look")
        try expect(faults.isEmpty, "a closer look with a command is whole: \(faults.prefix(2))")
        controller.closeNow()
    }

    /// A five-line command is five lines in the closer look, and one a hundred lines long scrolls there.
    static func aMultiLineCommandShowsEveryLine(_ expect: (Bool, String) throws -> Void) async throws {
        let five = "ls\ncd build\nrm -rf cache\nswift build -c release\necho done"
        let hundred = (1...100).map { "echo step \($0)" }.joined(separator: "\n")
        for (command, lines) in [(five, 5), (hundred, 100)] {
            let feed = DemoFeed()
            feed.replace(AgentsFixtures.longBoard(title: "Ask", command: command))
            let controller = AgentsFixtures.controller(feed)
            await AgentsFixtures.settle(controller)
            guard let ask = feed.board.needsYou.first else { throw SelfTestFailure("agents: the long board asks") }
            try expect(ask.ask.object == command, "Core's ask carries the whole command, not its first line")
            let kinds = AgentsFixtures.controls(controller, of: ask.id).map(\.kind)
            try expect(lines == 5 || !kinds.contains(.approve), "a command that is not whole on the plate cannot be approved there: \(kinds)")
            controller.look(at: ask.id)
            let block = await AgentsFixtures.look(controller).askBlock
            try expect(block.commandText == command, "the closer look shows all \(lines) lines word for word")
            let line = NSLayoutManager().defaultLineHeight(for: MacTheme.Ramp.font(.code))
            try expect(block.commandHeight >= line * CGFloat(lines) - 1, "the text is as tall as its \(lines) lines")
            if lines == 5 {
                try expect(block.commandBoxHeight >= block.commandHeight, "five lines are shown in full, not cut")
            } else {
                try expect(block.commandBoxHeight <= AgentsAskBlockView.commandCeiling + 1, "a long command stops at the ceiling")
                try expect(block.commandHeight > AgentsAskBlockView.commandCeiling, "and scrolls rather than being cut")
            }
            controller.closeNow()
        }
    }
}
