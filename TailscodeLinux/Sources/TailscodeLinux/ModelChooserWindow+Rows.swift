import CAdw
import CGtkShim
import CodingAgentKit
import Foundation
import TailscodeCore

/// What the list draws: a family's heading, a model's row with its marks and controls, and the
/// menu a row opens.
extension ModelChooserWindow {
    /// A heading a long catalog can be aimed with: the family, what is under it, and — where it
    /// folds — the whole line as one press, because a disclosure triangle you have to hit is a
    /// smaller target than the heading nobody was using for anything else.
    func header(_ section: ModelChooserSection) -> UnsafeMutablePointer<GtkWidget> {
        let row = Gtk.box(GTK_ORIENTATION_HORIZONTAL, spacing: 8)
        Gtk.margins(row, top: 12, bottom: 2, leading: 6, trailing: 6)
        if section.canCollapse {
            let glyph = Gtk.label(
                section.isCollapsed ? "›" : "⌄", css: "model-section-fold", selectable: false)
            gtk_widget_set_size_request(glyph, 12, -1)
            gtk_box_append(ptr(row), glyph)
        }
        let title = Gtk.label(
            section.title.uppercased(), css: "section-header", wrap: true, selectable: false)
        if let mark = section.mark {
            gtk_box_append(ptr(row), BrandMarkView.heading(mark))
            Gtk.addClass(title, "section-led")
        }
        gtk_widget_set_hexpand(title, 1)
        gtk_box_append(ptr(row), title)
        let detail = Gtk.label(
            section.detail, css: "model-section-count", wrap: true, selectable: false)
        gtk_label_set_xalign(op(detail), 1)
        gtk_label_set_justify(op(detail), GTK_JUSTIFY_RIGHT)
        Gtk.fitWrap(title, to: section.title, ceiling: Self.lineCeiling)
        Gtk.fitWrap(detail, to: section.detail, ceiling: Self.lineCeiling)
        gtk_box_append(ptr(row), detail)
        guard section.canCollapse else { return row }
        let button = gtk_button_new()!
        Gtk.addClass(button, "flat")
        Gtk.addClass(button, "model-section-button")
        gtk_button_set_child(ptr(button), row)
        gtk_widget_set_hexpand(button, 1)
        let id = section.id
        Gtk.connect(UnsafeMutableRawPointer(button), "clicked") { [weak self] in
            Gtk.onMain { [weak self] in
                guard let self, self.chooser.toggleSection(id) else { return }
                self.refresh(keepingScroll: true, revealingCursor: false)
            }
        }
        return button
    }

