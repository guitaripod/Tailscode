import CAdw
import CGtkShim
import CodingAgentKit
import Foundation
import TailscodeCore

/// What the Colosseum's checks share: a counted claim, a pump of the main loop, and the door over a
/// small window with a field and an orb in it, so what the world stands over, where the keyboard goes
/// and every press can be seen and counted.
final class ColosseumCheck: @unchecked Sendable {
    typealias Widget = UnsafeMutablePointer<GtkWidget>

    var claims = 0
    let source: ScriptedAgentsSource
    let log = AgentsHookLog()
    let window: Widget = gtk_window_new()!
    let root: Widget = gtk_overlay_new()!
    let content = Gtk.box(GTK_ORIENTATION_VERTICAL, spacing: 0)
    let field: Widget = gtk_entry_new()!
    let other: Widget = gtk_entry_new()!
    let orb = Gtk.button("o", css: []) {}
    private(set) var door: ColosseumDoor!
    private(set) var said: [String] = []
    private(set) var returns = 0

    /// Over a scripted board, or over `other` when that is what is to be looked into.
    init(now: Date = Date(), instead other: (any AgentsSource)? = nil) {
        source = ScriptedAgentsSource(now: now)
        for widget in [field, self.other, orb] { gtk_box_append(ptr(content), widget) }
        gtk_overlay_set_child(op(root), content)
        gtk_window_set_child(ptr(window), root)
        gtk_window_set_default_size(ptr(window), 1200, 800)
        gtk_window_present(ptr(window))
        let source: any AgentsSource = other ?? source
        door = ColosseumDoor(
            desk: ColosseumDoor.Desk(
                window: window, root: root, content: content, hooks: log.hooks, source: { source }, orb: { [orb] in orb }, onBoard: {},
                onBack: { [weak self] in self?.returns += 1 }, say: { [weak self] in self?.said.append($0) }))
        Self.pump(0.3)
    }

    func close() {
        door.closeNow()
        gtk_window_destroy(ptr(window))
        Self.pump(0.2)
    }

    func expect(_ condition: Bool, _ label: String) throws {
        guard condition else { throw SelfTestFailure("colosseum: \(label) [\(door.reading)]") }
        claims += 1
    }

    static func pump(_ seconds: Double) {
        let end = Date().addingTimeInterval(seconds)
        while Date() < end {
            while g_main_context_iteration(nil, 0) != 0 {}
            usleep(4000)
        }
    }

    func pump(_ seconds: Double) { Self.pump(seconds) }

    @discardableResult
    func wait(_ seconds: Double = 8, for done: () -> Bool) -> Bool {
        let end = Date().addingTimeInterval(seconds)
        while !done(), Date() < end { pump(0.02) }
        return done()
    }

    /// Lets the world in and waits until it is all there is to see.
    @discardableResult
    func open(lookingAt key: String? = nil) throws -> ColosseumView {
        door.open(lookingAt: key)
        let isThere = wait(30) { door.view.map { $0.glass.standing == .open && !$0.buttons.controls.isEmpty } ?? false }
        guard isThere, let view = door.view else { throw SelfTestFailure("colosseum: it never opened [\(door.reading)]") }
        return view
    }

    func leave() throws {
        door.leave()
        guard wait(4, for: { door.view == nil }) else { throw SelfTestFailure("colosseum: it never left [\(door.reading)]") }
        pump(0.05)
    }

    func text(_ label: Widget) -> String { gtk_label_get_text(op(label)).map { String(cString: $0) } ?? "" }

    /// The clear buttons that lie over the world, each with what a screen reader calls it.
    func isNamed(_ control: ColosseumControl, in view: ColosseumView) -> Bool {
        var child = gtk_widget_get_first_child(view.buttons.widget)
        while let current = child {
            if gtk_widget_has_css_class(current, "colosseum-control") != 0, tailscode_accessible_has_label(current, control.label) != 0 { return true }
            child = gtk_widget_get_next_sibling(current)
        }
        return false
    }
}

