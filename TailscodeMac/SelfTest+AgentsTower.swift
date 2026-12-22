import AppKit
import CodingAgentKit
import TailscodeCore

extension AgentsChecks {
    /// The tower through the window: opened when the world is looked into, a watch on the running
    /// session while it is, none the moment it is closed, and again when it comes back.
    static func theTowerOpensAndClosesWithTheWorld(_ expect: (Bool, String) throws -> Void) async throws {
        let (tower, entry) = AgentsFixtures.tower(script: AgentsFixtures.script())
        let feed = TowerFeed(tower: tower, serial: AgentsSerial())
        await tower.update(entries: [entry], reachability: ["p1": true], unread: [])
        try await Task.sleep(for: .milliseconds(1500))
        let idle = await tower.current
        try expect(idle.working.first?.isWatched == false && idle.working.first?.line == nil, "with nobody looking nothing is watched")
        let controller = AgentsFixtures.controller(feed)
        let watched = await AgentsFixtures.wait {
            await tower.current.working.first?.line == "Editing Backoff.swift"
        }
        try expect(watched, "an open window watches the running session and reads what it is doing")
        await AgentsFixtures.settle(controller)
        let fighter = controller.feed.news.wall.tiles.first
        try expect(fighter?.steps.first?.kind == .fileEdit, "and the world reads the edit it is making as its move")
        controller.closeNow()
        let released = await AgentsFixtures.wait(timeout: 5) {
            await tower.current.working.first?.isWatched == false
        }
        try expect(released, "closing the window leaves no watch behind")
        var heard: AgentFacts? = AgentDemo.facts(now: Date())
        for await facts in await tower.facts(for: "p1/s1") {
            heard = facts
            break
        }
        try expect(heard == nil, "and the session's facts are gone with it")
        controller.present(from: nil, over: nil)
        let again = await AgentsFixtures.wait {
            await tower.current.working.first?.isWatched == true
        }
        try expect(again, "a window that comes back watches again")
        controller.closeNow()
        await tower.close()
    }

    /// An approval through the real code path: a tower over a scripted session that asks, a card
    /// that appears from what the conversation says, and a press that reaches the backend.
    static func theRealPathApproves(_ expect: (Bool, String) throws -> Void) async throws {
        let (tower, entry) = AgentsFixtures.tower(script: AgentsFixtures.askingScript())
        let feed = TowerFeed(tower: tower, serial: AgentsSerial())
        await tower.update(entries: [entry], reachability: ["p1": true], unread: [])
        let controller = AgentsFixtures.controller(feed)
        let asked = await AgentsFixtures.wait {
            await tower.current.needsYou.first?.ask.object == "rm -rf build"
        }
        try expect(asked, "a session that asks says so with the command word for word")
        guard let key = await tower.current.needsYou.first?.id, let ask = await tower.current.needsYou.first?.ask
        else { throw SelfTestFailure("agents: the real ask has a key") }
        let offered = await AgentsFixtures.wait { controller.stage?.buttons.button(.approve, of: key) != nil }
        guard offered, let approve = controller.stage?.buttons.button(.approve, of: key)?.control else {
            throw SelfTestFailure("agents: the ask can be approved where its agent stands")
        }
        controller.press(approve)
        let answered = await AgentsFixtures.wait(timeout: 5) {
            controller.actions.phase(for: key, askID: ask.id) == .sent(.approve)
        }
        try expect(answered, "Approve reaches the conversation and comes back sent")
        controller.closeNow()
        await tower.close()
    }

    /// The registry binds the chord, the action opens the window, and closing it releases the feed.
    static func theShortcutOpensTheColosseum(_ expect: (Bool, String) throws -> Void) async throws {
        let set = ShortcutSet.build(overrides: [:])
        let chord = KeyChord.canonical(
            keyval: UInt32(UnicodeScalar("a").value), state: KeyChord.controlMask | KeyChord.shiftMask)
        var resolved: KeyAction?
        if let chord, case .run(let found) = set.resolve(chord, context: .normal, pending: [], awaitingApproval: false) {
            resolved = found
        }
        try expect(resolved == .toggleAgents, "Control-Shift-A is the registry's chord for the Colosseum")
        let bound = MainWindowController.boundChord(for: .toggleAgents, in: set)
        try expect(bound?.control == true && bound?.shift == true, "and the menu wears the same chord")
        let feed = DemoFeed()
        let controller = AgentsFixtures.controller(feed)
        try expect(controller.isUp && controller.isWatching && feed.isOpen, "the action opens the window, and the feed with it")
        controller.toggle(from: nil, over: nil)
        try expect(!controller.isUp && controller.stage != nil, "asked for again it leaves, and can be seen to")
        controller.stand(.gone)
        try expect(controller.stage == nil && !controller.isWatching && !feed.isOpen, "and once it is gone nothing of it is held")
    }
}
