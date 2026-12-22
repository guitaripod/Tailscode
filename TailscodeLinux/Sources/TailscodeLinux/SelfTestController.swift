import CAdw
import CGtkShim
import Foundation
import TailscodeCore

extension SelfTest {
    /// What a controller finds in a window of real widgets: everything a pointer could press and nothing else,
    /// pressed the way a pointer would press it, with a way to each of them from every other. Then a button
    /// given to an action on the Controller page, against a scratch folder so the person's `controller.json`
    /// is never the file under test.
    static func checkController() throws -> Int {
        try checkControllerMap() + checkControllerWindow()
    }

    private static func checkControllerWindow() throws -> Int {
        guard gtk_init_check() != 0 else { return 0 }
        var claims = 0
        func expect(_ condition: Bool, _ words: String) throws {
            guard condition else { throw SelfTestFailure("controller: \(words)") }
            claims += 1
        }
        func pump(_ seconds: Double) {
            let end = Date().addingTimeInterval(seconds)
            while Date() < end {
                while g_main_context_iteration(nil, 0) != 0 {}
                usleep(4000)
            }
        }

        tailscode_pad_install(TailscodePadHooks(paint: { _, _ in }, hands: {}, front: {}))
        let pressed = Told()
        let room = PadSelfTestRoom(told: pressed)
        defer { gtk_window_destroy(ptr(room.window)) }
        gtk_window_present(ptr(room.window))
        pump(0.5)

        var sight = PadSight(of: room.window)
        func finds(_ widget: UnsafeMutablePointer<GtkWidget>) -> PadThing? { sight.things.first { $0.widget == widget } }
        for (name, widget) in room.pressable { try expect(finds(widget) != nil, "\(name) can be pressed and is not found") }
        for (name, widget) in room.dead { try expect(finds(widget) == nil, "\(name) cannot be pressed and is found") }
        try expect(finds(room.below) == nil, "a button scrolled out of sight is found")

        let fold = sight.index(finds(room.fold)?.name).map { sight.look.spots[$0].frame }
        try expect((fold?.height ?? 999) < 60, "the ring goes round all an open fold holds: \(String(describing: fold))")

        let space = PadSpace(spots: sight.look.spots, areas: sight.look.areas)
        for start in sight.things.indices {
            var seen: Set<Int> = [start], next = [start]
            while let here = next.popLast() {
                for way in PadDirection.allCases {
                    guard case .spot(let there) = space.step(way, from: here), seen.insert(there).inserted else { continue }
                    next.append(there)
                }
            }
            try expect(seen.count == sight.things.count, "from \(start) the ring reaches \(seen.count) of \(sight.things.count)")
        }

        func press(_ widget: UnsafeMutablePointer<GtkWidget>) -> Bool {
            guard let thing = finds(widget) else { return false }
            return tailscode_pad_press(thing.widget, thing.deed, thing.link) != 0
        }
        try expect(press(room.plain) && pressed.words == ["plain"], "a button hears one press: \(pressed.words)")
        try expect(press(room.card) && pressed.words == ["plain", "card"], "a card that listens for clicks hears one: \(pressed.words)")
        try expect(press(room.row) && pressed.words.last == "row", "a row of a list that listens is chosen: \(pressed.words)")
        try expect(finds(room.card)?.hasMenu == true && tailscode_pad_menu(room.card) != 0 && pressed.words.last == "menu", "its menu opens")
        try expect(press(room.flip) && gtk_switch_get_active(op(room.flip)) != 0, "a switch goes over")
        try expect(press(room.fold) && gtk_expander_get_expanded(op(room.fold)) == 0, "a fold closes")

        let was = gtk_range_get_value(ptr(room.slider))
        try expect(tailscode_pad_turn(room.slider, 1) != 0 && gtk_range_get_value(ptr(room.slider)) > was, "a slider goes up a step")
        gtk_range_set_value(ptr(room.slider), 10)
        try expect(tailscode_pad_turn(room.slider, 1) == 0, "a slider at its end says so")

        try expect(press(room.box), "a box takes the keyboard")
        let writing = tailscode_pad_writing(room.window)
        try expect(writing == room.box, "the box is being written in")
        gtk_editable_set_text(op(room.box), "two words")
        gtk_editable_set_position(op(room.box), -1)
        tailscode_pad_erase_word(room.box)
        try expect(String(cString: gtk_editable_get_text(op(room.box))) == "two ", "a word at a time is rubbed out")

        try expect(press(room.opener), "a menu button is pressed")
        pump(0.3)
        let menu = tailscode_pad_menu_over(room.window)
        try expect(menu != nil, "its menu stands over the window")
        if let menu {
            let over = PadSight(of: menu)
            try expect(over.things.contains { $0.widget == room.inMenu }, "what is in the menu can be pressed")
            gtk_popover_popdown(ptr(menu))
            pump(0.3)
        }
        try expect(tailscode_pad_menu_over(room.window) == nil, "nothing is over the window once it is closed")

        sight = PadSight(of: room.window)
        guard let scroller = sight.scroller(of: finds(room.high)?.name) else { throw SelfTestFailure("controller: the page scrolls") }
        let page = PadPage(scroller, true)
        page.at = page.most
        pump(0.2)
        sight = PadSight(of: room.window)
        try expect(finds(room.below) != nil && finds(room.high) == nil, "what has been scrolled to is found and what has gone is not")
        return claims
    }

