import CAdw
import CGtkShim
import Foundation
import TailscodeCore

extension SelfTest {
    /// The Studio worked by keys alone, on boards put up by hand: in every state of its lanes all that can be pressed
    /// has letters, and every key a control wears is shown clear of the words around it. A picture opened over it does
    /// the same, though the window under both is written full. The machine it is pointed at does not exist.
    static func checkTheStudio(
        _ host: MainWindow, _ hand: KeyHand, in root: UnsafeMutablePointer<GtkWidget>,
        over content: UnsafeMutablePointer<GtkWidget>, _ expect: (Bool, String) throws -> Void
    ) throws {
        setenv("TAILSCODE_DEMO_FORGE_PORT", "9", 1)
        defer { unsetenv("TAILSCODE_DEMO_FORGE_PORT") }
        let page = pageFullOfWords()
        gtk_overlay_add_overlay(op(root), page)
        let sheet = StudioSheet(overlay: root, content: content, window: hand.window, titlebar: { 46 })
        host.studioSheet = sheet
        KeyLayer.shared.showCaps(true)
        gtk_window_set_default_size(ptr(hand.window), 1180, 820)
        defer {
            ForgeRunner.shared.stopDemonstrating()
            MediaViewer.current?.sheetLayer.closeNow()
            sheet.retire()
            host.studioSheet = nil
            gtk_overlay_remove_overlay(op(root), page)
        }
        sheet.show(.video)
        try expect(brainPump(3, until: { sheet.state == .open }), "the Studio opens")
        guard let clips = sheet.forge else { throw SelfTestFailure("keys: the Studio has no clips' lane") }
        for state in ["unset", "history", "rewrite", "running", "failed", "done"] {
            clips.demonstrate(state)
            _ = brainPump(0.5)
            try checkKeysStand(on: hand.window, "the clips' lane, \(state)", least: 4, expect)
        }
        let kept = standingKeys(on: hand.window)
        try expect(
            kept.contains("⌃S") || kept.contains("^S"), "a finished clip is saved by the key its button wears: \(kept)")
        openAPicture()
        try expect(brainPump(3, until: { MediaViewer.current?.sheetLayer.state == .open }), "a picture opens over the Studio")
        _ = brainPump(0.3)
        try checkKeysStand(on: hand.window, "a picture over the Studio", least: 6, expect)
        hand.press("<Esc>")
        try expect(
            brainPump(3, until: { MediaViewer.current == nil }) && sheet.state == .open, "Esc closes the picture and leaves the Studio")
        hand.press("<Esc>")
        try expect(brainPump(3, until: { sheet.state == .closed }), "and then the Studio")
    }

    /// A pane that holds no chat is typed into like one: the key that writes leads to the words of a Studio and to
    /// whatever a page, a film or a preview asks for, and is the one they wear. Escape leads out again, and
    /// closes a preview.
    static func checkPanesWithoutAChat(
        _ pane: ChatPane, _ hand: KeyHand, in root: UnsafeMutablePointer<GtkWidget>,
        _ expect: (Bool, String) throws -> Void
    ) throws {
        defer { pane.leaveSlots() }
        func write() -> [String] { KeyLayer.shared.worn(on: hand.window).filter { $0.id == "composer.write" }.map(\.cap) }
        let slots: [(name: String, fill: () -> Void, out: String)] = [
            ("a Studio", { pane.showDraw(ImageGenEndpoint(host: "127.0.0.1", port: 9)) }, "<Esc>"),
            ("a page", { pane.showWeb(nil) }, "<Esc>"), ("a film", { pane.showVideo(nil) }, "<Esc>"),
            ("a preview", { pane.showPreview(nil, runs: false) }, "<Tab><Tab>"),
        ]
        for slot in slots {
            slot.fill()
            if pane.video != nil { try checkABoardHearsOnlyItsOwn(pane, hand, in: root, expect) }
            try expect(
                brainPump(2, until: { Gtk.focusTakesText(hand.window) }), "\(slot.name) opens with its words ready: \(focused(hand))")
            let words = hand.focus
            hand.press(slot.out)
            try expect(
                brainPump(1, until: { !Gtk.focusTakesText(hand.window) && write() == ["i"] }),
                "\(slot.out) leaves them, and \(slot.name) says how to come back: \(write()) \(focused(hand))")
            if pane.draw != nil, let next = KeyChord.canonical(keyval: 0x5D, state: KeyChord.controlMask) {
                try expect(pane.handleDrawChord(next), "a Studio's own keys go on working once its words are left")
            }
            hand.press("i")
            try expect(brainPump(1, until: { hand.isOn(words) }), "which i does in \(slot.name): \(focused(hand))")
        }
        hand.press("<Esc>")
        try expect(brainPump(1, until: { pane.preview == nil }), "Escape closes a preview")
        try checkWhatWasAskedForLetsTheKeyboardGo(pane, hand, write, expect)
        hand.press("i")
        try expect(brainPump(1, until: { pane.composerHasFocus() }), "and i writes to the chat again: \(focused(hand))")
    }

