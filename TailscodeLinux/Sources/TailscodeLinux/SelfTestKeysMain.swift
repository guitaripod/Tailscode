import CAdw
import CGtkShim
import CodingAgentKit
import Foundation
import TailscodeCore

extension SelfTest {
    /// The main window over a conversation that waits for an approval: letters, keys on controls, the
    /// card after a first key, the sheet and the command line, each through the window's own
    /// listeners.
    static func checkKeysInTheMainWindow(_ expect: (Bool, String) throws -> Void) throws {
        let host = MainWindow()
        let known = mainWindow
        mainWindow = host
        let tile = TileHost(host: host)
        host.installTiling(tile)
        let window = gtk_window_new()!
        gtk_window_set_default_size(ptr(window), 1000, 720)
        let root = gtk_overlay_new()!
        gtk_overlay_set_child(op(root), tile.container)
        gtk_window_set_child(ptr(window), root)
        host.window = window
        host.installKeymap(on: window)
        host.installKeyLayer(in: root)
        gtk_window_present(ptr(window))
        defer {
            Seatbelts.shared.onDecision = nil
            host.window = nil
            gtk_window_destroy(ptr(window))
            mainWindow = known
        }
        for pane in tile.orderedPanes { pane.kindOverride = .chat }
        _ = brainPump(4, until: { Int32(tile.canvas.size.width) == 1000 })
        guard let pane = tile.orderedPanes.first else { throw SelfTestFailure("keys: no pane") }
        pane.detachStreamForScript()
        try waitForApproval(in: pane, expect)
        let hand = KeyHand(on: window)

        try checkLettersInTheMainWindow(host, pane, hand, expect)
        try checkTheCard(host, hand, expect)
        try checkTheSheet(host, pane, hand, expect)
        try checkTheCommandLine(host, pane, hand, expect)
        try checkKeysOnControls(host, pane, hand, expect)
        try checkKeysOfDialogs(expect)
        try checkTheStudio(host, hand, in: root, over: tile.container, expect)
        try checkPanesWithoutAChat(pane, hand, in: root, expect)
        try checkAPageIsTypedInto(host, pane, hand, expect)
    }

    private static func waitForApproval(in pane: ChatPane, _ expect: (Bool, String) throws -> Void) throws {
        var state = ConversationState(
            messages: NeuralDemo.conversation(), status: .running, connection: .live, hasLoadedTranscript: true)
        state.pendingPermissions = [
            PermissionRequest(id: "keys", sessionID: "keys", title: "rm -rf build", toolName: "Bash")
        ]
        pane.apply(state: state, rows: pane.rowBuilder.rows(state: state))
        try expect(
            brainPump(10, until: { gtk_widget_get_first_child(pane.pendingBox) != nil }), "an approval waits in the pane")
        _ = brainPump(0.4)
    }

    private static func checkLettersInTheMainWindow(
        _ host: MainWindow, _ pane: ChatPane, _ hand: KeyHand, _ expect: (Bool, String) throws -> Void
    ) throws {
        let editor = pane.editor
        pane.focusComposer()
        try expect(brainPump(1, until: { editor.hasKeyboard && editor.vim.mode == .insert }), "the box takes the keyboard")
        try expect(
            brainPump(1, until: { gtk_widget_has_css_class(pane.pendingBox, "keys-away") != 0 }),
            "the letters on an approval turn faint while they would only be typed")
        hand.press("as")
        try expect(editor.text == "as", "and are typed: \(editor.text)")
        try checkAWordBeingSettled(editor, hand, expect)
        hand.press("<Esc>ddx<Esc>")
        try expect(!editor.hasKeyboard && editor.text.isEmpty, "Esc gives the keys to the app: \(editor.text)")
        try expect(
            brainPump(1, until: { gtk_widget_has_css_class(pane.pendingBox, "keys-away") == 0 }),
            "where the approval's letters are plain again")
        hand.press("s")
        try expect(KeyLayer.shared.isHinting, "s puts letters up over the conversation")
        let up = KeyLayer.shared.readout
        try expect(up.count > 12, "on everything in it: \(up.count)")
        for (id, words) in [("approve.once", "Allow once"), ("approve.always", "Always"), ("approve.deny", "Deny")] {
            let written = host.shortcuts.effective[id]?.first ?? ""
            let own = up.filter { $0.label == written }.map(\.words)
            try expect(
                own.count == 1 && own[0].contains(Localized.text(words)),
                "“\(words)” is chosen by the letter written on it, \(written): \(own)")
            try expect(
                up.filter { $0.label.contains(written) }.count == 1,
                "and that letter is in no other label: \(up.filter { $0.label.contains(written) })")
        }
        hand.press("<Esc>")
        let finding = KeyAudit.look(at: hand.window)
        try expect(finding.misses.isEmpty && finding.answering > 12, "and nothing is missed: \(finding.misses)")
        hand.press("i")
        try expect(brainPump(1, until: { editor.hasKeyboard }), "i writes again")
        hand.press("<Esc><Esc>")
        try expect(!editor.hasKeyboard, "and Esc twice leaves a box vim still has something to undo in")
    }

