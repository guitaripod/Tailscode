import CAdw
import CGtkShim
import CodingAgentKit
import Foundation
import TailscodeCore

/// The Icons page: every maker, service, agent and model the person's servers offer, each wearing
/// its icon as it is now, and a press on any of them opens the picker (`IconPicker`). What is listed
/// and in what order is Core's (`MarkCatalog`), the same on the phone and the Mac.
enum IconsPage {
    static func fill(_ page: UnsafeMutablePointer<GtkWidget>, _ context: SettingsContext) {
        let state = IconsPageState(page: page, context: context)
        SettingsRows.keep(state, alive: page)
    }
}

/// What the page is showing. The models of each maker stay folded until they are opened, so a
/// catalog of four hundred models costs a row for each maker, and a search opens the ones it names.
final class IconsPageState: @unchecked Sendable {
    private struct Row {
        let subject: MarkSubject
        let row: UnsafeMutablePointer<GtkWidget>
        let slot: UnsafeMutablePointer<GtkWidget>
    }

    /// The most rows a search draws.
    private static let most = 60
    static let side: Int32 = 30

    private let context: SettingsContext
    private let host = Gtk.box(GTK_ORIENTATION_VERTICAL, spacing: 24)
    private let reset = Gtk.button(MarkLookWords.resetAll, css: ["flat"], onClick: {})
    private var rows: [Row] = []
    private var catalog = MarkCatalog(models: [], agents: [])
    private var query = ""
    private var observer: (any NSObjectProtocol)?

    /// The page open now, for the harness.
    private(set) nonisolated(unsafe) static weak var open: IconsPageState?

    init(page: UnsafeMutablePointer<GtkWidget>, context: SettingsContext) {
        self.context = context
        buildTop(on: page)
        let group = SettingsRows.group(nil, on: page)
        SettingsColumns.span(group)
        adw_preferences_group_add(ptr(group), host)
        observer = NotificationCenter.default.addObserver(
            forName: MarkLookStore.didChange, object: nil, queue: nil
        ) { [weak self] _ in Gtk.onMain { [weak self] in self?.refresh() } }
        read()
        Self.open = self
    }

    deinit { observer.map(NotificationCenter.default.removeObserver) }

    private func buildTop(on page: UnsafeMutablePointer<GtkWidget>) {
        let top = SettingsRows.group(nil, on: page, description: MarkLookWords.pageDetail)
        SettingsColumns.span(top)
        let corners = MarkCorner.allCases
        let chosen = MarkLooks.current.corner
        let strip = SettingsRows.segmented(
            options: corners.map(\.title), selected: corners.firstIndex(of: chosen) ?? 0
        ) { index in MarkLookStore.update { $0.corner = corners[index] } }
        cornerStrip = Gtk.WeakWidget(strip)
        let row = SettingsRows.row(title: MarkLookWords.cornerTitle, subtitle: chosen.detail, strip: strip)
        cornerRow = Gtk.WeakWidget(row)
        SettingsRows.add(row, to: top)

        let search = gtk_search_entry_new()!
        gtk_search_entry_set_placeholder_text(op(search), MarkLookWords.search)
        gtk_widget_set_hexpand(search, 1)
        let line = Gtk.box(GTK_ORIENTATION_HORIZONTAL, spacing: 8)
        gtk_widget_set_margin_top(line, 14)
        gtk_box_append(ptr(line), search)
        gtk_box_append(ptr(line), reset)
        adw_preferences_group_add(ptr(top), line)
        Gtk.connect(UnsafeMutableRawPointer(reset), "clicked") { MarkLookStore.update { $0 = .automatic } }
        let bits = UInt(bitPattern: search)
        Gtk.connect(UnsafeMutableRawPointer(search), "search-changed") { [weak self] in
            guard let raw = UnsafeMutableRawPointer(bitPattern: bits) else { return }
            self?.search(Dialogs.entryText(ptr(raw)))
        }
    }

    private var cornerRow: Gtk.WeakWidget?
    private var cornerStrip: Gtk.WeakWidget?

    private func read() {
        Task { [weak self] in
            let servers = await ServerDirectory.shared.servers()
            let models = servers.flatMap { ModelCatalogStore.cached($0.id) }
            let agents = AgentType.allCases
            Gtk.onMain { [weak self] in
                guard let self else { return }
                self.catalog = MarkCatalog(models: models, agents: agents)
                self.draw()
            }
        }
    }

