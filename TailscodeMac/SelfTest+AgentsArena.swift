import AppKit
import CodingAgentKit
import TailscodeCore

extension AgentsChecks {
    /// The keyboard: the arrows walk the roster from card to card and fill the inspector, Return
    /// opens the selected agent's chat, and Escape lets it go and folds the inspector away.
    static func theKeyboardWalksTheRoster(_ expect: (Bool, String) throws -> Void) async throws {
        let feed = DemoFeed()
        let controller = AgentsFixtures.controller(feed)
        var opened: [String] = []
        controller.onOpenChat = { opened.append($0) }
        controller.startWatching()
        await AgentsFixtures.settle(controller)
        let roster = await AgentsFixtures.roster(controller)
        guard roster.count >= 2 else { throw SelfTestFailure("agents: the demo arena has two fighters") }
        let root = controller.arena.view
        controller.window?.makeFirstResponder(root)
        func press(_ code: UInt16, _ characters: String) {
            guard
                let event = NSEvent.keyEvent(
                    with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0,
                    windowNumber: controller.window?.windowNumber ?? 0, context: nil,
                    characters: characters, charactersIgnoringModifiers: characters,
                    isARepeat: false, keyCode: code)
            else { return }
            root.keyDown(with: event)
        }
        let order = controller.arena.roster.order
        press(124, "\u{F703}")
        try expect(controller.selectedKey == order.first, "the right arrow takes the first card")
        try expect(!controller.inspector.isCollapsed, "and a selection opens the inspector")
        try expect(AgentsFixtures.cards(in: controller).first?.isSelected == true, "the selected card is lit")
        press(124, "\u{F703}")
        try expect(controller.selectedKey == order[1], "the next press takes the next card")
        press(123, "\u{F702}")
        try expect(controller.selectedKey == order.first, "the left arrow steps back")
        press(36, "\r")
        try expect(opened == [order.first].compactMap { $0 }, "Return opens the selected agent's chat")
        press(53, "\u{1B}")
        try expect(controller.selectedKey == nil && controller.inspector.isCollapsed, "Escape lets it go and folds the inspector")
        controller.stopWatching()
    }

    /// A session nobody watches says so in its peek, and offers to watch it.
    static func aListedAgentSaysSo(_ expect: (Bool, String) throws -> Void) async throws {
        let feed = DemoFeed()
        let controller = AgentsFixtures.controller(feed)
        controller.startWatching()
        await AgentsFixtures.settle(controller)
        guard let listed = feed.board.working.first(where: { !$0.isWatched }) else {
            throw SelfTestFailure("agents: the demo board has a listed row")
        }
        try expect(controller.arena.roster.order.contains(listed.id), "it has a seat in the stands")
        controller.select(key: listed.id, from: .code)
        await AgentsFixtures.settle(controller)
        try expect(controller.arena.roster.seatViews.contains(where: \.isSelected), "its seat is lit while its peek is open")
        try expect(controller.peek.texts.contains(AgentsWords.listedOnly), "a listed agent is read as listed only")
        try expect(controller.peek.texts.contains(Localized.text("Watch this one")), "and offers to watch it")
        controller.stopWatching()
    }

    /// What a call is about, under the words: the whole command, or the path with what changed, and
    /// no tool's name.
    static func theObjectSitsUnderWhatItIsDoing(_ expect: (Bool, String) throws -> Void) async throws {
        let feed = DemoFeed()
        let controller = AgentsFixtures.controller(feed)
        controller.startWatching()
        guard let row = feed.board.working.first else { throw SelfTestFailure("agents: a working row") }
        controller.select(key: row.id, from: .code)
        let facts = AgentDemo.facts(now: Date())
        controller.peek.apply(facts: facts)
        controller.peek.renderNow()
        await AgentsFixtures.settle(controller)
        try expect(
            facts.object.map { controller.peek.texts.contains($0.text) } ?? true,
            "what the call is about is shown under the line")
        try expect(
            facts.tool.map { !controller.peek.texts.contains($0) } ?? true,
            "and a tool's name is not")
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
        controller.peek.apply(facts: ran)
        controller.peek.renderNow()
        await AgentsFixtures.settle(controller)
        try expect(controller.peek.texts.contains(command), "and the peek shows every line of it")
        let faults = AgentsFixtures.problems(in: controller.peek.view, label: "peek object")
        try expect(faults.isEmpty, "the peek with a command is whole: \(faults.prefix(2))")
        controller.stopWatching()
    }

    /// A five-line command is five lines on the card, and one a hundred lines long scrolls inside it.
    static func aMultiLineCommandShowsEveryLine(_ expect: (Bool, String) throws -> Void) async throws {
        let five = "ls\ncd build\nrm -rf cache\nswift build -c release\necho done"
        let hundred = (1...100).map { "echo step \($0)" }.joined(separator: "\n")
        for (command, lines) in [(five, 5), (hundred, 100)] {
            let feed = DemoFeed()
            let controller = AgentsFixtures.controller(feed)
            controller.startWatching()
            feed.replace(AgentsFixtures.longBoard(title: "Ask", command: command))
            await AgentsFixtures.settle(controller)
            await AgentsFixtures.roster(controller)
            guard let card = AgentsFixtures.cards(in: controller).first(where: \.isAsking) else {
                throw SelfTestFailure("agents: a card for the command")
            }
            let said = feed.board.needsYou.first?.ask.object
            try expect(said == command, "Core's ask carries the whole command, not its first line")
            try expect(card.block.commandText == command, "the card shows all \(lines) lines word for word")
            let line = NSLayoutManager().defaultLineHeight(for: MacTheme.Ramp.font(.code))
            try expect(card.block.commandHeight >= line * CGFloat(lines) - 1, "the text is as tall as its \(lines) lines")
            if lines == 5 {
                try expect(card.block.commandBoxHeight >= card.block.commandHeight, "five lines are shown in full, not cut")
            } else {
                try expect(card.block.commandBoxHeight <= AgentsAskBlockView.commandCeiling + 1, "a long command stops at the ceiling")
                try expect(card.block.commandHeight > AgentsAskBlockView.commandCeiling, "and scrolls inside the card rather than being cut")
            }
            controller.stopWatching()
        }
    }
}
