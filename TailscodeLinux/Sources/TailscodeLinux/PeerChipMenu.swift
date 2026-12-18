import CAdw
import CGtkShim
import CodingAgentKit
import Foundation
import TailscodeCore

/// A chip's menu (docs/model-swarm.md §3.2): Role with what it means, Level from the model's own
/// levels, Copies 1 to 4, Runs on, Remove. Every change lands on the chip at once and the menu
/// draws itself again, so what it shows is always what the send would carry.
final class PeerChipMenu: @unchecked Sendable {
    struct Offer {
        var levels: [String]
        var servers: [PeerServerRef]
    }

    private let popover: UnsafeMutablePointer<GtkWidget>
    private var chip: PeerChip
    private let offer: Offer
    private let onChange: (PeerChip) -> Void
    private let onRemove: () -> Void
    nonisolated(unsafe) private static var open: PeerChipMenu?

    private init(
        on widget: UnsafeMutablePointer<GtkWidget>, chip: PeerChip, offer: Offer,
        onChange: @escaping (PeerChip) -> Void, onRemove: @escaping () -> Void
    ) {
        popover = gtk_popover_new()!
        self.chip = chip
        self.offer = offer
        self.onChange = onChange
        self.onRemove = onRemove
        gtk_widget_set_parent(popover, widget)
        gtk_popover_set_position(ptr(popover), GTK_POS_TOP)
        Gtk.addClass(popover, "peer-chip-menu")
        let bits = UInt(bitPattern: popover)
        Gtk.connect(UnsafeMutableRawPointer(popover), "closed") {
            Gtk.onMain {
                guard let menu = PeerChipMenu.open, UInt(bitPattern: menu.popover) == bits else { return }
                PeerChipMenu.open = nil
                gtk_widget_unparent(menu.popover)
            }
        }
    }

    static func present(
        on widget: UnsafeMutablePointer<GtkWidget>, chip: PeerChip, offer: Offer,
        onChange: @escaping (PeerChip) -> Void, onRemove: @escaping () -> Void
    ) {
        open.map { gtk_popover_popdown(ptr($0.popover)) }
        let menu = PeerChipMenu(on: widget, chip: chip, offer: offer, onChange: onChange, onRemove: onRemove)
        open = menu
        menu.paint()
        gtk_popover_popup(ptr(menu.popover))
    }

    static var isOpen: Bool { open != nil }

    /// What the open menu shows, for the harness.
    static var reading: String? {
        guard let chip = open?.chip else { return nil }
        return [chip.name, chip.role.rawValue, chip.level ?? "-", "x\(chip.copies)", chip.server.name].joined(separator: " ")
    }

    static func dismiss() {
        open.map { gtk_popover_popdown(ptr($0.popover)) }
    }

    private func paint() {
        let column = Gtk.box(GTK_ORIENTATION_VERTICAL, spacing: 8)
        Gtk.margins(column, 6)
        gtk_widget_set_size_request(column, 300, -1)
        gtk_box_append(ptr(column), header())
        gtk_box_append(ptr(column), roles())
        let meaning = Gtk.label(PeerReading.roleMeaning(chip.role), css: "row-detail", wrap: true, selectable: false)
        gtk_box_append(ptr(column), meaning)
        if !offer.levels.isEmpty { gtk_box_append(ptr(column), levels()) }
        gtk_box_append(ptr(column), copies())
        if offer.servers.count > 1 { gtk_box_append(ptr(column), servers()) }
        let remove = Gtk.button(Localized.text("Remove"), css: ["flat", "peer-remove"]) { [weak self] in
            Gtk.onMain { [weak self] in
                guard let self else { return }
                gtk_popover_popdown(ptr(self.popover))
                self.onRemove()
            }
        }
        gtk_widget_set_halign(remove, GTK_ALIGN_START)
        gtk_box_append(ptr(column), remove)
        gtk_popover_set_child(ptr(popover), column)
    }