    func search(_ text: String) {
        guard text != query else { return }
        query = text
        draw()
    }

    private func draw() {
        Gtk.removeChildren(of: host)
        rows = []
        gtk_widget_set_sensitive(reset, MarkLooks.current.isAutomatic ? 0 : 1)
        let searching = !query.trimmingCharacters(in: .whitespaces).isEmpty
        var left = searching ? Self.most : .max
        for section in catalog.matching(query) where left > 0 {
            let group = adw_preferences_group_new()!
            let folds = section.id.hasPrefix("models:") && !searching
            if folds {
                adw_preferences_group_add(ptr(group), folded(section))
            } else {
                adw_preferences_group_set_title(ptr(group), PangoMarkdown.escape(section.title))
                if let footer = section.footer { adw_preferences_group_set_description(ptr(group), footer) }
                for subject in section.subjects.prefix(left) {
                    adw_preferences_group_add(ptr(group), row(subject))
                }
                left -= section.subjects.count
            }
            gtk_box_append(ptr(host), group)
        }
    }

    /// A maker's models under one row, built when the row is first opened.
    private func folded(_ section: MarkCatalog.Section) -> UnsafeMutablePointer<GtkWidget> {
        let expander = adw_expander_row_new()!
        adw_preferences_row_set_title(ptr(expander), PangoMarkdown.escape(section.title))
        adw_expander_row_set_subtitle(ptr(expander), "\(section.subjects.count)")
        let held = Gtk.WeakWidget(expander)
        let built = Once()
        Gtk.onNotify(UnsafeMutableRawPointer(expander), property: "expanded") { [weak self] in
            guard let self, let expander = held.widget, built.take() else { return }
            for subject in section.subjects { adw_expander_row_add_row(ptr(expander), self.row(subject)) }
        }
        return expander
    }

    private final class Once: @unchecked Sendable {
        private var taken = false
        func take() -> Bool {
            defer { taken = true }
            return !taken
        }
    }

    private func row(_ subject: MarkSubject) -> UnsafeMutablePointer<GtkWidget> {
        let row = adw_action_row_new()!
        adw_preferences_row_set_title(ptr(row), PangoMarkdown.escape(subject.title))
        let slot = Gtk.box(GTK_ORIENTATION_HORIZONTAL, spacing: 0)
        gtk_widget_set_valign(slot, GTK_ALIGN_CENTER)
        gtk_widget_set_size_request(slot, Self.side, Self.side)
        adw_action_row_add_prefix(ptr(row), slot)
        adw_action_row_add_suffix(ptr(row), Gtk.label("›", css: "dim-label", selectable: false))
        gtk_list_box_row_set_activatable(ptr(UnsafeMutableRawPointer(row)), 1)
        let window = context.window
        Gtk.connect(UnsafeMutableRawPointer(row), "activated") {
            Gtk.onMain { IconPicker.present(subject, over: window.widget) }
        }
        let made = Row(subject: subject, row: row, slot: slot)
        dress(made)
        rows.append(made)
        return row
    }

    private func dress(_ row: Row) {
        Gtk.removeChildren(of: row.slot)
        gtk_box_append(ptr(row.slot), BrandMarkView.slot(row.subject.look(), side: Self.side))
        adw_action_row_set_subtitle(ptr(row.row), PangoMarkdown.escape(row.subject.detail()))
    }

    /// The choices changed: every row wears its icon as it is now, where it stands.
    private func refresh() {
        for row in rows { dress(row) }
        let looks = MarkLooks.current
        gtk_widget_set_sensitive(reset, looks.isAutomatic ? 0 : 1)
        if let corner = cornerRow?.widget { adw_action_row_set_subtitle(ptr(corner), looks.corner.detail) }
        if let strip = cornerStrip?.widget {
            SettingsRows.select(MarkCorner.allCases.firstIndex(of: looks.corner) ?? 0, of: strip)
        }
    }

    var rowCount: Int { rows.count }
    var anchor: UnsafeMutablePointer<GtkWidget>? { context.window.widget }
    func subject(titled title: String) -> MarkSubject? {
        catalog.sections.flatMap(\.subjects).first { $0.title == title }
    }
}

/// The picker: what the thing wears now, large, small as a list draws it and as a face, and under it
/// every character of the app by its kind, for the icon or for the decoration in its corner. A press
/// wears it at once, everywhere.
final class IconPicker: @unchecked Sendable {
    nonisolated(unsafe) private static var open: IconPicker?

