import CAdw
import CGtkShim
import Foundation
import TailscodeCore

/// The ultracode switch on a Linux composer: one capsule beside the model pill, quiet while the
/// power is off and wearing the aurora while it is on — the same six stops the ring round the box
/// and the phone's capsule are drawn from, so the word looks like itself on every client.
///
/// The chat's box and the quick ask's box are the same act, so both surfaces put the same capsule
/// in the same place: after the pill, before the microphone.
final class UltracodeCapsule: @unchecked Sendable {
    let widget: UnsafeMutablePointer<GtkWidget>
    let word: UnsafeMutablePointer<GtkWidget>
    private let glyph: UnsafeMutablePointer<GtkWidget>

    var onPress: (@Sendable () -> Void)?

    var isOn = false {
        didSet {
            guard isOn != oldValue else { return }
            render()
        }
    }

    init() {
        widget = gtk_button_new()
        Gtk.addClass(widget, "chip-ctl")
        Gtk.addClass(widget, "ultracode-capsule")
        gtk_widget_set_valign(widget, GTK_ALIGN_CENTER)
        tailscode_set_accessible_label(widget, Localized.text("Ultracode for this machine"))
        Tip.set(widget, Localized.text("Every prompt this app sends becomes a fan-out until it is turned off"))

        let box = Gtk.box(GTK_ORIENTATION_HORIZONTAL, spacing: 6)
        glyph = Gtk.label("✦", css: "chip-glyph", selectable: false)
        word = Gtk.label(UltracodeSwitch.word, css: "chip-word", selectable: false)
        gtk_box_append(ptr(box), glyph)
        gtk_box_append(ptr(box), word)
        gtk_button_set_child(ptr(widget), box)

        Gtk.connect(UnsafeMutableRawPointer(widget), "clicked") { [weak self] in
            self?.onPress?()
        }
        render()
    }

    /// Off is one ink and a hairline; on is the word painted a letter at a time, which is how the
    /// ring and the phone's capsule say it too.
    private func render() {
        if isOn {
            Gtk.addClass(widget, "ultracode-on")
            gtk_label_set_markup(op(word), Self.auroraMarkup)
        } else {
            Gtk.removeClass(widget, "ultracode-on")
            gtk_label_set_markup(op(word), PangoMarkdown.escape(UltracodeSwitch.word))
        }
    }

    private static var auroraMarkup: String {
        let letters = Array(UltracodeSwitch.word)
        let stops = Ultracode.rainbowStops
        return letters.enumerated().map { index, letter in
            let share = letters.count > 1 ? Double(index) / Double(letters.count - 1) : 0
            let position = share * Double(max(stops.count - 1, 1))
            let low = min(Int(position), max(stops.count - 2, 0))
            let ratio = stops.count > 1 ? position - Double(low) : 0
            let a = stops[low]
            let b = stops[min(low + 1, stops.count - 1)]
            let red = Int((a.red + (b.red - a.red) * ratio) * 255)
            let green = Int((a.green + (b.green - a.green) * ratio) * 255)
            let blue = Int((a.blue + (b.blue - a.blue) * ratio) * 255)
            return "<span foreground=\"#\(String(format: "%02x%02x%02x", red, green, blue))\">\(PangoMarkdown.escape(String(letter)))</span>"
        }.joined()
    }
}
