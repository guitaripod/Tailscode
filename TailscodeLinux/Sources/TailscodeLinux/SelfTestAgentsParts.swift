import CAdw
import CGtkShim
import CodingAgentKit
import Foundation
import TailscodeCore

extension SelfTest {
    static func checkAgentsWrapping(
        _ window: AgentsWindow, expect: (Bool, String) throws -> Void, pump: (Double) -> Void
    ) throws {
        let now = Date()
        window.apply(board: AgentsStress.board(now: now))
        pump(0.45)
        let arena = window.arena
        guard let asking = arena.cardViews.first, asking.isAsking, let card = asking.ask else {
            throw SelfTestFailure("agents: the long board lost its asking card")
        }
        func fits(_ widget: UnsafeMutablePointer<GtkWidget>, _ label: String) throws {
            guard let box = Gtk.bounds(of: widget, in: window.window) else {
                throw SelfTestFailure("agents: \(label) has no place in the window")
            }
            var least: Int32 = 0
            var natural: Int32 = 0
            var ignoredA: Int32 = 0
            var ignoredB: Int32 = 0
            gtk_widget_measure(
                widget, GTK_ORIENTATION_VERTICAL, Int32(box.width.rounded()), &least, &natural, &ignoredA,
                &ignoredB)
            try expect(
                box.height >= Double(natural) - 1,
                "\(label) is not clipped: allocated \(box.height) of \(natural) at \(box.width)")
        }
        let object = card.objectLabel
        try fits(object, "a command four hundred characters long")
        var lineLeast: Int32 = 0
        var lineNatural: Int32 = 0
        var ignoredA: Int32 = 0
        var ignoredB: Int32 = 0
        let probe = Gtk.label("x", css: "agents-object", selectable: false)
        gtk_widget_measure(probe, GTK_ORIENTATION_VERTICAL, -1, &lineLeast, &lineNatural, &ignoredA, &ignoredB)
        try expect(
            gtk_widget_get_height(object) >= lineNatural * 3,
            "the command wraps onto several lines: \(gtk_widget_get_height(object)) against \(lineNatural)")
        if let inside = Gtk.bounds(of: object, in: asking.widget) {
            try expect(
                inside.x >= 0 && inside.x + inside.width <= Double(gtk_widget_get_width(asking.widget)) + 1,
                "and stays inside its card: \(inside.x)+\(inside.width) of \(gtk_widget_get_width(asking.widget))")
        }
        try fits(asking.widget, "the whole card")
        try expect(
            gtk_widget_get_width(asking.widget) <= AgentsArenaCard.askWidth + 2,
            "an asking card keeps its width: \(gtk_widget_get_width(asking.widget))")
        for other in arena.cardViews.dropFirst() {
            try expect(
                gtk_widget_get_width(other.widget) <= AgentsArenaCard.width + 2,
                "a fighter's card keeps its width however long its chat's title: \(gtk_widget_get_width(other.widget))")
        }
        try expect(
            arena.stage.chromeTop >= arena.chromeHeight,
            "the ground stays below the roster: \(arena.stage.chromeTop) under \(arena.chromeHeight)")
        let five = "ls\ncd /tmp/build\nrm -rf ./cache ./derived\ngit clean -fdx\necho finished all of it, every last line"
        window.apply(board: AgentsStress.board(now: now, askCommand: five))
        pump(0.45)
        guard let multi = arena.cardViews.first?.ask else {
            throw SelfTestFailure("agents: the five-line ask has no card")
        }
        let shown = gtk_label_get_text(op(multi.objectLabel)).map { String(cString: $0) } ?? ""
        try expect(shown == five, "every line of a five-line command is shown: \(shown.split(separator: "\n").count) lines")
        try fits(multi.objectLabel, "the five-line command")
        guard let labelBox = Gtk.bounds(of: multi.objectLabel, in: window.window),
            let holderBox = Gtk.bounds(of: multi.objectBox, in: window.window)
        else { throw SelfTestFailure("agents: the five-line command has no place") }
        try expect(
            labelBox.height >= Double(lineNatural) * 2.5 && holderBox.height >= labelBox.height - 1,
            "and the card holds all five without scrolling: \(labelBox.height) in \(holderBox.height)")
        try expect(!multi.objectScrolls, "five lines are laid out whole, not scrolled")
        let forty = (0..<40).map { "step \($0): swift build --configuration release" }.joined(separator: "\n")
        window.apply(board: AgentsStress.board(now: now, askCommand: forty))
        pump(0.45)
        guard let tall = arena.cardViews.first?.ask,
            let tallHolder = Gtk.bounds(of: tall.objectBox, in: window.window)
        else { throw SelfTestFailure("agents: the forty-line ask has no card") }
        var tallLeast: Int32 = 0
        var tallNatural: Int32 = 0
        gtk_widget_measure(
            tall.objectLabel, GTK_ORIENTATION_VERTICAL, gtk_widget_get_width(tall.objectLabel),
            &tallLeast, &tallNatural, &ignoredA, &ignoredB)
        try expect(
            tall.objectScrolls && tallHolder.height <= Double(AgentsAskCard.objectCeiling) + 24
                && tallNatural > AgentsAskCard.objectCeiling,
            "a command too long for a card scrolls inside it and loses no line: box \(tallHolder.height) of \(tallNatural)")
        try expect(
            (gtk_label_get_text(op(tall.objectLabel)).map { String(cString: $0) } ?? "") == forty,
            "all forty lines are in the box")
        pump(0.2)
        try expect(
            arena.stage.chromeTop >= arena.chromeHeight,
            "and the ground makes room under it: \(arena.stage.chromeTop) under \(arena.chromeHeight)")
        try expect(arena.stage.wordsHeld <= 96, "the stage keeps at most 96 lines of words: \(arena.stage.wordsHeld)")
        window.apply(board: AgentDemo.board(now: now))
        pump(0.4)
    }