    private static func checkControllerMap() throws -> Int {
        var claims = 0
        func expect(_ condition: Bool, _ words: String) throws {
            guard condition else { throw SelfTestFailure("controller: \(words)") }
            claims += 1
        }
        let scratch = FileManager.default.temporaryDirectory
            .appendingPathComponent("tailscode-controller-\(UUID().uuidString)", isDirectory: true)
        let before = ShortcutSet.configDirectoryOverride
        ShortcutSet.configDirectoryOverride = scratch
        defer {
            ShortcutSet.configDirectoryOverride = before
            try? FileManager.default.removeItem(at: scratch)
        }
        let id = "chat.new", share = PadPress(.share), y = PadPress(.y)
        try expect(PadMapFile.load().action(for: y, in: .list) == .newChat, "Y starts a new chat before anything is changed")
        guard case .taken(_, let from, let changes) = PadMapEditor.offer(share, to: id, in: PadMapFile.load()) else {
            throw SelfTestFailure("controller: the share button is named as somebody else's")
        }
        try expect(!from.isEmpty, "who loses the button is named")
        try PadMapFile.write(changes)
        let map = PadMapFile.load()
        try expect(map.action(for: share, in: .list) == .newChat, "the button given on the page is the action's at the next start")
        try expect(map.action(for: y, in: .list) == .newChat, "and the action keeps the one it had")
        guard case .refused = PadMapEditor.offer(PadPress(.up), to: id, in: map) else {
            throw SelfTestFailure("controller: the cross cannot be given away")
        }
        try PadMapFile.write(Dictionary(uniqueKeysWithValues: changes.keys.map { ($0, PadMapFile.Change.restoreDefault) }))
        try expect(PadMapFile.load().action(for: share, in: .list) != .newChat, "putting it back gives the button back")
        let garbage = Data("{ nope".utf8)
        try garbage.write(to: PadMapFile.url)
        try expect((try? PadMapFile.write(changes)) == nil, "a file that is not JSON refuses the change")
        try expect(try Data(contentsOf: PadMapFile.url) == garbage, "and is left exactly as it was")
        return claims
    }
}

/// What was pressed, as the widgets heard it.
private final class Told: @unchecked Sendable {
    private(set) var words: [String] = []
    func hear(_ word: String) { words.append(word) }
}

/// A window with one of everything there is to press, and of everything that only looks so.
private struct PadSelfTestRoom {
    let window: UnsafeMutablePointer<GtkWidget>
    let plain, card, row, flip, slider, box, fold, opener, inMenu, high, below: UnsafeMutablePointer<GtkWidget>
    let pressable: [(String, UnsafeMutablePointer<GtkWidget>)]
    let dead: [(String, UnsafeMutablePointer<GtkWidget>)]