extension SelfTest {
    /// The Colosseum in a real window, drawn for real: the way in and out and what rests meanwhile, a
    /// command approved by holding and refused by a press, the closer look, a window of its own, the
    /// screen kept awake, its settings, and the person's own model for words.
    static func checkColosseum() throws -> Int {
        guard Gtk.hasDisplay else { return 0 }
        MatrixTheme.install()
        let style = Preferences.colosseumStyle, hadWindow = Preferences.colosseumHasWindow
        Preferences.setColosseumStyle(nil)
        Preferences.setColosseumHasWindow(false)
        Preferences.forgetColosseumWindowSize()
        defer {
            Preferences.setColosseumStyle(style)
            Preferences.setColosseumHasWindow(hadWindow)
            Preferences.forgetColosseumWindowSize()
        }
        let check = ColosseumCheck()
        defer { check.close() }
        try checkColosseumDoor(check)
        try checkColosseumAnswers(check)
        try checkColosseumKeys(check)
        try checkColosseumLook(check)
        try checkColosseumCommands(check)
        try checkColosseumWindow(check)
        try checkColosseumAwake(check)
        try checkColosseumSettings(check)
        try checkPlainWords(check)
        try checkPlainWordsScout(check)
        return check.claims + (try checkColosseumTower())
    }

    /// In and out: the source is held open for exactly as long as somebody looks, what it stands over
    /// is laid out for nobody meanwhile and has the keyboard back after, and a change of mind on the
    /// way turns it round.
    static func checkColosseumDoor(_ check: ColosseumCheck) throws {
        let source = check.source, door = check.door!
        try check.expect(source.opens == 0 && !door.isUp && door.view == nil, "nothing is held before anybody asks")
        gtk_widget_grab_focus(check.field)
        let first = try check.open()
        check.wait(2) { gtk_widget_get_visible(check.content) == 0 }
        try check.expect(source.opens == 1 && door.isUp && door.window == nil, "it opens its source once and stands over the window")
        try check.expect(
            gtk_widget_get_visible(check.content) == 0 && gtk_widget_get_opacity(check.orb) == 0,
            "what it stands over rests, and the orb is the globe's until it comes home")
        var width: Int32 = 0, height: Int32 = 0
        gtk_widget_get_size_request(check.root, &width, &height)
        try check.expect(width > 0 && height > 0, "the window keeps the smallest size its own content can bear: \(width)x\(height)")

        let wall = first.feed.news.wall, ask = AgentDemo.homelab + "/ask"
        let agents = first.buttons.agents.map(\.agent)
        try check.expect(Set(agents) == Set(wall.tiles.map(\.id)) && !agents.isEmpty, "every agent it watches has a place: \(agents)")
        let kinds = first.buttons.controls
        try check.expect(
            kinds.contains { $0.kind == .approve && $0.agent == ask } && kinds.contains { $0.kind == .deny && $0.agent == ask }
                && kinds.allSatisfy { $0.kind != .approve || $0.agent == ask },
            "the one that asks has Approve and Deny under it, and nobody else has")
        try check.expect(first.buttons.rect(of: .close) != nil && first.buttons.rect(of: .more) != nil, "the corner has More and Close")
        try check.expect(kinds.allSatisfy { check.isNamed($0, in: first) }, "every one of them is a button with a name")
        try check.expect(
            tailscode_accessible_has_label(first.widget, ["Colosseum", wall.headline, wall.watchLine].filter { !$0.isEmpty }.joined(separator: ", ")) != 0,
            "and the whole is named after what is going on: \(wall.headline)")
        _ = first.glass.takeSpent()
        check.pump(0.5)
        try check.expect(first.glass.isSoftware || first.glass.takeSpent().frames > 4, "it is drawn, frame after frame")

        gtk_window_set_default_size(ptr(check.window), 900, 640)
        check.wait(4) { first.glass.screen.width == 900 && first.buttons.controls.allSatisfy { $0.rect.maxX <= 900 } }
        try check.expect(
            first.glass.screen.width == 900 && first.buttons.controls.allSatisfy { $0.rect.maxX <= 900 && $0.rect.maxY <= first.glass.screen.height },
            "a smaller window has everything inside it")
        gtk_window_set_default_size(ptr(check.window), 1200, 800)
        check.wait(4) { first.glass.screen.width == 1200 }

        door.leave()
        check.pump(0.05)
        try check.expect(gtk_widget_get_visible(check.content) == 1 && !door.isUp, "what is under it is there again as it sets out")
        door.open()
        try check.expect(door.view === first && source.opens == 1, "asked for again on its way out, it turns round")
        check.wait(4) { door.isUp && first.glass.standing == .open && gtk_widget_get_visible(check.content) == 0 }
        try check.expect(gtk_widget_get_visible(check.content) == 0, "and is all there is once more")

        let before = check.returns
        try check.leave()
        check.wait(2) { source.closes == 1 }
        try check.expect(source.closes == 1 && check.returns == before + 1, "it lets go of its source once it has gone, and says so")
        try check.expect(gtk_widget_get_opacity(check.orb) == 1, "the orb is back")
        try check.expect(tailscode_focused_widget(check.window).map { gtk_widget_is_ancestor($0, check.field) != 0 || $0 == check.field } ?? false, "and so is the keyboard, where it was")
        gtk_widget_get_size_request(check.root, &width, &height)
        try check.expect(width == -1 && height == -1, "and the window's own smallest size")

        try check.open()
        door.giveWay()
        try check.expect(gtk_widget_get_visible(check.content) == 1 && door.isUp, "something asked for under it is laid out before it goes")
        gtk_widget_grab_focus(check.other)
        check.wait(4) { door.view == nil }
        try check.expect(
            door.view == nil && (tailscode_focused_widget(check.window).map { gtk_widget_is_ancestor($0, check.other) != 0 || $0 == check.other } ?? false),
            "and whoever took the keyboard meanwhile keeps it")

        try check.open()
        try check.expect(door.handleKey(0x41, KeyChord.controlMask | KeyChord.shiftMask) == true && !door.isUp, "Ctrl+Shift+A inside it leaves it")
        check.wait(4) { door.view == nil }
        try check.expect(door.handleKey(Keymap.escape, 0) == nil, "and once it has gone the keys are the window's own")
        try check.expect(door.say("x") == false, "as are its words")
    }