    static var current: IconPicker? { open }

    /// The place a picker opens over: any widget of the window that asked.
    static func present(_ subject: MarkSubject, over anchor: UnsafeMutablePointer<GtkWidget>?) {
        if let window = open?.window.widget { gtk_window_destroy(ptr(window)) }
        let parent = anchor.flatMap { gtk_widget_get_root($0) }.map { UnsafeMutableRawPointer($0) }
        let picker = IconPicker(subject, parent: parent)
        open = picker
        if let window = picker.window.widget { gtk_window_present(ptr(window)) }
    }

    static let cell: Int32 = 76
    static let cellMark: Int32 = 38

    let window: Gtk.WeakWidget
    private let subject: MarkSubject
    private(set) var slot = MarkSlot.icon
    private var query = ""
    private let stage = Gtk.box(GTK_ORIENTATION_HORIZONTAL, spacing: 18)
    private let shelves = Gtk.box(GTK_ORIENTATION_VERTICAL, spacing: 6)
    private let resetButton = Gtk.button(MarkLookWords.reset, css: ["flat"], onClick: {})
    private var cells: [(mark: BrandMark?, isNone: Bool, button: UnsafeMutablePointer<GtkWidget>)] = []
    private var observer: (any NSObjectProtocol)?

    private init(_ subject: MarkSubject, parent: UnsafeMutableRawPointer?) {
        self.subject = subject
        let shell = adw_window_new()!
        window = Gtk.WeakWidget(shell)
        gtk_window_set_title(ptr(shell), subject.title)
        gtk_window_set_default_size(ptr(shell), 640, 720)
        Gtk.addClass(shell, "tailscode-settings")
        if let parent {
            gtk_window_set_transient_for(ptr(shell), ptr(parent))
            gtk_window_set_modal(ptr(shell), 1)
        }
        build(shell)
        observer = NotificationCenter.default.addObserver(
            forName: MarkLookStore.didChange, object: nil, queue: nil
        ) { [weak self] _ in Gtk.onMain { [weak self] in self?.refresh() } }
        Gtk.whenGone(shell) { [weak self] in
            Gtk.onMain { [weak self] in
                guard let self else { return }
                self.observer.map(NotificationCenter.default.removeObserver)
                self.observer = nil
                if Self.open === self { Self.open = nil }
            }
        }
        Gtk.onKey(shell) { [weak self] keyval, _ in
            guard keyval == Keymap.escape else { return false }
            self?.close()
            return true
        }
        draw()
    }

    func close() {
        if let window = window.widget { gtk_window_close(ptr(window)) }
    }

    private func build(_ shell: UnsafeMutablePointer<GtkWidget>) {
        let view = adw_toolbar_view_new()!
        let header = adw_header_bar_new()!
        adw_header_bar_set_title_widget(
            op(UnsafeMutableRawPointer(header)), adw_window_title_new(subject.title, MarkLookWords.pageTitle))
        adw_header_bar_set_decoration_layout(op(UnsafeMutableRawPointer(header)), ":close")
        adw_header_bar_pack_start(op(UnsafeMutableRawPointer(header)), resetButton)
        adw_toolbar_view_add_top_bar(op(UnsafeMutableRawPointer(view)), header)
        Gtk.connect(UnsafeMutableRawPointer(resetButton), "clicked") { [weak self] in self?.choose(MarkChoice()) }

        let column = Gtk.box(GTK_ORIENTATION_VERTICAL, spacing: 14)
        Gtk.margins(column, top: 6, bottom: 0, leading: 22, trailing: 22)
        Gtk.addClass(stage, "icon-stage")
        gtk_box_append(ptr(column), stage)

        let tools = Gtk.box(GTK_ORIENTATION_HORIZONTAL, spacing: 10)
        let slots = MarkSlot.allCases
        gtk_box_append(
            ptr(tools),
            SettingsRows.segmented(options: slots.map(\.title), selected: 0) { [weak self] index in
                self?.turn(to: slots[index])
            })
        let search = gtk_search_entry_new()!
        gtk_search_entry_set_placeholder_text(op(search), MarkLookWords.searchIcons)
        gtk_widget_set_hexpand(search, 1)
        gtk_box_append(ptr(tools), search)
        gtk_box_append(ptr(column), tools)
        let bits = UInt(bitPattern: search)
        Gtk.connect(UnsafeMutableRawPointer(search), "search-changed") { [weak self] in
            guard let raw = UnsafeMutableRawPointer(bitPattern: bits) else { return }
            self?.search(Dialogs.entryText(ptr(raw)))
        }

        let scroller = gtk_scrolled_window_new()!
        gtk_scrolled_window_set_policy(op(scroller), GTK_POLICY_NEVER, GTK_POLICY_AUTOMATIC)
        gtk_widget_set_vexpand(scroller, 1)
        Gtk.margins(shelves, top: 0, bottom: 22, leading: 0, trailing: 0)
        gtk_scrolled_window_set_child(op(scroller), shelves)
        gtk_box_append(ptr(column), scroller)
        adw_toolbar_view_set_content(op(UnsafeMutableRawPointer(view)), column)
        adw_window_set_content(ptr(UnsafeMutableRawPointer(shell)), view)
    }

