import AppKit
import CodingAgentKit
import TailscodeCore

extension MainWindowController {
    /// The Colosseum, one per app, out of its mark in the sidebar. Opened from the menu, that mark, the
    /// orb and the shortcut, and built the first time somebody asks.
    func presentAgents() {
        let trace = Pace.traceStart()
        defer { Pace.traceEnd("agents.open", trace) }
        colosseumController().present(from: sidebar.agentsEntry, over: window)
    }

    func toggleAgents() {
        colosseumController().toggle(from: sidebar.agentsEntry, over: window)
    }

    private func colosseumController(_ fixture: DemoFeed? = nil) -> ColosseumWindowController {
        if let colosseum { return colosseum }
        let controller = ColosseumWindowController(feed: fixture ?? AgentsCenter.shared.makeFeed())
        controller.onOpenChat = { [weak self] key in self?.openAgentChat(key) == true }
        colosseum = controller
        return controller
    }

    /// A chat the board names, opened where chats open: the pane already showing it, or the
    /// focused one. A key whose chat is no longer in the listing opens nothing, and says so.
    @discardableResult
    func openAgentChat(_ key: String) -> Bool {
        let profileID = AgentsActions.profile(of: key)
        let demo = AgentDemo.chat(behind: AgentsActions.session(of: key)), sessionID = demo ?? AgentsActions.session(of: key)
        guard
            let entry = sidebar.allEntries.first(where: {
                (demo != nil || $0.profileID == profileID) && $0.session.id == sessionID
            })
        else {
            NSSound.beep()
            return false
        }
        showWindow(nil)
        window?.makeKeyAndOrderFront(nil)
        MacNotifier.clearNotices(sessionID: sessionID)
        if let pane = splitPanes.pane(showing: sessionID) {
            splitPanes.focus(pane, grabKeyboard: false)
        } else {
            sidebar.open(entry)
        }
        return true
    }

    /// `--open colosseum`, `colosseum-look`, `colosseum-ask`, `colosseum-style`, `agents-long` and `agents-away`: the
    /// Colosseum on the fictional company, so a window nobody is sitting at can be drawn and measured
    /// with no server behind it. The first four go on with their war; the others hold one board still.
    func openAgentsFixture(_ name: String) {
        let feed = DemoFeed(now: Date().addingTimeInterval(-DemoFeed.head), isLive: name.hasPrefix("colosseum"))
        let controller = colosseumController(feed)
        switch name {
        case "agents-long":
            let title = String(String(repeating: "A very long title that keeps going ", count: 6).prefix(200))
            let command = String(String(repeating: "swift build -c release --product TailscodeMac && ", count: 12).prefix(600))
            feed.replace(AgentsFixtures.longBoard(title: title, command: command))
        case "agents-away":
            feed.replace(AgentsFixtures.awayBoard())
        default:
            break
        }
        controller.present(from: sidebar.agentsEntry, over: window)
        if name == "colosseum-ask" { return lookAtFirstAsk(feed, in: controller) }
        guard name == "colosseum-look" || name == "colosseum-style" else { return }
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(1.5))
            if name == "colosseum-style" { return controller.showStyle() }
            if let first = controller.stage?.buttons.agents.first { controller.look(at: first.agent) }
        }
    }

    /// A closer look at the first agent of the fixture that asks for something, once one does.
    private func lookAtFirstAsk(_ feed: AgentsFeed, in controller: ColosseumWindowController) {
        Task { @MainActor in
            for _ in 0..<80 {
                try? await Task.sleep(for: .milliseconds(250))
                guard let asking = feed.board.needsYou.first?.id,
                    controller.stage?.buttons.agents.contains(where: { $0.agent == asking }) == true
                else { continue }
                return controller.look(at: asking)
            }
        }
    }
}