    /// The real tower over Core's scripted demo servers: opened by the window it holds a watch on a
    /// running session, closed it holds none, and opened again it watches once more.
    static func checkAgentsTower(pump: (Double) -> Void) throws -> Int {
        var claims = 0
        func expect(_ condition: Bool, _ label: String) throws {
            guard condition else { throw SelfTestFailure("agents tower: \(label)") }
            claims += 1
        }
        let profile = DemoWorld.claudeProfile
        guard let backend = DemoWorld.backend(for: profile.id) else {
            throw SelfTestFailure("agents tower: the demo world has no backend")
        }
        let sessions: [AgentSession] = agentsBlocking { (try? await backend.listSessions()) ?? [] }
        let entries = sessions.map {
            SessionEntry(
                profileID: profile.id, profileName: profile.name, host: "studio",
                backendType: .claudeCode, session: $0)
        }
        try expect(entries.contains { $0.session.isWorking }, "the demo world lists a running session")
        let tower = AgentTower(
            setup: AgentTowerSetup(
                backend: { $0 == profile.id ? DemoWorld.backend(for: $0) : nil }, catalog: { _ in [] }))
        agentsBlocking {
            await tower.update(entries: entries, reachability: [profile.id: true], unread: [])
        }
        let working = entries.first { $0.session.isWorking }.map { profile.id + "/" + $0.session.id } ?? ""
        func watched() -> Bool {
            agentsBlocking { await Self.firstFacts(tower, key: working) } != nil
        }
        try expect(!watched(), "a closed tower watches nothing")
        let log = AgentsHookLog()
        let window = AgentsWindow.present(parent: nil, source: TowerSource(tower: tower), hooks: log.hooks)
        var waited = 0.0
        while !watched(), waited < 6 {
            pump(0.1)
            waited += 0.1
        }
        try expect(watched(), "an open board watches the running session")
        try expect(
            agentsBlocking { await tower.current }.working.contains { $0.id == working }
                || agentsBlocking { await tower.current }.finished.contains { $0.id == working }
                || agentsBlocking { await tower.current }.background.contains { $0.id == working }
                || agentsBlocking { await tower.current }.needsYou.contains { $0.id == working },
            "and the board it publishes carries that session")
        window.close()
        pump(0.5)
        try expect(!window.isLive && AgentsWindow.current == nil, "closing the window ends its work")
        var gone = 0.0
        while watched(), gone < 4 {
            pump(0.1)
            gone += 0.1
        }
        try expect(!watched(), "and the tower is left holding no watch")
        let reopened = AgentsWindow.present(parent: nil, source: TowerSource(tower: tower), hooks: log.hooks)
        var back = 0.0
        while !watched(), back < 6 {
            pump(0.1)
            back += 0.1
        }
        try expect(watched(), "a reopened board watches again")
        reopened.close()
        pump(0.5)
        var again = 0.0
        while watched(), again < 4 {
            pump(0.1)
            again += 0.1
        }
        try expect(!watched(), "and lets it go again")
        return claims
    }

    static func firstFacts(_ tower: AgentTower, key: String) async -> AgentFacts? {
        for await facts in await tower.facts(for: key) { return facts }
        return nil
    }

    static func agentsBlocking<T: Sendable>(_ work: @escaping @Sendable () async -> T) -> T {
        let box = AgentsBlockingBox<T>()
        let done = DispatchSemaphore(value: 0)
        Task {
            box.value = await work()
            done.signal()
        }
        while done.wait(timeout: .now()) != .success {
            while g_main_context_iteration(nil, 0) != 0 {}
            usleep(2000)
        }
        return box.value!
    }
}

private final class AgentsBlockingBox<T: Sendable>: @unchecked Sendable {
    var value: T?
}