    func turn(to next: MarkSlot) {
        guard next != slot else { return }
        slot = next
        draw()
    }

    func search(_ text: String) {
        guard text != query else { return }
        query = text
        draw()
    }

    private var choice: MarkChoice { MarkLooks.current.choice(for: subject) }

    private func choose(_ next: MarkChoice) {
        let subject = self.subject
        MarkLookStore.update { $0.set(next, for: subject) }
    }

    /// Wears `mark`, or what the app would put there by itself.
    func pick(_ mark: BrandMark?) { choose(slot.choosing(mark, in: choice)) }

    func pickNone() {
        var next = choice
        next.badge = .none
        choose(next)
    }

    private func draw() {
        Gtk.removeChildren(of: shelves)
        cells = []
        let first = flow()
        if query.trimmingCharacters(in: .whitespaces).isEmpty {
            gtk_box_append(ptr(shelves), first)
            gtk_flow_box_append(op(first), cell(nil, isNone: false))
            if slot == .decoration { gtk_flow_box_append(op(first), cell(nil, isNone: true)) }
        }
        for shelf in MarkSlot.shelves(query) {
            let title = Gtk.label(shelf.cast.title, css: "heading", selectable: false)
            gtk_label_set_xalign(op(title), 0)
            gtk_widget_set_margin_top(title, 10)
            gtk_box_append(ptr(shelves), title)
            let flow = flow()
            for mark in shelf.marks { gtk_flow_box_append(op(flow), cell(mark, isNone: false)) }
            gtk_box_append(ptr(shelves), flow)
        }
        refresh()
    }

    private func flow() -> UnsafeMutablePointer<GtkWidget> {
        let flow = gtk_flow_box_new()!
        gtk_flow_box_set_selection_mode(op(flow), GTK_SELECTION_NONE)
        gtk_flow_box_set_homogeneous(op(flow), 1)
        gtk_flow_box_set_max_children_per_line(op(flow), 12)
        gtk_flow_box_set_min_children_per_line(op(flow), 5)
        gtk_flow_box_set_column_spacing(op(flow), 4)
        gtk_flow_box_set_row_spacing(op(flow), 4)
        return flow
    }

    private func cell(_ mark: BrandMark?, isNone: Bool) -> UnsafeMutablePointer<GtkWidget> {
        let words = mark?.character ?? (isNone ? MarkLookWords.noDecoration : MarkLookWords.automatic)
        let content = Gtk.box(GTK_ORIENTATION_VERTICAL, spacing: 5)
        gtk_widget_set_valign(content, GTK_ALIGN_CENTER)
        let figure: UnsafeMutablePointer<GtkWidget>
        if let mark {
            figure = BrandMarkView.widget(MarkLook(mark), side: Self.cellMark)
        } else if !isNone, slot == .icon, let own = subject.own {
            figure = BrandMarkView.widget(MarkLook(own), side: Self.cellMark)
        } else {
            figure = Gtk.label(isNone ? "∅" : "✦", css: "icon-cell-word", selectable: false)
            gtk_label_set_xalign(op(figure), 0.5)
            gtk_widget_set_size_request(figure, Self.cellMark, Self.cellMark)
        }
        gtk_widget_set_halign(figure, GTK_ALIGN_CENTER)
        gtk_box_append(ptr(content), figure)
        let label = Gtk.label(words, css: "icon-cell-name", selectable: false)
        gtk_label_set_ellipsize(op(label), PANGO_ELLIPSIZE_END)
        gtk_label_set_max_width_chars(op(label), 10)
        gtk_label_set_xalign(op(label), 0.5)
        gtk_widget_set_halign(label, GTK_ALIGN_CENTER)
        gtk_box_append(ptr(content), label)
        let button = gtk_button_new()!
        Gtk.addClass(button, "flat")
        Gtk.addClass(button, "icon-cell")
        gtk_widget_set_size_request(button, Self.cell, Self.cell)
        gtk_button_set_child(ptr(button), content)
        tailscode_set_accessible_label(button, words)
        Gtk.connect(UnsafeMutableRawPointer(button), "clicked") { [weak self] in
            if isNone { self?.pickNone() } else { self?.pick(mark) }
        }
        cells.append((mark, isNone, button))
        return button
    }