    /// A command is approved by holding, once however often it is pressed, refused by a press, and
    /// says what came of it on its own plate.
    static func checkColosseumAnswers(_ check: ColosseumCheck) throws {
        let source = check.source, ask = AgentDemo.homelab + "/ask"
        var view = try check.open()
        func control(_ kind: ColosseumControl.Kind) throws -> ColosseumControl {
            check.wait(3) { view.buttons.controls.contains { $0.kind == kind && $0.agent == ask } }
            guard let found = view.buttons.controls.first(where: { $0.kind == kind && $0.agent == ask }) else {
                throw SelfTestFailure("colosseum: the asking agent has no \(kind) [\(check.door.reading)]")
            }
            return found
        }
        let approve = try control(.approve)
        for _ in 0..<40 where view.buttons.focused?.kind != .approve { _ = view.handleKey(Keymap.tab, 0, in: check.window) }
        try check.expect(view.buttons.focused?.kind == .approve, "Tab walks to Approve")
        source.hold(true)
        _ = view.handleKey(Keymap.enter, 0, in: check.window)
        check.pump(0.25)
        view.handleRelease(Keymap.enter)
        try check.expect(source.approves.isEmpty && view.feed.news.answers[ask] == .hint, "let go of too soon it approves nothing and says to hold")
        _ = view.handleKey(Keymap.enter, 0, in: check.window)
        check.wait(3) { !source.approves.isEmpty }
        view.handleRelease(Keymap.enter)
        try check.expect(source.approves.count == 1 && source.approves[0] == (ask, true), "held, it approves: \(source.approves)")
        try check.expect(view.feed.news.answers[ask] == .sending(allow: true), "and says that it is on its way")
        view.press(approve)
        check.pump(0.2)
        try check.expect(source.approves.count == 1, "pressed again while it travels it still counts once")
        source.hold(false)
        check.wait(3) { view.feed.news.answers[ask] == .sent(allow: true) }
        try check.expect(view.feed.news.answers[ask] == .sent(allow: true), "and says so once it is there")
        try check.leave()

        view = try check.open()
        source.reply(approve: .failed("The server refused it"))
        view.press(try control(.deny))
        check.wait(3) { view.feed.news.answers[ask]?.isBusy == false }
        try check.expect(
            source.approves.count == 2 && source.approves[1] == (ask, false) && view.feed.news.answers[ask] == .failed("The server refused it"),
            "Deny is one press, and one that failed says why: \(String(describing: view.feed.news.answers[ask]))")
        try check.leave()

        view = try check.open()
        var stale = try control(.approve)
        stale.ask = "one that has given way"
        view.press(stale)
        check.pump(0.2)
        try check.expect(source.approves.count == 2, "a button for a request that has given way to another answers nothing")
        view.buttons.takeFocus(at: ask)
        for _ in 0..<40 where view.buttons.focused?.kind != .approve { _ = view.handleKey(Keymap.tab, 0, in: check.window) }
        _ = view.handleKey(Keymap.enter, 0, in: check.window)
        try check.expect(view.buttons.isHolding, "Approve is held again")
        try check.leave()
        check.pump(ColosseumWorld.holds + 0.3)
        try check.expect(source.approves.count == 2, "leaving lets go of it, and nothing is approved")

        view = try check.open()
        source.reply(approve: .needsChat)
        let opened = check.log.opened.count
        view.press(try control(.approve))
        check.wait(3) { check.log.opened.count > opened }
        try check.expect(check.log.opened.last?.0 == ask, "what has to be answered in the chat opens the chat")
        source.reply(approve: .sent)

        var style = Preferences.colosseumStyle
        style.approvals = .openChat
        Preferences.setColosseumStyle(style)
        check.door.restyle()
        let sent = source.approves.count, chats = check.log.opened.count
        view.press(approve)
        check.pump(0.2)
        try check.expect(source.approves.count == sent && check.log.opened.count == chats + 1, "and so does every command for whoever chose that")
        Preferences.setColosseumStyle(nil)
        check.door.restyle()
        if let chip = view.buttons.controls.first(where: { $0.kind == .chip && $0.agent == AgentDemo.studio + "/d" }) {
            view.press(chip)
            try check.expect(check.log.opened.last?.0 == chip.agent, "one of the recent endings opens its chat")
        }
        try check.leave()
    }