    /// One row in three columns that hold their places down the whole list: the tick, the name over
    /// what it is, and everything the row wears flush to the right edge. The facts used to sit
    /// immediately after the name, so their left edge moved with every name's length and the eye had
    /// to find them again on each line; against the right edge they read as a column.
    func make(
        _ row: ModelChooserRow, index: Int
    ) -> UnsafeMutablePointer<GtkWidget> {
        let button = gtk_button_new()!
        Gtk.addClass(button, "flat")
        Gtk.addClass(button, "model-row")
        gtk_widget_set_hexpand(button, 1)

        let tick = Gtk.label(row.isSelected ? "✓" : " ", css: "model-check", selectable: false)
        gtk_label_set_ellipsize(op(tick), PANGO_ELLIPSIZE_NONE)
        gtk_widget_set_size_request(tick, 14, -1)
        gtk_widget_set_valign(tick, GTK_ALIGN_CENTER)

        let title = Gtk.markupLabel(Self.markup(row), css: "row-title")
        gtk_label_set_selectable(op(title), 0)
        Gtk.fitWrap(title, to: row.title, ceiling: Self.lineCeiling)
        gtk_widget_set_hexpand(title, 1)
        if row.wall != nil { Gtk.addClass(title, "model-row-spent") }

        let lines = Gtk.box(GTK_ORIENTATION_VERTICAL, spacing: 1)
        gtk_box_append(ptr(lines), title)
        if !row.detail.isEmpty {
            let detail = Gtk.label(row.detail, css: "row-detail", wrap: true, selectable: false)
            Gtk.fitWrap(detail, to: row.detail, ceiling: Self.lineCeiling)
            gtk_box_append(ptr(lines), detail)
        }
        gtk_widget_set_hexpand(lines, 1)
        gtk_widget_set_valign(lines, GTK_ALIGN_CENTER)

        let trailing = Gtk.box(GTK_ORIENTATION_HORIZONTAL, spacing: 5)
        gtk_widget_set_halign(trailing, GTK_ALIGN_END)
        gtk_widget_set_valign(trailing, GTK_ALIGN_CENTER)
        if row.isNew {
            let new = Gtk.word(Localized.text("New").uppercased(), css: "model-new")
            gtk_widget_set_valign(new, GTK_ALIGN_CENTER)
            Tip.set(new, Localized.text("Newer than models you use"))
            gtk_box_append(ptr(trailing), new)
        } else if let pulse = row.pulse {
            let word = Gtk.word(pulse.word.uppercased(), css: "model-pulse")
            gtk_widget_set_valign(word, GTK_ALIGN_CENTER)
            Tip.set(word, pulse.spoken)
            tailscode_set_accessible_label(word, pulse.spoken)
            gtk_box_append(ptr(trailing), word)
        }
        if let wall = row.wall {
            let note = Gtk.label(QuotaSurface.rowNote(wall), css: "model-wall", selectable: false)
            gtk_label_set_ellipsize(op(note), PANGO_ELLIPSIZE_NONE)
            gtk_widget_set_valign(note, GTK_ALIGN_CENTER)
            Tip.set(note, QuotaSurface.bannerBody(wall))
            gtk_box_append(ptr(trailing), note)
        } else {
            gtk_box_append(ptr(trailing), capabilityMarks(row))
        }
        for fact in row.facts where !fact.isCapability {
            gtk_box_append(ptr(trailing), Self.factPill(fact))
        }
        if !row.isAuto {
            gtk_box_append(ptr(trailing), star(row))
        }

        let content = Gtk.box(GTK_ORIENTATION_HORIZONTAL, spacing: 8)
        Gtk.margins(content, top: 4, bottom: 4, leading: 4, trailing: 6)
        gtk_box_append(ptr(content), tick)
        gtk_box_append(ptr(content), BrandMarkView.slot(row.mark, side: BrandMarkView.rowSide))
        gtk_box_append(ptr(content), lines)
        gtk_box_append(ptr(content), trailing)
        gtk_button_set_child(ptr(button), content)

        Gtk.connect(UnsafeMutableRawPointer(button), "clicked") { [weak self] in
            Gtk.onMain { [weak self] in self?.activate(index) }
        }
        if row.selection != nil || row.sectionID == ModelChooser.lookID || chooser.knowsTheWeek {
            let buttonBits = UInt(bitPattern: button)
            Gtk.onRightClick(button) { [weak self] x, y in
                Gtk.onMain { [weak self] in
                    self?.openRowMenu(index, fromBits: buttonBits, x: x, y: y)
                }
            }
        }

        let wrapper = Gtk.box(GTK_ORIENTATION_HORIZONTAL, spacing: 0)
        if row.isNested { Gtk.addClass(wrapper, "model-row-nested") }
        if row.isSelected { Gtk.addClass(wrapper, "model-row-current") }
        if index == chooser.cursor { Gtk.addClass(wrapper, "row-focused") }
        gtk_box_append(ptr(wrapper), button)
        guard row.canExpand else {
            let gutter = Gtk.box(GTK_ORIENTATION_HORIZONTAL, spacing: 0)
            gtk_widget_set_size_request(gutter, Self.chevronWidth, -1)
            gtk_box_append(ptr(wrapper), gutter)
            return wrapper
        }
        if row.canExpand {
            let expanded = row.isExpanded
            let chevron = gtk_button_new()!
            Gtk.addClass(chevron, "flat")
            Gtk.addClass(chevron, "model-chevron")
            gtk_button_set_child(
                ptr(chevron),
                Gtk.label(expanded ? "⌄" : "›", css: "model-chevron-glyph", selectable: false))
            gtk_widget_set_valign(chevron, GTK_ALIGN_CENTER)
            gtk_widget_set_size_request(chevron, Self.chevronWidth, -1)
            Tip.set(chevron, Localized.text("The other providers that run it"))
            Gtk.connect(UnsafeMutableRawPointer(chevron), "clicked") { [weak self] in
                Gtk.onMain { [weak self] in
                    guard let self else { return }
                    self.chooser.focus(index)
                    _ = self.chooser.setExpanded(!expanded, at: index)
                    self.render(keepingScroll: true, revealingCursor: false)
                }
            }
            gtk_box_append(ptr(wrapper), chevron)
        }
        return wrapper
    }

    /// What a right press on a row offers: the party, turning the suggestion down, and the week.
    private func openRowMenu(
        _ index: Int, fromBits: UInt, x: Double, y: Double
    ) {
        chooser.focus(index)
        guard let row = chooser.focused else { return }
        let anchor = scroller
        let anchorBits = UInt(bitPattern: anchor)
        let point = UnsafeMutablePointer<GtkWidget>(bitPattern: fromBits).flatMap {
            Gtk.bounds(of: $0, in: anchor)
        }
        let at = (x: (point?.x ?? 0) + x, y: (point?.y ?? 0) + y)
        var rows: [(title: String, detail: String?, action: @Sendable () -> Void)] = []
        if let onAddToParty, row.selection != nil {
            let pick = row.pick
            rows.append(
                (
                    Localized.text("Add to party"), nil,
                    {
                        guard let held = UnsafeMutablePointer<GtkWidget>(bitPattern: anchorBits)
                        else { return }
                        onAddToParty(pick, held)
                    }
                ))
        }
        if row.sectionID == ModelChooser.lookID {
            rows.append(
                (
                    Localized.text("Don't suggest it"), nil,
                    { [weak self] in Gtk.onMain { [weak self] in self?.skipSuggestion() } }
                ))
        }
        if chooser.knowsTheWeek {
            rows.append(
                (
                    Localized.text("This week on OpenRouter"), nil,
                    { [weak self] in
                        Gtk.onMain { [weak self] in
                            guard let self else { return }
                            self.openWeek(on: self.scroller, x: at.x, y: at.y)
                        }
                    }
                ))
        }
        if let subject = row.markSubject {
            rows.append(
                (
                    MarkLookWords.change, nil,
                    { Gtk.onMain { AvatarPicker.present(subject, over: UnsafeMutablePointer<GtkWidget>(bitPattern: anchorBits)) } }
                ))
        }
        guard !rows.isEmpty else { return }
        Gtk.contextMenu(on: anchor, x: at.x, y: at.y, rows: rows)
    }
}