    init(told: Told) {
        window = gtk_window_new()!
        gtk_window_set_default_size(ptr(window), 700, 560)
        let page = Gtk.box(GTK_ORIENTATION_VERTICAL, spacing: 8)
        func line() -> UnsafeMutablePointer<GtkWidget> {
            let line = Gtk.box(GTK_ORIENTATION_HORIZONTAL, spacing: 8)
            gtk_box_append(ptr(page), line)
            return line
        }

        let first = line()
        plain = Gtk.button("Plain") { told.hear("plain") }
        let grey = Gtk.button("Grey") { told.hear("grey") }
        gtk_widget_set_sensitive(grey, 0)
        let faded = Gtk.button("Faded") { told.hear("faded") }
        gtk_widget_set_opacity(faded, 0)
        let hidden = Gtk.button("Hidden") { told.hear("hidden") }
        gtk_widget_set_visible(hidden, 0)
        for each in [plain, grey, faded, hidden] { gtk_box_append(ptr(first), each) }

        let second = line()
        card = Gtk.label("A card", selectable: false)
        Gtk.onRelease(card) { told.hear("card") }
        Gtk.onRightClick(card) { _, _ in told.hear("menu") }
        let words = Gtk.label("Only words", selectable: false)
        flip = gtk_switch_new()!
        slider = gtk_scale_new_with_range(GTK_ORIENTATION_HORIZONTAL, 0, 10, 1)!
        gtk_widget_set_size_request(slider, 160, -1)
        for each in [card, words, flip, slider] { gtk_box_append(ptr(second), each) }

        let third = line()
        let entry = gtk_entry_new()!
        box = UnsafeMutablePointer<GtkWidget>(gtk_editable_get_delegate(op(entry))!)
        opener = gtk_menu_button_new()!
        let menu = gtk_popover_new()!
        inMenu = Gtk.button("In the menu") { told.hear("in menu") }
        gtk_popover_set_child(ptr(menu), inMenu)
        gtk_menu_button_set_popover(op(opener), menu)
        for each in [entry, opener] { gtk_box_append(ptr(third), each) }

        fold = gtk_expander_new("Folds open")!
        let long = Gtk.label("One\nTwo\nThree\nFour", selectable: false)
        gtk_expander_set_child(op(fold), long)
        gtk_expander_set_expanded(op(fold), 1)
        gtk_box_append(ptr(page), fold)

        let list = gtk_list_box_new()!
        Gtk.connect(UnsafeMutableRawPointer(list), "selected-rows-changed") { told.hear("row") }
        gtk_list_box_append(op(list), Gtk.label("A row", selectable: false))
        row = ptr(gtk_list_box_get_row_at_index(op(list), 0)!)
        let mute = gtk_list_box_new()!
        gtk_list_box_append(op(mute), Gtk.label("A row nobody listens to", selectable: false))
        gtk_list_box_set_selection_mode(op(mute), GTK_SELECTION_NONE)
        let silent: UnsafeMutablePointer<GtkWidget> = ptr(gtk_list_box_get_row_at_index(op(mute), 0)!)
        for each in [list, mute] { gtk_box_append(ptr(page), each) }

        let scroller = gtk_scrolled_window_new()!
        gtk_widget_set_vexpand(scroller, 1)
        let column = Gtk.box(GTK_ORIENTATION_VERTICAL, spacing: 0)
        high = Gtk.button("High") { told.hear("high") }
        let gap = Gtk.box(GTK_ORIENTATION_VERTICAL, spacing: 0)
        gtk_widget_set_size_request(gap, 10, 1400)
        below = Gtk.button("Below") { told.hear("below") }
        for each in [high, gap, below] { gtk_box_append(ptr(column), each) }
        gtk_scrolled_window_set_child(op(scroller), column)
        gtk_box_append(ptr(page), scroller)

        let overlay = gtk_overlay_new()!
        gtk_overlay_set_child(op(overlay), page)
        gtk_window_set_child(ptr(window), overlay)
        pressable = [
            ("a button", plain), ("a card", card), ("a row", row), ("a switch", flip), ("a slider", slider), ("a box", box), ("a fold", fold),
            ("a menu button", opener), ("a button on a page", high),
        ]
        dead = [("a grey button", grey), ("a faded button", faded), ("a hidden button", hidden), ("a label", words), ("a deaf row", silent)]
    }
}