    private func header() -> UnsafeMutablePointer<GtkWidget> {
        let row = Gtk.box(GTK_ORIENTATION_HORIZONTAL, spacing: 10)
        let dot = Gtk.word("●", css: "peer-party-ball")
        Gtk.addClass(dot, ModelTint.identityClass(family: ModelTint.family(chip.model), name: chip.name))
        gtk_widget_set_valign(dot, GTK_ALIGN_CENTER)
        gtk_box_append(ptr(row), dot)
        let text = Gtk.box(GTK_ORIENTATION_VERTICAL, spacing: 0)
        gtk_box_append(ptr(text), Gtk.label(chip.shownName, css: "peer-name", selectable: false))
        let detail = [chip.label, chip.server.name].joined(separator: " · ")
        gtk_box_append(ptr(text), Gtk.label(detail, css: "row-detail", selectable: false))
        gtk_box_append(ptr(row), text)
        return row
    }

    private func roles() -> UnsafeMutablePointer<GtkWidget> {
        segmented(
            PeerRole.allCases.map { (PeerReading.role($0).capitalized, $0 == chip.role) },
            css: "peer-role-pick"
        ) { [weak self] index in
            self?.change { $0.role = PeerRole.allCases[index] }
        }
    }

    private func levels() -> UnsafeMutablePointer<GtkWidget> {
        let current = chip.level ?? offer.levels.last
        return labelled(
            Localized.text("Level"),
            segmented(offer.levels.map { ($0, $0 == current) }, css: "peer-level-pick") { [weak self] index in
                guard let self else { return }
                self.change { $0.level = self.offer.levels[index] }
            })
    }

    private func copies() -> UnsafeMutablePointer<GtkWidget> {
        let stepper = Gtk.box(GTK_ORIENTATION_HORIZONTAL, spacing: 6)
        let less = Gtk.button("−", css: ["flat", "peer-step"]) { [weak self] in
            Gtk.onMain { [weak self] in self?.change { $0.copies = max(1, $0.copies - 1) } }
        }
        let more = Gtk.button("+", css: ["flat", "peer-step"]) { [weak self] in
            Gtk.onMain { [weak self] in self?.change { $0.copies = min(PeerChip.copyLimit, $0.copies + 1) } }
        }
        gtk_widget_set_sensitive(less, chip.copies > 1 ? 1 : 0)
        gtk_widget_set_sensitive(more, chip.copies < PeerChip.copyLimit ? 1 : 0)
        gtk_box_append(ptr(stepper), less)
        gtk_box_append(ptr(stepper), Gtk.word("\(chip.copies)", css: "peer-name"))
        gtk_box_append(ptr(stepper), more)
        return labelled(Localized.text("Copies"), stepper)
    }

    private func servers() -> UnsafeMutablePointer<GtkWidget> {
        let choices = offer.servers
        return labelled(
            Localized.text("Runs on"),
            segmented(choices.map { ($0.name, $0.id == chip.server.id) }, css: "peer-server-pick") { [weak self] index in
                self?.change { $0.server = choices[index] }
            })
    }

    private func labelled(_ title: String, _ control: UnsafeMutablePointer<GtkWidget>) -> UnsafeMutablePointer<GtkWidget> {
        let row = Gtk.box(GTK_ORIENTATION_HORIZONTAL, spacing: 8)
        let label = Gtk.label(title, css: "row-title", selectable: false)
        gtk_widget_set_hexpand(label, 1)
        gtk_widget_set_halign(label, GTK_ALIGN_START)
        gtk_box_append(ptr(row), label)
        gtk_box_append(ptr(row), control)
        return row
    }

    private func segmented(
        _ items: [(String, Bool)], css: String, pick: @escaping @Sendable (Int) -> Void
    ) -> UnsafeMutablePointer<GtkWidget> {
        let row = Gtk.box(GTK_ORIENTATION_HORIZONTAL, spacing: 0)
        Gtk.addClass(row, "linked")
        Gtk.addClass(row, css)
        for (index, item) in items.enumerated() {
            let button = Gtk.button(item.0, css: item.1 ? ["peer-pick-on"] : []) {
                Gtk.onMain { pick(index) }
            }
            gtk_widget_set_hexpand(button, 1)
            gtk_box_append(ptr(row), button)
        }
        return row
    }

    private func change(_ edit: (inout PeerChip) -> Void) {
        edit(&chip)
        onChange(chip)
        paint()
    }
}
