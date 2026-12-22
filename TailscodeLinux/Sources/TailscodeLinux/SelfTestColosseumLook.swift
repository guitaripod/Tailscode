import CAdw
import CGtkShim
import CodingAgentKit
import Foundation
import TailscodeCore

extension SelfTest {
    /// A closer look at one agent: what it does and to what, its last steps, what it has cost so far,
    /// and the ways to stop it, nudge it or open its chat, each saying what came of it.
    static func checkColosseumLook(_ check: ColosseumCheck) throws {
        let source = check.source, log = check.log, working = AgentDemo.studio + "/w", ask = AgentDemo.homelab + "/ask"
        let view = try check.open(lookingAt: working)
        check.wait(3) { view.look.key == working && view.look.peek.stepCount > 0 }
        let peek = view.look.peek
        try check.expect(view.look.key == working && view.look.isUp, "it opens looking at the agent it was asked about")
        try check.expect(check.text(peek.doingLabel).contains("Backoff"), "the look says what it is doing: \(check.text(peek.doingLabel))")
        try check.expect(
            check.text(peek.objectLabel).hasSuffix("Backoff.swift") && gtk_widget_get_visible(peek.objectLabel) != 0,
            "and to what, the whole path: \(check.text(peek.objectLabel))")
        try check.expect(peek.stepCount > 0, "and lists its last steps")
        try check.expect(
            peek.meterReading.hasCost && peek.meterReading.costText.hasPrefix("\u{2248}")
                && peek.meterReading.costCaptionText == Localized.text("API estimate"),
            "what it cost is marked as an estimate: \(peek.meterReading.costText) \(peek.meterReading.costCaptionText)")

        let asked = log.asked.count, stopped = source.stops.count
        tailscode_emit_clicked(peek.stopControl)
        check.pump(0.2)
        try check.expect(log.asked.count == asked + 1 && log.asked.last == "Fix reconnect test" && source.stops.count == stopped, "Stop asks first, naming the chat")
        log.confirm()
        check.wait(3) { source.stops.count > stopped }
        try check.expect(source.stops.last == working, "and stops it once that is confirmed")

        gtk_editable_set_text(op(peek.nudgeField), "try the retry path first")
        check.pump(0.1)
        source.reply(nudge: .failed("The server refused it"))
        tailscode_emit_clicked(peek.nudgeControl)
        check.wait(3) { check.text(peek.errorLabel).contains("The server refused it") }
        try check.expect(
            check.text(peek.errorLabel).contains("The server refused it") && gtk_widget_get_sensitive(peek.nudgeControl) != 0,
            "a nudge that failed says why and can be sent again")
        source.reply(nudge: .needsChat)
        let opened = log.opened.count
        tailscode_emit_clicked(peek.nudgeControl)
        check.wait(3) { log.opened.count > opened }
        try check.expect(
            log.opened.last?.0 == working && log.opened.last?.1 == "try the retry path first",
            "a server with no queue has the chat opened with the words in its box: \(String(describing: log.opened.last))")
        gtk_editable_set_text(op(peek.nudgeField), "")

        view.look(at: ask)
        check.wait(3) { peek.askCard != nil }
        try check.expect(
            peek.askCard.map { check.text($0.objectLabel) }?.contains("swift build") == true && gtk_widget_get_visible(peek.objectLabel) == 0,
            "one that asks shows the command once, whole")
        view.look(at: ask)
        try check.expect(!view.look.isUp, "asked for again, the look goes")
        _ = view.handleKey(0x31, 0, in: check.window)
        try check.expect(view.look.key == view.buttons.agents.first?.agent, "1 looks at the first of them")
        _ = view.handleKey(Keymap.escape, 0, in: check.window)
        try check.expect(!view.look.isUp && check.door.isUp, "Escape closes the look")
        _ = view.handleKey(Keymap.escape, 0, in: check.window)
        try check.expect(!check.door.isUp, "and then the world")
        check.wait(4) { check.door.view == nil }
    }

