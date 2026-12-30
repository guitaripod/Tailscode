import CAdw
import CGtkShim
import Foundation
import TailscodeCore

/// What limits and costs are counted in: a list to pick from, the fields of a unit of the person's
/// own under it, and a line that says what the choice comes to in the numbers of their own week.
enum SettingsQuotaUnit {
    /// The form and the rows it fills, held for as long as the page is.
    private final class Held: @unchecked Sendable {
        var form = QuotaUnitForm()
        var isFilling = false
        var list: Gtk.WeakWidget?
        var own: [Gtk.WeakWidget] = []
        var name: Gtk.WeakWidget?
        var symbol: Gtk.WeakWidget?
        var week: Gtk.WeakWidget?
        var left: Gtk.WeakWidget?
        var preview: QuotaUnitPreviewRow?
    }

    static func add(to group: UnsafeMutablePointer<GtkWidget>, onChange: @escaping @Sendable () -> Void) {
        let held = Held()
        let change: @Sendable (@escaping @Sendable (inout QuotaUnitForm) -> Void) -> Void = { edit in
            guard !held.isFilling else { return }
            edit(&held.form)
            held.form.keep()
            Gtk.onMain { say(held) }
            onChange()
        }
        let list = SettingsRows.comboRow(
            title: QuotaUnitSetting.title, subtitle: QuotaUnitSetting.explanation, options: held.form.options,
            selected: held.form.selected
        ) { index in
            guard !held.isFilling else { return }
            change { $0.pick(index) }
            Gtk.onMain { fill(held) }
        }
        let name = SettingsPlainWords.entryRow(
            title: QuotaUnitSetting.nameTitle, placeholder: "", text: held.form.unit.name
        ) { text, _ in change { $0.name(text) } }
        let symbol = SettingsPlainWords.entryRow(
            title: QuotaUnitSetting.symbolTitle, placeholder: "", text: held.form.unit.symbol
        ) { text, _ in change { $0.symbol(text) } }
        let week = SettingsRows.spinRow(
            title: QuotaUnitSetting.weekTitle, value: held.form.unit.week, lower: QuotaUnit.weekRange.lowerBound,
            upper: QuotaUnit.weekRange.upperBound, step: 10
        ) { count in change { $0.week(count) } }
        let left = SettingsRows.switchRow(
            title: QuotaUnitSetting.leftTitle, subtitle: nil, value: held.form.unit.showsLeft
        ) { value in change { $0.showsLeft(value) } }
        let preview = QuotaUnitPreviewRow(held.form.preview)
        for row in [list, preview.widget, name, symbol, week, left] { SettingsRows.add(row, to: group) }
        held.own = [name, symbol, week].map { Gtk.WeakWidget($0) }
        held.list = Gtk.WeakWidget(list)
        held.name = Gtk.WeakWidget(name)
        held.symbol = Gtk.WeakWidget(symbol)
        held.week = Gtk.WeakWidget(week)
        held.left = Gtk.WeakWidget(left)
        held.preview = preview
        SettingsRows.keep(held, alive: list)
        show(held)
    }

    private static func show(_ held: Held) {
        for row in held.own { row.widget.map { gtk_widget_set_visible($0, held.form.isOwn ? 1 : 0) } }
        held.left?.widget.map { gtk_widget_set_visible($0, held.form.offersLeft ? 1 : 0) }
        say(held)
    }

    /// Says what the choice comes to, and picks the list's entry it now is: a preset called something
    /// else is a unit of the person's own.
    private static func say(_ held: Held) {
        held.preview?.show(held.form.preview)
        guard let list = held.list?.widget else { return }
        let wasFilling = held.isFilling
        held.isFilling = true
        adw_combo_row_set_selected(ptr(UnsafeMutableRawPointer(list)), guint(held.form.selected))
        held.isFilling = wasFilling
    }

    /// Writes a picked unit into the fields, without that counting as somebody typing it.
    private static func fill(_ held: Held) {
        held.isFilling = true
        defer { held.isFilling = false }
        SettingsPlainWords.set(held.name?.widget, held.form.unit.name)
        SettingsPlainWords.set(held.symbol?.widget, held.form.unit.symbol)
        if let week = held.week?.widget { adw_spin_row_set_value(OpaquePointer(week), held.form.unit.week) }
        if let left = held.left?.widget { adw_switch_row_set_active(OpaquePointer(left), held.form.unit.showsLeft ? 1 : 0) }
        show(held)
    }
}

/// The person's week as the usage panel draws it, in the unit being made, with what a cost comes to
/// under it. The bar is the week's and stays; only the words move with the unit.
private final class QuotaUnitPreviewRow: @unchecked Sendable {
    let widget: UnsafeMutablePointer<GtkWidget>
    private let title: Gtk.WeakWidget
    private let detail: Gtk.WeakWidget
    private let amount: Gtk.WeakWidget
    private let note: Gtk.WeakWidget
    private let block: Gtk.WeakWidget

    init(_ preview: QuotaUnitPreview) {
        let title = Gtk.label("", css: "usage-gauge-label", selectable: false)
        let detail = Gtk.label("", css: "usage-plan", selectable: false)
        let amount = Gtk.label("", css: "quota-unit-amount", selectable: false)
        let note = Gtk.label("", css: "usage-plan", wrap: true, selectable: false)
        gtk_widget_set_hexpand(title, 1)
        gtk_label_set_ellipsize(op(detail), PANGO_ELLIPSIZE_END)
        gtk_label_set_ellipsize(op(amount), PANGO_ELLIPSIZE_END)
        let head = Gtk.box(GTK_ORIENTATION_HORIZONTAL, spacing: 8)
        gtk_box_append(ptr(head), title)
        gtk_box_append(ptr(head), detail)
        let block = Gtk.box(GTK_ORIENTATION_VERTICAL, spacing: 6)
        Gtk.margins(block, top: 12, bottom: 12, leading: 14, trailing: 14)
        for part in [head, amount, PaceBar.make(preview.row, height: 6, glance: false), note] {
            gtk_box_append(ptr(block), part)
        }
        let row = adw_preferences_row_new()!
        gtk_list_box_row_set_activatable(ptr(UnsafeMutableRawPointer(row)), 0)
        gtk_list_box_row_set_child(ptr(UnsafeMutableRawPointer(row)), block)
        widget = row
        self.title = Gtk.WeakWidget(title)
        self.detail = Gtk.WeakWidget(detail)
        self.amount = Gtk.WeakWidget(amount)
        self.note = Gtk.WeakWidget(note)
        self.block = Gtk.WeakWidget(block)
        show(preview)
    }

    func show(_ preview: QuotaUnitPreview) {
        let words = [(title, preview.title), (detail, preview.detail), (amount, preview.amount), (note, preview.note ?? "")]
        for (label, text) in words {
            guard let widget = label.widget else { continue }
            gtk_label_set_text(op(widget), text)
            gtk_widget_set_visible(widget, text.isEmpty ? 0 : 1)
        }
        if let block = block.widget { tailscode_set_accessible_label(block, preview.accessibilityLabel) }
    }
}