    /// A window of its own opens no larger than the desk, leaves the app's alone, and goes back.
    static func checkColosseumWindow(_ check: ColosseumCheck) throws {
        let room = ColosseumWindowSize.workArea(near: check.window), huge = ColosseumWindowSize.clamp((30_000, 30_000), near: check.window)
        try check.expect(huge.width <= max(room.width, 640) && huge.height <= max(room.height, 420), "no window outgrows the desk: \(huge)")
        let own = ColosseumWindowSize.initial(parent: check.window)
        try check.expect(own.width <= max(1200, 640) && own.height <= max(800, 420), "one of its own opens as large as the app's: \(own)")
        let door = check.door!
        Preferences.setColosseumHasWindow(true)
        let view = try check.open()
        try check.expect(door.window != nil && !door.isUp && gtk_widget_get_visible(check.content) == 1, "in a window of its own it leaves the app's alone")
        view.house.move()
        check.wait(30) { door.isUp && door.view?.glass.standing == .open }
        try check.expect(door.isUp && door.window == nil && !Preferences.colosseumHasWindow, "and moves over the app's when it is told to")
        try check.leave()
    }

    /// The screen is kept on while the world fills it, as the style asks, or for as long as somebody
    /// said so by hand.
    static func checkColosseumAwake(_ check: ColosseumCheck) throws {
        var held: [Bool] = [], isOnMains = true
        let awake = ColosseumAwake(hold: { held.append($0) }, readMains: { isOnMains })
        awake.isShown = true
        try check.expect(held.isEmpty, "a window keeps no screen awake")
        awake.isFullscreen = true
        try check.expect(held == [true], "a full screen does, on the mains")
        awake.toggle()
        try check.expect(held == [true, false], "until it is told not to")
        awake.toggle()
        awake.isShown = false
        try check.expect(held == [true, false, true, false], "and never while nobody can see it")
        isOnMains = false
        let onBattery = ColosseumAwake(hold: { held.append($0) }, readMains: { isOnMains })
        held = []
        onBattery.isShown = true
        onBattery.isFullscreen = true
        try check.expect(held.isEmpty, "on its battery it lets the screen sleep")
        onBattery.style = .always
        try check.expect(held == [true], "unless it was asked never to")
    }

    /// Settings has a row for everything there is to choose, and a choice is on an open world at once.
    static func checkColosseumSettings(_ check: ColosseumCheck) throws {
        let page = adw_preferences_page_new()!
        g_object_ref_sink(UnsafeMutableRawPointer(page))
        defer { g_object_unref(UnsafeMutableRawPointer(page)) }
        try check.expect(SettingsColosseum.add(to: page).count == ColosseumSetting.allCases.count, "every choice has its row")
        let shared = ColosseumDoor.shared
        ColosseumDoor.shared = check.door
        defer { ColosseumDoor.shared = shared }
        let view = try check.open()
        SettingsColosseum.choose(2, of: .fight)
        try check.expect(Preferences.colosseumStyle.fight == .still && view.style.fight == .still, "one that is made is kept, and shown at once")
        SettingsColosseum.choose(2, of: .room)
        try check.expect(Preferences.colosseumStyle.room == .board && view.style.room == .board, "and so is the scene")
        Preferences.setColosseumStyle(nil)
        try check.leave()
    }
}