    /// The stage and the lit cell, as the choice stands now. A choice made as the window closes is told
    /// after its cells are gone.
    private func refresh() {
        guard window.widget != nil else { return }
        let choice = self.choice
        for cell in cells {
            let lit = cell.isNone ? choice.badge == .none : slot.isChosen(cell.mark, in: choice)
            if lit { Gtk.addClass(cell.button, "icon-cell-on") } else { Gtk.removeClass(cell.button, "icon-cell-on") }
        }
        gtk_widget_set_sensitive(resetButton, choice.isAutomatic ? 0 : 1)
        Gtk.removeChildren(of: stage)
        let look = subject.look()
        gtk_box_append(ptr(stage), BrandMarkView.slot(look, side: 96))
        let words = Gtk.box(GTK_ORIENTATION_VERTICAL, spacing: 8)
        gtk_widget_set_valign(words, GTK_ALIGN_CENTER)
        gtk_widget_set_hexpand(words, 1)
        let detail = Gtk.label(subject.detail(), css: "dim-label", wrap: true, selectable: false)
        gtk_label_set_xalign(op(detail), 0)
        let sample = Gtk.box(GTK_ORIENTATION_HORIZONTAL, spacing: 6)
        gtk_box_append(ptr(sample), BrandMarkView.slot(look, side: BrandMarkView.rowSide))
        let name = Gtk.label(subject.title, css: "heading", selectable: false)
        gtk_label_set_ellipsize(op(name), PANGO_ELLIPSIZE_END)
        gtk_box_append(ptr(sample), name)
        gtk_box_append(ptr(words), sample)
        gtk_box_append(ptr(words), detail)
        gtk_box_append(ptr(stage), words)
        let face = AgentsFace.held(size: .card)
        face.show(subject.crest(), icon: nil, settled: false, seed: "icons", finishedAt: nil)
        gtk_widget_set_valign(face.widget, GTK_ALIGN_CENTER)
        gtk_box_append(ptr(stage), face.widget)
    }

    /// A harness's hand on the page and the picker: `open:<title>`, `icon:<name>`, `corner:<name>`,
    /// `none`, `reset`, `close`, and anything else only says what stands.
    static func drive(_ argument: String) {
        let parts = argument.split(separator: ":", maxSplits: 1).map(String.init)
        let named = parts.count > 1 ? parts[1] : ""
        func pick(_ slot: MarkSlot) {
            open?.turn(to: slot)
            BrandMark.allCases.first { $0.character == named }.map { open?.pick($0) }
        }
        switch parts.first {
        case "open":
            let house = BrandMark.allCases.first { $0.company == named }.map(MarkSubject.house)
            (IconsPageState.open?.subject(titled: named) ?? house).map {
                present($0, over: IconsPageState.open?.anchor)
            }
        case "icon": pick(.icon)
        case "corner": pick(.decoration)
        case "none": open?.pickNone()
        case "reset": open?.pick(nil)
        case "close": open?.close()
        default: break
        }
        Gtk.after(300) {
            Gtk.onMain {
                FileHandle.standardOutput.write(Data("ICON \(open?.summary ?? "closed") rows=\(IconsPageState.open?.rowCount ?? -1) chosen=\(MarkLooks.current.count)\n".utf8))
            }
        }
    }

    var summary: String {
        guard let shell = window.widget else { return "gone" }
        let size = Gtk.bounds(of: stage, in: shell)
        return "\(subject.title) \(subject.detail()) slot=\(slot) cells=\(cells.count) stage=\(size.map { "\($0)" } ?? "-")"
    }
}
