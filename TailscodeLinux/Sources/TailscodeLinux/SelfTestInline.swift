import AgentTestSupport
import CAdw
import CGtkShim
import CodingAgentKit
import CodingAgentKitApple
import Foundation
import TailscodeCore

extension SelfTest {
    /// A clip a reply named plays where its tile stands: the deck's one inline player opens it into
    /// the tile's stage, the transport under the picture moves in place, a tile rebuilt elsewhere
    /// takes the same player back rather than starting a second, and the full-size handoff carries
    /// the second it reached.
    ///
    /// A player needs a file and a real GL area, which no other check makes; the harness names one
    /// in `TAILSCODE_SELFTEST_CLIP`. Without it the check reports nothing and holds.
    static func checkInlineVideo() throws -> Int {
        guard gtk_init_check() != 0 else { return 0 }
        guard
            let path = ProcessInfo.processInfo.environment["TAILSCODE_SELFTEST_CLIP"],
            FileManager.default.fileExists(atPath: path), tailscode_mpv_available() != 0
        else { return 0 }
        var checks = 0
        func expect(_ condition: Bool, _ label: String) throws {
            guard condition else { throw SelfTestFailure("inline video: \(label)") }
            checks += 1
        }
        func pump(_ seconds: Double, until done: () -> Bool = { false }) -> Bool {
            let end = Date().addingTimeInterval(seconds)
            while Date() < end {
                while g_main_context_iteration(nil, 0) != 0 {}
                if done() { return true }
                usleep(4000)
            }
            return done()
        }
        func number(_ name: String) -> Double {
            guard let player = MediaDeck.shared.inlinePlayer else { return -1 }
            return tailscode_mpv_number(player, name)
        }
        func position() -> Double { number("time-pos") }
        func duration() -> Double { number("duration") }

        struct Face {
            let opener: UnsafeMutablePointer<GtkWidget>
            let stage: UnsafeMutablePointer<GtkWidget>
            let transport: UnsafeMutablePointer<GtkWidget>
            let controls: MediaDeck.LiveTransport
        }
        func face() -> Face {
            let button = Gtk.button("▶", css: ["flat"], onClick: {})
            let positionLabel = Gtk.label("0:00", selectable: false)
            let bar = gtk_scale_new_with_range(GTK_ORIENTATION_HORIZONTAL, 0, 1, 0.001)!
            let mute = Gtk.button("🔊", css: ["flat"], onClick: {})
            let stage = gtk_overlay_new()!
            gtk_widget_set_size_request(stage, 340, 191)
            let blank = Gtk.box(GTK_ORIENTATION_VERTICAL, spacing: 0)
            gtk_widget_set_size_request(blank, 340, 191)
            gtk_overlay_set_child(op(stage), blank)
            let mark = MediaPlayMark()
            gtk_widget_set_halign(mark.widget, GTK_ALIGN_CENTER)
            gtk_widget_set_valign(mark.widget, GTK_ALIGN_CENTER)
            gtk_overlay_add_overlay(op(stage), mark.widget)
            let opener = gtk_button_new()!
            Gtk.addClass(opener, "flat")
            gtk_button_set_child(ptr(opener), stage)
            let transport = Gtk.box(GTK_ORIENTATION_HORIZONTAL, spacing: 8)
            gtk_widget_set_visible(transport, 0)
            for widget in [button, positionLabel, bar, mute] {
                gtk_box_append(ptr(transport), widget)
            }
            return Face(
                opener: opener, stage: stage, transport: transport,
                controls: MediaDeck.LiveTransport(
                    transport: transport, opener: opener, mark: mark.widget, chip: nil,
                    button: button, position: positionLabel, bar: bar, mute: mute))
        }

        func firstButton(_ widget: UnsafeMutablePointer<GtkWidget>) -> UnsafeMutablePointer<GtkWidget>? {
            let instance = UnsafeMutableRawPointer(widget).assumingMemoryBound(to: GTypeInstance.self)
            if g_type_check_instance_is_a(instance, gtk_button_get_type()) != 0 { return widget }
            var child = gtk_widget_get_first_child(widget)
            while let next = child {
                if let found = firstButton(next) { return found }
                child = gtk_widget_get_next_sibling(next)
            }
            return nil
        }

        let window = gtk_window_new()!
        gtk_window_set_default_size(ptr(window), 560, 480)
        let content = Gtk.box(GTK_ORIENTATION_VERTICAL, spacing: 6)
        gtk_window_set_child(ptr(window), content)

        let tileKey = "selftest:tile"
        let context = TranscriptContext()
        context.playMedia = { reference, key in
            MediaDeck.shared.startInline(
                key: key, name: (path as NSString).lastPathComponent, source: path,
                duration: nil, playhead: key, owner: ObjectIdentifier(MediaDeck.shared))
        }
        context.openMedia = { _, _ in }
        let reference = FileReference(path: path, mime: "video/mp4", filename: (path as NSString).lastPathComponent)
        let tile = InlineVideoTile.make(
            MediaDeck.Ready(source: path, duration: nil, poster: nil),
            name: (path as NSString).lastPathComponent, reference: reference, key: tileKey,
            context: context)
        gtk_box_append(ptr(content), tile)
        let first = face()
        gtk_box_append(ptr(content), first.opener)
        gtk_box_append(ptr(content), first.transport)
        gtk_window_present(ptr(window))
        _ = pump(0.4)
        defer {
            MediaDeck.shared.stopInline()
            _ = pump(0.3)
            gtk_window_destroy(ptr(window))
            _ = pump(0.2)
        }

        guard let opener = firstButton(tile) else {
            throw SelfTestFailure("inline video: the tile has no press to make")
        }
        tailscode_emit_clicked(opener)
        try expect(
            MediaDeck.shared.inlineKey == tileKey,
            "a press on the tile gives the clip a player")
        try expect(
            pump(8.0) { number("time-pos") > 0.15 },
            "the tile's clip plays where it stands (position \(number("time-pos")))")
        MediaDeck.shared.stopInline()
        gtk_box_remove(ptr(content), tile)
        _ = pump(0.3)

        let key = "selftest:inline"
        MediaDeck.shared.attachInline(key, stage: first.stage, transport: first.controls)
        MediaDeck.shared.startInline(
            key: key, name: (path as NSString).lastPathComponent, source: path, duration: nil,
            playhead: "selftest:inline", owner: ObjectIdentifier(MediaDeck.shared))
        try expect(MediaDeck.shared.inlineKey == key, "a press gives the tile a player")
        try expect(
            gtk_widget_get_visible(first.transport) != 0,
            "the transport stands under the picture once it has a player")
        try expect(
            pump(8.0) { position() > 0.15 },
            "the clip plays where the tile stands (position \(position()))")

        let before = position()
        MediaDeck.shared.toggleInline()
        _ = pump(0.3)
        try expect(!MediaDeck.shared.inlineIsPlaying, "the transport pauses it")
        try expect(abs(position() - before) < 0.25, "a paused clip stands still")

        MediaDeck.shared.toggleInline()
        try expect(
            pump(2.0) { position() > before + 0.15 }, "and plays on from where it was")
        let length = duration()
        try expect(length > 0, "the clip says its length (\(length) s)")
        if length > 1 {
            MediaDeck.shared.seekInline(to: 0.5)
            _ = pump(1.0)
            try expect(
                abs(position() - length / 2) < max(0.5, length * 0.08),
                "a hand on the bar takes it half way (\(position()) of \(length))")
        }

        guard let live = MediaDeck.shared.inlinePlayer else {
            throw SelfTestFailure("inline video: the player went away before its sound was read")
        }
        let muted = tailscode_mpv_flag(live, "mute") != 0
        MediaDeck.shared.muteInline()
        _ = pump(0.4)
        try expect(
            (tailscode_mpv_flag(live, "mute") != 0) != muted,
            "the sound control flips the player")

        let at = MediaDeck.shared.handSheet()
        try expect(
            MediaDeck.shared.inlineKey == nil && at != nil && at! > 0,
            "opening full size hands the sheet the second it reached (\(at ?? -1))")

        MediaDeck.shared.startInline(
            key: key, name: (path as NSString).lastPathComponent, source: path, duration: nil,
            playhead: "selftest:inline", owner: ObjectIdentifier(MediaDeck.shared))
        _ = pump(1.0)
        let player = MediaDeck.shared.inlinePlayer
        let second = face()
        gtk_box_append(ptr(content), second.opener)
        gtk_box_append(ptr(content), second.transport)
        _ = pump(0.2)
        MediaDeck.shared.attachInline(key, stage: second.stage, transport: second.controls)
        try expect(
            MediaDeck.shared.inlinePlayer == player,
            "a rebuilt tile takes the same player back")
        let adopted = MediaDeck.shared.inlineArea(key)
        try expect(
            adopted != nil && gtk_widget_get_parent(adopted!) == second.stage,
            "and the render area moves into the new stage")
        MediaDeck.shared.stopInline()

        MediaDeck.shared.startInline(
            key: key, name: "one.mp4", source: path, duration: nil, playhead: "selftest:one",
            owner: ObjectIdentifier(MediaDeck.shared))
        _ = pump(0.5)
        MediaDeck.shared.startInline(
            key: "selftest:second", name: "two.mp4", source: path, duration: nil,
            playhead: "selftest:two", owner: ObjectIdentifier(MediaDeck.shared))
        _ = pump(0.5)
        try expect(
            MediaDeck.shared.inlineKey == "selftest:second",
            "a second press stands the first clip down: one plays at a time")
        MediaDeck.shared.stopInline()
        try expect(MediaDeck.shared.inlineKey == nil, "stopping lets the player go")
        try checkSlowLook(at: path, expect: expect, pump: pump)
        return checks
    }

