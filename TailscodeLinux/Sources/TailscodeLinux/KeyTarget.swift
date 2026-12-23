import CAdw
import CGtkShim
import Foundation
import TailscodeCore

/// Something a pointer could press on a window or a popover, found by walking what shows on it.
struct KeyTarget {
    let widget: Gtk.WeakWidget
    let deed: TailscodeKeyDeed
    var link: String?
    /// The part of it that shows, in the surface's own coordinates.
    let frame: SplitRect
    /// When it is given its letters.
    var turn = KeyHints.Turn.first
    /// What choosing it does, for something no widget's own press stands for.
    var run: (() -> Void)?
    /// What opens its menu, where that is not a secondary click on the widget.
    var menu: (() -> Void)?
    /// What it is called, where the widget it is on is called something else.
    var called: String?

    static func all(on native: UnsafeMutablePointer<GtkWidget>) -> [KeyTarget] {
        var raw: UnsafeMutablePointer<TailscodeKeyTarget>?
        let count = Int(tailscode_key_targets(native, &raw))
        defer { tailscode_key_targets_free(raw, Int32(count)) }
        return UnsafeBufferPointer(start: raw, count: count).compactMap { each in
            guard let widget = each.widget else { return nil }
            return KeyTarget(
                widget: Gtk.WeakWidget(widget), deed: each.deed, link: each.link.map { String(cString: $0) },
                frame: SplitRect(x: each.x, y: each.y, width: each.width, height: each.height),
                turn: turn(of: each))
        }
    }

    private static func turn(of target: TailscodeKeyTarget) -> KeyHints.Turn {
        if target.part == TAILSCODE_KEY_FRAME { return .frame }
        if tailscode_key_tag_of(target.widget) != nil { return .keyed }
        return target.part == TAILSCODE_KEY_DETAIL ? .detail : .first
    }

    /// A control and the name of the shortcut that does what pressing it does.
    struct Tag {
        let widget: UnsafeMutablePointer<GtkWidget>
        let id: String
        let frame: SplitRect
        let style: KeyCapLayout.Style

        init(
            widget: UnsafeMutablePointer<GtkWidget>, id: String, frame: SplitRect, style: KeyCapLayout.Style = .key
        ) {
            self.widget = widget
            self.id = id
            self.frame = frame
            self.style = style
        }

        /// A row of a list named after the number that opens it, only for as long as it is asked
        /// about: the row stands for another one each time the list is drawn. Nothing when it is
        /// out of sight.
        init?(row widget: UnsafeMutablePointer<GtkWidget>, as id: String, on native: UnsafeMutablePointer<GtkWidget>) {
            guard let frame = KeyTarget.shown(widget, on: native) else { return nil }
            self.init(widget: widget, id: id, frame: frame, style: .number)
        }
    }

    /// The part of a control that is not scrolled out of sight.
    static func shown(
        _ widget: UnsafeMutablePointer<GtkWidget>, on native: UnsafeMutablePointer<GtkWidget>
    ) -> SplitRect? {
        var x = 0.0
        var y = 0.0
        var width = 0.0
        var height = 0.0
        guard tailscode_key_shows(widget, native, &x, &y, &width, &height) != 0 else { return nil }
        return SplitRect(x: x, y: y, width: width, height: height)
    }

    /// The controls that wear a shortcut's name on this surface, in reading order.
    static func tagged(on native: UnsafeMutablePointer<GtkWidget>) -> [Tag] {
        var found: [Tag] = []
        withUnsafeMutablePointer(to: &found) { found in
            tailscode_key_tagged(
                native,
                { widget, id, x, y, width, height, data in
                    guard let widget, let id, let data else { return }
                    data.assumingMemoryBound(to: [Tag].self).pointee.append(
                        Tag(widget: widget, id: String(cString: id), frame: SplitRect(x: x, y: y, width: width, height: height)))
                }, found)
        }
        return found.sorted { ($0.frame.y, $0.frame.x) < ($1.frame.y, $1.frame.x) }
    }

    func corner(on native: UnsafeMutablePointer<GtkWidget>) -> (x: Double, y: Double) {
        widget.widget.flatMap { Self.corner(of: $0, on: native) } ?? (frame.x, frame.y)
    }

    static func corner(
        of widget: UnsafeMutablePointer<GtkWidget>, on native: UnsafeMutablePointer<GtkWidget>
    ) -> (x: Double, y: Double)? {
        Gtk.bounds(of: widget, in: native).map { ($0.x, $0.y) }
    }

    /// Whether what it presses is still in a window.
    var isThere: Bool { widget.widget.map { gtk_widget_get_root($0) != nil } ?? false }

    /// What it is now, to be found by once it has been made again.
    var bearer: KeyHints.Bearer {
        KeyHints.Bearer(
            kind: widget.widget.map(Tip.typeName) ?? "", name: words,
            home: widget.widget.flatMap { tailscode_key_home($0) }.map { String(cString: $0) })
    }

    /// What the control reads or is called.
    var words: String {
        if let link { return link }
        if let called { return called }
        guard let widget = widget.widget else { return "" }
        if let tip = Tip.text(of: widget) { return tip }
        let seen = Tip.visibleWords(in: widget).trimmingCharacters(in: .whitespacesAndNewlines)
        return seen.isEmpty ? Tip.typeName(widget) : seen
    }
}

extension UnsafeMutablePointer where Pointee == GtkWidget {
    /// Names the shortcut that does what pressing this does, so it can wear the key.
    func wears(_ shortcut: String?) { tailscode_key_tag(self, shortcut) }

    /// Names the key of its own surface that does what pressing this does.
    func answers(to key: String?, _ moment: SurfaceKey.Moment = .commanding) {
        answers(to: key.flatMap { SurfaceKey($0, moment) })
    }

    /// The same, for a key out of a table that says itself when it works.
    func answers(to key: SurfaceKey?) { tailscode_key_tag(self, key?.name) }

    /// Says that this only closes its window, which Escape does too once there are no words left that
    /// it would take the keyboard off first.
    func closesItsWindow() { answers(to: "escape", .leaving) }

    /// Says that this does what its window is there for. Ctrl and Enter press it from wherever the
    /// keyboard is in the window, words included, where Enter alone starts a new line.
    func goesAhead() { answers(to: KeyLayer.ahead, .always) }

    /// Says that this part of a window reads keys of its own, which work only while the keyboard is
    /// in it.
    func isKeySurface() { tailscode_key_set_surface(self) }

    /// Says that this is a small extra beside something larger, or that it does what the control
    /// beside it does and needs no letters of its own.
    func isKeyPart(_ part: TailscodeKeyPart) { tailscode_key_set_part(self, part) }
}