    /// What was asked for in a pane is given and starts, and the next key is a command again. A film that will not
    /// open asks once more, and the key that writes leads back to what was typed.
    private static func checkWhatWasAskedForLetsTheKeyboardGo(
        _ pane: ChatPane, _ hand: KeyHand, _ write: () -> [String], _ expect: (Bool, String) throws -> Void
    ) throws {
        pane.showPreview(nil, runs: false)
        try expect(brainPump(2, until: { Gtk.focusTakesText(hand.window) }), "a preview is typed into: \(focused(hand))")
        pane.preview?.point(at: PreviewTarget(host: "127.0.0.1", port: 9, project: "Nothing"))
        _ = brainPump(0.3)
        try expect(
            hand.isOn(pane.preview?.root) && write().isEmpty,
            "and once it starts the keyboard rests in its pane: \(write()) \(focused(hand))")
        pane.leaveSlots()
        guard tailscode_mpv_available() != 0 else { return }
        pane.showVideo(nil)
        pane.driveWatchQuery("/nowhere/film.mp4")
        hand.press("<CR>")
        _ = brainPump(0.3)
        try expect(
            pane.video?.isAsking == false && !Gtk.focusTakesText(hand.window),
            "so it does once a film is chosen: \(pane.videoSummary ?? "") \(focused(hand))")
        try expect(
            brainPump(20, until: { pane.video?.showsPrompt == true && write() == ["i"] }),
            "one that will not open says so: \(pane.videoSummary ?? "") \(write())")
        hand.press("i")
        try expect(brainPump(1, until: { pane.video?.isTypedIn == true }), "and i corrects it: \(focused(hand))")
        hand.press("<Esc>")
        pane.leaveSlots()
    }

    /// The board of a film pane reads keys over its own box alone. What is typed into any other field, the search
    /// over the chats above all, is that field's, and Enter there never starts a film.
    private static func checkABoardHearsOnlyItsOwn(
        _ pane: ChatPane, _ hand: KeyHand, in root: UnsafeMutablePointer<GtkWidget>,
        _ expect: (Bool, String) throws -> Void
    ) throws {
        guard let down = KeyChord.canonical(keyval: Keymap.down, state: 0), let film = pane.video else { return }
        let elsewhere = gtk_entry_new()!
        gtk_overlay_add_overlay(op(root), elsewhere)
        defer { gtk_overlay_remove_overlay(op(root), elsewhere) }
        try expect(brainPump(1, until: { film.isTypedIn }), "a film's board knows when its box is typed in")
        let words = film.hintShown
        try expect(pane.handleWatchChord(down, typing: true), "and reads the arrows over it")
        gtk_widget_grab_focus(elsewhere)
        try expect(
            brainPump(1, until: { !film.isTypedIn }) && !pane.handleWatchChord(down, typing: true),
            "but leaves what is typed elsewhere alone: \(focused(hand))")
        try expect(film.hintShown != words, "and says which of its keys are left: \(film.hintShown)")
        film.focusPrompt()
    }

    private static func pageFullOfWords() -> UnsafeMutablePointer<GtkWidget> {
        let page = Gtk.box(GTK_ORIENTATION_VERTICAL, spacing: 0)
        for _ in 0..<60 {
            gtk_box_append(
                ptr(page), Gtk.label(String(repeating: "under the sheet ", count: 16), css: "row-detail", wrap: false, selectable: false))
        }
        return page
    }

    private static func standingKeys(on window: UnsafeMutablePointer<GtkWidget>) -> [String] {
        KeyLayer.shared.standing(on: window).map(\.worn.cap)
    }

    private static func checkKeysStand(
        on window: UnsafeMutablePointer<GtkWidget>, _ place: String, least: Int,
        _ expect: (Bool, String) throws -> Void
    ) throws {
        let audit = KeyAudit.look(at: window)
        try expect(
            audit.answering >= least && audit.misses.isEmpty,
            "all of \(place) has letters: \(audit.misses) of \(audit.answering)")
        let worn = KeyLayer.shared.worn(on: window).map(\.cap)
        let standing = KeyLayer.shared.standing(on: window)
        try expect(
            standing.count == worn.count && worn.count >= least,
            "every key worn in \(place) is shown: \(standing.map(\.worn.cap)) of \(worn)")
        let over = standing.filter { $0.covered > 0.1 }.map { "\($0.worn.cap) \(Int($0.covered * 100))%" }
        try expect(over.isEmpty, "none stands on words in \(place): \(over)")
    }

    private static func openAPicture() {
        let png = Data(
            base64Encoded:
                "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNkYPhfDwAChwGA60e6kgAAAABJRU5ErkJggg==")!
        func page(_ key: String) -> MediaViewer.Item {
            MediaViewer.Item(
                key: key, name: "\(key).png", facts: { nil }, tooltip: { nil }, texture: { 0 }, dimensions: { (1600, 1000) },
                original: { png }, fetch: {}, release: {}, actions: { [] })
        }
        MediaViewer.present(items: [page("a"), page("b"), page("c")], startKey: "b", notice: { _ in })
    }
}