    /// A clip can be pressed before mpv has said anything about it, and one on this machine is played
    /// from the disk. A pipe nobody writes to stands for a file a busy machine is slow to read: mpv
    /// waits on it, and the row must not.
    private static func checkSlowLook(
        at path: String, expect: (Bool, String) throws -> Void, pump: (Double, () -> Bool) -> Bool
    ) throws {
        let deck = MediaDeck.shared
        let backend = MockBackend(agentType: .claudeCode)
        let here = ConnectionProfile(
            id: "selftest", name: "here", backend: .claudeCode, baseURL: URL(string: "http://127.0.0.1:4096")!)
        func ready(_ key: String, _ file: FileReference) -> MediaDeck.Ready? {
            guard case .ready(let ready)? = deck.state(key, url: file.url) else { return nil }
            return ready
        }
        let pipe = NSTemporaryDirectory() + "tailscode-selftest-\(getpid()).mp4"
        guard mkfifo(pipe, 0o600) == 0 else { throw SelfTestFailure("inline video: no pipe to wait on") }
        defer { unlink(pipe) }
        let slow = ServerFile.reference(path: pipe, mime: "video/mp4", revision: nil)
        deck.read(slow, key: "selftest:slow", backend: backend, server: here)
        let offered = pump(3) { ready("selftest:slow", slow) != nil }
        let writer = open(pipe, O_WRONLY | O_NONBLOCK)
        if writer >= 0 { close(writer) }
        try expect(offered, "a clip mpv has not answered for can be pressed")
        try expect(ready("selftest:slow", slow)?.poster == nil, "and it has no picture yet")

        let named = ServerFile.reference(path: path, mime: "video/mp4", revision: nil)
        deck.read(named, key: "selftest:named", backend: backend, server: here)
        try expect(
            pump(20) { ready("selftest:named", named)?.poster != nil }, "a named clip's picture arrives")
        try expect(ready("selftest:named", named)?.source == path, "and it is played from this disk")
        deck.forget("selftest:slow")
        deck.forget("selftest:named")
    }
}
