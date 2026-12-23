import CAdw
import CGtkShim
import Foundation
import TailscodeCore

/// A hand on the keys of any window. A key goes in through the app's own listeners from the window
/// down to whatever has the keyboard, does there what the toolkit makes of it, and comes back out
/// through the listeners that take what is left over.
final class KeyHand {
    let window: UnsafeMutablePointer<GtkWidget>

    init(on window: UnsafeMutablePointer<GtkWidget>) { self.window = window }

    /// What was typed into a page, which is the page's own to read.
    private(set) var leftToThePage = ""

    var focus: UnsafeMutablePointer<GtkWidget>? { tailscode_key_focus(window) }

    func isOn(_ widget: UnsafeMutablePointer<GtkWidget>?) -> Bool { widget != nil && focus == widget }

    /// Presses `keys`, written the way vim writes them: `j`, `gg`, `<Esc>`, `<Down>`, `<C-d>`,
    /// `<C-S-s>`.
    func press(_ keys: String) {
        var rest = Substring(keys)
        while let first = rest.first {
            if first == "<", rest.count > 1, let end = rest.firstIndex(of: ">"),
                let named = Self.named(rest[rest.index(after: rest.startIndex)..<end])
            {
                key(named.keyval, named.state)
                rest = rest[rest.index(after: end)...]
            } else {
                key(gdk_unicode_to_keyval(first.unicodeScalars.first!.value), first.isUppercase ? KeyChord.shiftMask : 0)
                rest = rest.dropFirst()
            }
        }
    }

    private static let names: [String: UInt32] = [
        "Esc": Keymap.escape, "CR": Keymap.enter, "Tab": Keymap.tab, "BS": Keymap.backspace, "Up": Keymap.up,
        "Down": Keymap.down, "Left": Keymap.left, "Right": Keymap.right, "Home": Keymap.home, "End": Keymap.end,
        "Space": 0x20,
    ]

    private static func named(_ name: Substring) -> (keyval: UInt32, state: UInt32)? {
        var state: UInt32 = 0
        var rest = name
        while rest.count > 2, rest.dropFirst().first == "-" {
            switch rest.first {
            case "C": state |= KeyChord.controlMask
            case "S": state |= KeyChord.shiftMask
            case "A": state |= KeyChord.altMask
            default: return nil
            }
            rest = rest.dropFirst(2)
        }
        if let known = names[String(rest)] { return (known, state) }
        guard rest.count == 1, let letter = rest.unicodeScalars.first else { return nil }
        return (state & KeyChord.shiftMask == 0 ? letter.value : gdk_keyval_to_upper(letter.value), state)
    }

    private func key(_ keyval: UInt32, _ state: UInt32) {
        let held = GdkModifierType(rawValue: state)
        if tailscode_key_replay(window, 1, keyval, held) == 0, !lands(keyval, state),
            tailscode_key_replay(window, 0, keyval, held) == 0
        {
            moves(keyval, state)
        }
        _ = SelfTest.brainPump(0.03)
    }

    func lifts(_ keys: Character) {
        KeyLayer.shared.keyReleased(gdk_unicode_to_keyval(keys.unicodeScalars.first!.value))
    }

    /// What the toolkit does with a key nobody took on its way in.
    private func lands(_ keyval: UInt32, _ state: UInt32) -> Bool {
        guard let focus, state & (KeyChord.controlMask | KeyChord.altMask) == 0 else { return false }
        if Gtk.focusTakesText(window) {
            guard holdsLines(focus) || holdsALine(focus) else { return leaves(keyval) }
            if keyval == Keymap.enter { return holdsLines(focus) ? write("\n", in: focus) : tailscode_key_enters(focus) != 0 }
            guard let scalar = Unicode.Scalar(gdk_keyval_to_unicode(keyval)), scalar.value >= 0x20 else { return false }
            return write(String(Character(scalar)), in: focus)
        }
        guard keyval == Keymap.enter || keyval == 0x20 else { return false }
        return gtk_widget_activate(focus) != 0
    }

    /// A page has whatever it is given, Tab too.
    private func leaves(_ keyval: UInt32) -> Bool {
        if let scalar = Unicode.Scalar(gdk_keyval_to_unicode(keyval)) { leftToThePage.append(Character(scalar)) }
        return true
    }

    /// The keys every window of the toolkit's moves the keyboard with, once nothing inside wanted them.
    private func moves(_ keyval: UInt32, _ state: UInt32) {
        let ways: [UInt32: GtkDirectionType] = [
            Keymap.tab: state & KeyChord.shiftMask == 0 ? GTK_DIR_TAB_FORWARD : GTK_DIR_TAB_BACKWARD,
            Keymap.up: GTK_DIR_UP, Keymap.down: GTK_DIR_DOWN, Keymap.left: GTK_DIR_LEFT, Keymap.right: GTK_DIR_RIGHT,
        ]
        if let way = ways[keyval] { gtk_widget_child_focus(window, way) }
    }

    private func holdsLines(_ field: UnsafeMutablePointer<GtkWidget>) -> Bool { field.is(gtk_text_view_get_type()) }

    private func holdsALine(_ field: UnsafeMutablePointer<GtkWidget>) -> Bool { field.is(gtk_editable_get_type()) }

    private func write(_ words: String, in field: UnsafeMutablePointer<GtkWidget>) -> Bool {
        if holdsLines(field) {
            gtk_text_buffer_insert_at_cursor(gtk_text_view_get_buffer(ptr(field)), words, -1)
        } else {
            var at = gtk_editable_get_position(op(field))
            gtk_editable_insert_text(op(field), words, -1, &at)
            gtk_editable_set_position(op(field), at)
        }
        return true
    }

    /// The letters on the control that reads `words`, once letters are up.
    func letters(on words: String) -> String? {
        KeyLayer.shared.readout.first { $0.words == words }?.label
    }

    /// Puts letters up and chooses the control that reads `words`; `menu` holds Shift on the last
    /// one, which asks for its menu.
    @discardableResult
    func choose(_ words: String, menu: Bool = false) -> Bool {
        press("<C-S-s>")
        guard let label = letters(on: words) else {
            press("<Esc>")
            return false
        }
        press(menu ? label.dropLast() + label.suffix(1).uppercased() : label)
        return true
    }
}

extension UnsafeMutablePointer<GtkWidget> {
    fileprivate func `is`(_ type: GType) -> Bool {
        g_type_check_instance_is_a(UnsafeMutableRawPointer(self).assumingMemoryBound(to: GTypeInstance.self), type) != 0
    }
}