    /// The one thing a person is asked to trust is the exact command: it is laid out whole however long
    /// it is, scrolls once it would fill the look, and loses no line either way.
    static func checkColosseumCommands(_ check: ColosseumCheck) throws {
        let now = Date(), ask = AgentDemo.homelab + "/ask"
        func card(for command: String?) throws -> AgentsAskCard {
            check.source.publish(AgentsStress.board(now: now, askCommand: command))
            check.pump(0.6)
            guard let card = check.door.view?.look.peek.askCard else { throw SelfTestFailure("colosseum: a long command has no card") }
            return card
        }
        func natural(_ label: ColosseumCheck.Widget) -> Int32 {
            var height: Int32 = 0
            pango_layout_get_pixel_size(gtk_label_get_layout(op(label)), nil, &height)
            return height
        }
        let view = try check.open()
        _ = try? card(for: nil)
        view.look(at: ask)
        let long = try card(for: nil), line = Gtk.label("x", css: "agents-object", selectable: false)
        let lineHeight = natural(line)
        g_object_ref_sink(UnsafeMutableRawPointer(line))
        g_object_unref(UnsafeMutableRawPointer(line))
        try check.expect(check.text(long.objectLabel) == AgentsStress.command(), "every word of a command is there")
        try check.expect(
            gtk_widget_get_height(long.objectLabel) >= natural(long.objectLabel) - 1 && gtk_widget_get_height(long.objectLabel) >= lineHeight * 3,
            "and none of it is cut: \(gtk_widget_get_height(long.objectLabel)) of \(natural(long.objectLabel))")
        if let inside = Gtk.bounds(of: long.objectLabel, in: view.look.widget) {
            try check.expect(inside.x >= 0 && inside.x + inside.width <= Double(gtk_widget_get_width(view.look.widget)) + 1, "nor runs out of the look: \(inside)")
        }
        let five = "ls\ncd /tmp/build\nrm -rf ./cache ./derived\ngit clean -fdx\necho finished all of it, every last line"
        let short = try card(for: five)
        try check.expect(check.text(short.objectLabel) == five && !short.objectScrolls, "five lines are laid out whole")
        let forty = (0..<40).map { "step \($0): swift build --configuration release" }.joined(separator: "\n")
        let tall = try card(for: forty)
        try check.expect(
            tall.objectScrolls && check.text(tall.objectLabel) == forty && natural(tall.objectLabel) > AgentsAskCard.objectCeiling
                && gtk_widget_get_height(tall.objectBox) <= AgentsAskCard.objectCeiling + 24,
            "forty scroll in their own box: \(gtk_widget_get_height(tall.objectBox)) of \(natural(tall.objectLabel))")
        check.source.publish(AgentDemo.board(now: now))
        try check.leave()
    }

    /// The real tower over Core's scripted demo servers: it watches a running session while the world
    /// is in front, lets it go as it leaves, and watches it again when it is back.
    static func checkColosseumTower() throws -> Int {
        let profile = DemoWorld.claudeProfile
        guard let backend = DemoWorld.backend(for: profile.id) else { throw SelfTestFailure("colosseum tower: the demo world has no backend") }
        let sessions: [AgentSession] = agentsBlocking { (try? await backend.listSessions()) ?? [] }
        let entries = sessions.map {
            SessionEntry(profileID: profile.id, profileName: profile.name, host: "studio", backendType: .claudeCode, session: $0)
        }
        let tower = AgentTower(
            setup: AgentTowerSetup(backend: { $0 == profile.id ? DemoWorld.backend(for: $0) : nil }, catalog: { _ in [] }))
        agentsBlocking { await tower.update(entries: entries, reachability: [profile.id: true], unread: []) }
        guard let running = entries.first(where: { $0.session.isWorking }).map({ profile.id + "/" + $0.session.id }) else {
            throw SelfTestFailure("colosseum tower: the demo world runs no session")
        }
        func isWatched() -> Bool { agentsBlocking { await firstFacts(tower, key: running) } != nil }
        let check = ColosseumCheck(instead: TowerSource(tower: tower))
        defer { check.close() }
        try check.expect(!isWatched(), "a closed tower watches nothing")
        for time in ["first", "second"] {
            let view = try check.open()
            check.wait(8, for: isWatched)
            try check.expect(isWatched(), "it watches the running session the \(time) time it is looked into")
            check.wait(4) { view.feed.news.wall.tiles.contains { $0.id == running } }
            try check.expect(view.feed.news.wall.tiles.contains { $0.id == running }, "which has its place in the world")
            try check.leave()
            check.wait(6) { !isWatched() }
            try check.expect(!isWatched(), "and lets go of it when nobody does")
        }
        return check.claims
    }

    private static func firstFacts(_ tower: AgentTower, key: String) async -> AgentFacts? {
        for await facts in await tower.facts(for: key) { return facts }
        return nil
    }

    static func agentsBlocking<Value: Sendable>(_ work: @escaping @Sendable () async -> Value) -> Value {
        let box = PlainBox<Value>()
        Task { box.value = await work() }
        while box.value == nil {
            while g_main_context_iteration(nil, 0) != 0 {}
            usleep(2000)
        }
        return box.value!
    }
}