    /// A first key that is followed at once never shows the card; one that is not brings it up, and
    /// Escape takes it away with nothing done.
    private static func checkTheCard(
        _ host: MainWindow, _ hand: KeyHand, _ expect: (Bool, String) throws -> Void
    ) throws {
        let caps = Preferences.showsKeys
        hand.press("gk")
        _ = brainPump(0.5)
        try expect(
            !host.keyCard.isUp && Preferences.showsKeys != caps,
            "g k pressed in one go shows no card: up=\(host.keyCard.isUp) caps \(caps) to \(Preferences.showsKeys), on \(focused(hand)), pending \(host.pendingChords.count)")
        hand.press("gk")
        hand.press("g")
        try expect(!host.keyCard.isUp && host.pendingChords.count == 1, "a first key alone waits")
        try expect(brainPump(1, until: { host.keyCard.isUp }), "and then says what can follow")
        let card = Gtk.bounds(of: host.keyCard.widget, in: hand.window)
        _ = brainPump(0.1)
        try expect(
            card.map { $0.x >= 0 && $0.x + $0.width <= Double(gtk_widget_get_width(hand.window)) } == true,
            "inside the window: \(String(describing: card))")
        hand.press("<Esc>")
        try expect(
            brainPump(1, until: { !host.keyCard.isUp }) && host.pendingChords.isEmpty && Preferences.showsKeys == caps,
            "Esc takes it away with nothing done")
    }

    private static func checkTheSheet(
        _ host: MainWindow, _ pane: ChatPane, _ hand: KeyHand, _ expect: (Bool, String) throws -> Void
    ) throws {
        func value(_ name: String) -> String? {
            host.keySheet.reading.split(separator: " ").first { $0.hasPrefix(name + "=") }.map { String($0.dropFirst(name.count + 1)) }
        }
        hand.press("?")
        try expect(host.keySheet.isUp && Gtk.focusTakesText(hand.window), "? opens the sheet with its search ready")
        let all = value("rows")?.split(separator: "+").compactMap { Int($0) }.reduce(0, +) ?? 0
        try expect(all > 70, "with every key the app has: \(host.keySheet.reading)")
        _ = brainPump(0.2)
        let sheet = Gtk.bounds(of: host.keySheet.widget, in: hand.window)
        try expect(
            sheet.map {
                $0.x >= 0 && $0.y >= 0 && $0.x + $0.width <= Double(gtk_widget_get_width(hand.window))
                    && $0.y + $0.height <= Double(gtk_widget_get_height(hand.window))
            } == true, "inside the window: \(String(describing: sheet))")
        hand.press("keys on")
        try expect(value("chosen") == "hints.caps", "words find a key by what it does: \(host.keySheet.reading)")
        let caps = Preferences.showsKeys
        hand.press("<CR>")
        try expect(!host.keySheet.isUp && Preferences.showsKeys != caps, "and Enter does it")
        KeyLayer.shared.showCaps(caps)
        hand.press("?<Tab>")
        try expect(hand.focus.map(Tip.typeName) == "GtkSwitch", "Tab goes from the search to the switch at the foot")
        hand.press("<Tab>")
        try expect(hand.focus.map(Tip.typeName) == "GtkButton", "then to changing the keys")
        hand.press("<Tab>")
        try expect(Gtk.focusTakesText(hand.window), "and round to the search")
        hand.press("<S-Tab>")
        try expect(hand.focus.map(Tip.typeName) == "GtkButton", "or the other way")
        hand.press("<Down>")
        try expect(Gtk.focusTakesText(hand.window) && value("chosen") != nil, "an arrow goes back to choosing: \(host.keySheet.reading)")
        hand.press("<Esc>")
        try expect(!host.keySheet.isUp && !pane.editor.hasKeyboard, "Esc closes it and the keyboard is where it was")
    }

    /// While an input method has a word that is not settled, Return, Escape and Space are how it is settled, and
    /// neither send the message nor leave the box.
    private static func checkAWordBeingSettled(
        _ editor: PromptEditor, _ hand: KeyHand, _ expect: (Bool, String) throws -> Void
    ) throws {
        guard let box = hand.focus else { throw SelfTestFailure("keys: nothing has the keyboard") }
        hand.press("<Left><Right>")
        tailscode_key_compose(box, "か")
        hand.press("<CR><Esc>")
        try expect(
            editor.text == "as\n" && editor.vim.mode == .insert && editor.hasKeyboard,
            "a word being settled keeps Return and Escape: \(editor.text.debugDescription) \(editor.vim.mode)")
        tailscode_key_compose(box, "")
        hand.press("<BS>")
        editor.setText("as")
    }

