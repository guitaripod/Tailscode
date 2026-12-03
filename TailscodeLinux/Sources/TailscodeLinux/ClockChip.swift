import CAdw
import CGtkShim
import Foundation
import TailscodeCore

/// The small helpers the world clock's surfaces share.
enum ClockUI {
    static func label(
        _ text: String, _ css: String, wrap: Bool = false, chars: Int32 = 0
    ) -> UnsafeMutablePointer<GtkWidget> {
        let widget = Gtk.label(text, css: nil, wrap: wrap, selectable: false)
        for name in css.split(separator: " ") { Gtk.addClass(widget, String(name)) }
        gtk_label_set_ellipsize(op(widget), PANGO_ELLIPSIZE_NONE)
        if wrap, chars > 0 { gtk_label_set_max_width_chars(op(widget), chars) }
        return widget
    }

    static func rule() -> UnsafeMutablePointer<GtkWidget> {
        let rule = Gtk.hairline()
        Gtk.addClass(rule, "clock-rule")
        return rule
    }

    static func dot(_ tone: ClockTone) -> UnsafeMutablePointer<GtkWidget> {
        let dot = Gtk.box(GTK_ORIENTATION_HORIZONTAL, spacing: 0)
        Gtk.addClass(dot, "clock-dot")
        Gtk.addClass(dot, "clock-dot-\(tone.rawValue)")
        gtk_widget_set_size_request(dot, 7, 7)
        gtk_widget_set_valign(dot, GTK_ALIGN_CENTER)
        tailscode_set_accessible_hidden(dot, 1)
        return dot
    }

    static func tone(_ tone: ClockTone) -> String { "clock-\(tone.rawValue)" }

    static let toneClasses = [ClockTone.ok, .warn, .quiet].map { "clock-\($0.rawValue)" }

    static func glyph(
        _ kind: TailscodeGlyphKind, size: Int32, body: String
    ) -> UnsafeMutablePointer<GtkWidget> {
        let glyph = tailscode_glyph_new(size)!
        MeridianInk.glyph(glyph, kind: kind, body: MeridianInk.rgb(body))
        tailscode_set_accessible_hidden(glyph, 1)
        return glyph
    }
}

/// The world clock's mark at the foot of the sidebar: the sky over this desk and the time, in a
/// capsule. It is drawn once a minute and holds still between, because a glyph that is not changing
/// runs no clock. A press opens the glance, and the glance's last row opens Meridian, the sheet;
/// nothing opens under a resting pointer, so crossing the foot of the list never makes a surface
/// appear. The glance closes when it is clicked away from, escapes, or opens the sheet.
final class ClockChip: @unchecked Sendable {
    let widget: UnsafeMutablePointer<GtkWidget>
    private let sky: UnsafeMutablePointer<GtkWidget>
    private let time = Gtk.label("", css: "clock-chip-time", selectable: false)
    private let popover: UnsafeMutablePointer<GtkWidget>
    private var glance: ClockGlanceView?
    private var token = 0
    private let onOpen: @Sendable () -> Void

    init(onOpen: @escaping @Sendable () -> Void) {
        self.onOpen = onOpen
        let button = gtk_button_new()!
        Gtk.addClass(button, "clock-chip")
        gtk_widget_set_valign(button, GTK_ALIGN_CENTER)
        gtk_widget_set_hexpand(button, 0)
        gtk_widget_set_cursor_from_name(button, "pointer")
        sky = tailscode_glyph_new(16)!
        tailscode_set_accessible_hidden(sky, 1)
        gtk_label_set_ellipsize(op(time), PANGO_ELLIPSIZE_NONE)
        let row = Gtk.box(GTK_ORIENTATION_HORIZONTAL, spacing: 7)
        gtk_box_append(ptr(row), sky)
        gtk_box_append(ptr(row), time)
        gtk_button_set_child(ptr(button), row)
        widget = button

        popover = gtk_popover_new()!
        gtk_widget_set_parent(popover, widget)
        gtk_popover_set_position(ptr(popover), GTK_POS_TOP)
        Gtk.addClass(popover, "clock-glance")

        Gtk.connect(UnsafeMutableRawPointer(button), "clicked") { [weak self] in
            Gtk.onMain { [weak self] in
                guard let self else { return }
                if self.isShown { self.hideGlance() } else { self.showGlance() }
            }
        }
        Gtk.onKey(popover) { [weak self] keyval, _ in
            guard keyval == Keymap.escape else { return false }
            Gtk.onMain { [weak self] in self?.hideGlance() }
            return true
        }
        refresh()
        token = ClockWatch.shared.observe { [weak self] in
            Gtk.onMain { [weak self] in self?.refresh() }
        }
    }

    deinit { ClockWatch.shared.stopObserving(token) }

    /// What the chip says right now, for the harness.
    var line: String {
        let text = gtk_label_get_text(op(time)).map { String(cString: $0) } ?? ""
        return "chip=\(text) glance=\(isShown ? "open" : "shut")"
    }

    var isShown: Bool { gtk_widget_get_visible(popover) != 0 }

    var glanceText: String? { glance?.text }

    var glanceRoot: UnsafeMutablePointer<GtkWidget>? { glance?.widget }

    func refresh() {
        let reading = ClockWatch.shared.reading()
        gtk_label_set_text(op(time), reading.chipTime)
        MeridianInk.sky(sky, reading.sky)
        Tip.set(widget, reading.spoken)
        tailscode_set_accessible_label(widget, reading.spoken)
        if isShown { glance?.render(reading) }
    }

    func showGlance() {
        guard !isShown, MeridianSheet.current == nil else { return }
        let view = ClockGlanceView(onOpen: { [weak self] in
            Gtk.onMain { [weak self] in self?.open() }
        })
        glance = view
        gtk_popover_set_child(ptr(popover), view.widget)
        view.render(ClockWatch.shared.reading())
        gtk_popover_popup(ptr(popover))
    }

    func hideGlance() {
        guard isShown else { return }
        gtk_popover_popdown(ptr(popover))
    }

    /// The glance's own row: the sheet with the whole day on it.
    func open() {
        hideGlance()
        onOpen()
    }

    /// The road the glance's last row takes, without a pointer, for the selftest.
    func openFromGlance() {
        guard isShown else { return }
        glance?.openMeridian()
    }

    func tearDown() {
        ClockWatch.shared.stopObserving(token)
        hideGlance()
        gtk_widget_unparent(popover)
    }
}