    /// `:` finds the app's own actions by name, and an approval only while one waits.
    private static func checkTheCommandLine(
        _ host: MainWindow, _ pane: ChatPane, _ hand: KeyHand, _ expect: (Bool, String) throws -> Void
    ) throws {
        guard let menu = pane.commandMenu else { throw SelfTestFailure("keys: no command menu") }
        func offers(_ id: String) -> Bool { menu.reading.hasSuffix("chosen=\(id)") }
        hand.press(":")
        try expect(brainPump(1, until: { menu.isUp }) && Gtk.focusTakesText(hand.window), ": opens the command line")
        hand.press("keys on")
        try expect(offers("hints.caps"), "which finds anything the app does: \(menu.reading)")
        hand.press("<Esc>")
        try expect(brainPump(1, until: { !menu.isUp }), "Esc closes it")
        hand.press(":allow once")
        try expect(offers("approve.once"), "an approval that waits can be given by name: \(menu.reading)")
        hand.press("<Esc>")
        _ = brainPump(1, until: { !menu.isUp })
        guard var state = pane.lastState else { throw SelfTestFailure("keys: the pane kept no state") }
        state.pendingPermissions = []
        pane.apply(state: state, rows: pane.lastFullRows)
        _ = brainPump(0.3)
        hand.press(":allow once")
        try expect(menu.isUp && !offers("approve.once"), "and is not on offer when none does: \(menu.reading)")
        hand.press("<Esc>")
        _ = brainPump(1, until: { !menu.isUp })
    }

    /// The key a control wears is one that works from where the keyboard is, and stands beside the
    /// words around it and beside every other.
    private static func checkKeysOnControls(
        _ host: MainWindow, _ pane: ChatPane, _ hand: KeyHand, _ expect: (Bool, String) throws -> Void
    ) throws {
        KeyLayer.shared.showCaps(true)
        for (width, height) in [(1000, 720), (680, 520), (1400, 900)] {
            gtk_window_set_default_size(ptr(hand.window), Int32(width), Int32(height))
            _ = brainPump(2, until: { gtk_widget_get_width(hand.window) == Int32(width) })
            _ = brainPump(0.2)
            for writes in [false, true] {
                if writes { hand.press("i") } else if pane.editor.hasKeyboard { hand.press("<Esc><Esc>") }
                _ = brainPump(0.2)
                try expect(pane.editor.hasKeyboard == writes, "the keyboard is \(writes ? "in" : "out of") the box")
                let standing = KeyLayer.shared.standing(on: hand.window)
                try checkCapsStand(standing, writes: writes, at: "\(width)x\(height)", expect)
            }
            hand.press("<Esc><Esc>")
        }
        hand.press(":")
        try expect(brainPump(1, until: { pane.commandMenu?.isUp == true }), "a menu opens over them")
        try expect(KeyLayer.shared.worn(on: hand.window).isEmpty, "and nothing behind a menu wears a key")
        hand.press("<Esc>")
    }

    /// While words are written only the controls with a chord wear one, and the microphone, the third of
    /// them, stands only on a computer with something to hear through.
    private static func checkCapsStand(
        _ standing: [(worn: KeyLayer.Worn, spot: SplitRect, covered: Double)], writes: Bool, at size: String,
        _ expect: (Bool, String) throws -> Void
    ) throws {
        let place = "\(size) \(writes ? "while writing" : "from the pane")"
        try expect(standing.count >= (writes ? 2 : 3), "controls wear keys at \(place): \(standing.map(\.worn.id))")
        let over = standing.filter { $0.covered > 0.1 }.map { "\($0.worn.cap) \($0.worn.id) \(Int($0.covered * 100))%" }
        try expect(over.isEmpty, "none stands on words at \(size): \(over)")
        for (index, one) in standing.enumerated() {
            for other in standing.dropFirst(index + 1) {
                let across = min(one.spot.maxX, other.spot.maxX) - max(one.spot.x, other.spot.x)
                let down = min(one.spot.maxY, other.spot.maxY) - max(one.spot.y, other.spot.y)
                try expect(
                    across <= 0.5 || down <= 0.5, "\(one.worn.cap) and \(other.worn.cap) stand apart at \(size)")
            }
        }
        guard writes else { return }
        let bare = standing.map(\.worn).filter { $0.cap.count == 1 && $0.cap.first?.isLetter == true }
        try expect(bare.isEmpty, "while words are written no bare letter is promised: \(bare.map { "\($0.cap) \($0.id)" })")
    }
}
