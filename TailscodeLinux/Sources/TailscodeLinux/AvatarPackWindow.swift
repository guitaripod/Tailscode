import CAdw
import CGtkShim
import CodingAgentKit
import Foundation
import TailscodeCore

/// A pack: a few of its avatars on a stage, each burning at a level of its own, the button that dresses every model
/// in it at once, and all of them by their shelf. A press on one opens its page (`AvatarBoard`) over this one.
final class AvatarPackWindow: @unchecked Sendable {
    private(set) nonisolated(unsafe) static var current: AvatarPackWindow?

    /// - Parameters:
    ///   - catalog: What an avatar can be given to, as the Avatars page lists it.
    ///   - anchor: Any widget of the window that asked.
    static func present(_ pack: AvatarPack, catalog: MarkCatalog?, over anchor: UnsafeMutablePointer<GtkWidget>?) {
        if let window = current?.window.widget { gtk_window_destroy(ptr(window)) }
        let parent = anchor.flatMap { gtk_widget_get_root($0) }.map { UnsafeMutableRawPointer($0) }
        let made = AvatarPackWindow(pack, catalog: catalog ?? MarkCatalog(models: [], agents: AgentType.allCases), parent: parent)
        current = made
        if let window = made.window.widget { gtk_window_present(ptr(window)) }
    }

    /// The tallest on the stage.
    private static let tallest = 118.0
    private static let cellMark: Int32 = 60

    let window: Gtk.WeakWidget
    private let pack: AvatarPack
    private let catalog: MarkCatalog
    private let navigation = adw_navigation_view_new()!
    private let wear = Gtk.button("", css: ["pill"], onClick: {})
    private var cells: [(avatar: BrandMark, button: UnsafeMutablePointer<GtkWidget>, worn: UnsafeMutablePointer<GtkWidget>)] = []
    private var observer: (any NSObjectProtocol)?
    private(set) var board: AvatarBoard?

    private init(_ pack: AvatarPack, catalog: MarkCatalog, parent: UnsafeMutableRawPointer?) {
        self.pack = pack
        self.catalog = catalog
        let shell = adw_window_new()!
        window = Gtk.WeakWidget(shell)
        gtk_window_set_title(ptr(shell), pack.title)
        gtk_window_set_default_size(ptr(shell), 640, 760)
        Gtk.addClass(shell, "tailscode-settings")
        if let parent {
            gtk_window_set_transient_for(ptr(shell), ptr(parent))
            gtk_window_set_modal(ptr(shell), 1)
        }
        build()
        adw_window_set_content(ptr(UnsafeMutableRawPointer(shell)), navigation)
        observer = NotificationCenter.default.addObserver(
            forName: MarkLookStore.didChange, object: nil, queue: nil
        ) { [weak self] _ in Gtk.onMain { [weak self] in self?.refresh() } }
        Gtk.whenGone(shell) { [weak self] in
            Gtk.onMain { [weak self] in
                guard let self else { return }
                self.observer.map(NotificationCenter.default.removeObserver)
                self.observer = nil
                if Self.current === self { Self.current = nil }
            }
        }
        Gtk.onKey(shell) { [weak self] keyval, _ in
            guard keyval == Keymap.escape else { return false }
            self?.back()
            return true
        }
        refresh()
    }

    func close() {
        if let window = window.widget { gtk_window_close(ptr(window)) }
    }

    /// Escape: from an avatar to its pack, and from the pack out.
    private func back() {
        if board == nil { close() } else { adw_navigation_view_pop(op(navigation)) }
    }

    /// A page of the window under a header of its own, scrolled where it is taller than the window.
    private func page(_ title: String, subtitle: String, _ column: UnsafeMutablePointer<GtkWidget>) -> UnsafeMutablePointer<GtkWidget> {
        let header = adw_header_bar_new()!
        adw_header_bar_set_title_widget(op(header), adw_window_title_new(title, subtitle))
        adw_header_bar_set_decoration_layout(op(header), ":close")
        let scroller = gtk_scrolled_window_new()!
        gtk_scrolled_window_set_policy(op(scroller), GTK_POLICY_NEVER, GTK_POLICY_AUTOMATIC)
        gtk_widget_set_vexpand(scroller, 1)
        gtk_scrolled_window_set_child(op(scroller), column)
        let view = adw_toolbar_view_new()!
        adw_toolbar_view_add_top_bar(op(view), header)
        adw_toolbar_view_set_content(op(view), scroller)
        return UnsafeMutableRawPointer(adw_navigation_page_new(view, title)!).assumingMemoryBound(to: GtkWidget.self)
    }

    private func build() {
        let column = Gtk.box(GTK_ORIENTATION_VERTICAL, spacing: 14)
        Gtk.margins(column, top: 6, bottom: 26, leading: 22, trailing: 22)
        gtk_box_append(ptr(column), stage())

        let detail = Gtk.label(pack.detail, wrap: true, selectable: false)
        let promise = Gtk.label(AvatarWords.setDetail, css: "dim-label", wrap: true, selectable: false)
        for label in [detail, promise] {
            gtk_label_set_xalign(op(label), 0.5)
            gtk_label_set_justify(op(label), GTK_JUSTIFY_CENTER)
            gtk_label_set_max_width_chars(op(label), 46)
        }
        gtk_box_append(ptr(column), detail)
        gtk_widget_set_halign(wear, GTK_ALIGN_CENTER)
        Gtk.connect(UnsafeMutableRawPointer(wear), "clicked") { [weak self] in self?.wearSet() }
        gtk_box_append(ptr(column), wear)
        gtk_box_append(ptr(column), promise)

        for shelf in pack.shelves {
            let title = Gtk.label(shelf.title, css: "heading", selectable: false)
            gtk_widget_set_margin_top(title, 12)
            gtk_box_append(ptr(column), title)
            let row = Gtk.box(GTK_ORIENTATION_HORIZONTAL, spacing: 6)
            gtk_box_set_homogeneous(ptr(row), 1)
            for avatar in shelf.avatars { gtk_box_append(ptr(row), cell(avatar)) }
            gtk_box_append(ptr(column), row)
        }
        let front = page(pack.title, subtitle: MarkLookWords.pageTitle, column)
        adw_navigation_view_push(op(navigation), ptr(front))
    }

    private func stage() -> UnsafeMutablePointer<GtkWidget> {
        let stage = Gtk.box(GTK_ORIENTATION_HORIZONTAL, spacing: 6)
        Gtk.addClass(stage, "avatar-stage")
        gtk_widget_set_halign(stage, GTK_ALIGN_FILL)
        let line = Gtk.box(GTK_ORIENTATION_HORIZONTAL, spacing: 10)
        gtk_widget_set_halign(line, GTK_ALIGN_CENTER)
        gtk_widget_set_hexpand(line, 1)
        for stand in pack.podium {
            let face = AgentsFace.held(size: .shown((Self.tallest * stand.share).rounded()), power: AvatarBoard.power)
            face.show(
                .showing(stand.avatar, at: stand.tier), icon: nil, settled: false,
                seed: stand.avatar.rawValue, finishedAt: nil)
            gtk_widget_set_valign(face.widget, GTK_ALIGN_END)
            gtk_box_append(ptr(line), face.widget)
        }
        gtk_box_append(ptr(stage), line)
        return stage
    }

    private func cell(_ avatar: BrandMark) -> UnsafeMutablePointer<GtkWidget> {
        let content = Gtk.box(GTK_ORIENTATION_VERTICAL, spacing: 4)
        let figure = BrandMarkView.widget(MarkLook(avatar), side: Self.cellMark)
        gtk_widget_set_halign(figure, GTK_ALIGN_CENTER)
        gtk_box_append(ptr(content), figure)
        let name = Gtk.label(avatar.character, css: "icon-cell-name", selectable: false)
        let worn = Gtk.label("", css: "avatar-cell-worn", selectable: false)
        for label in [name, worn] {
            gtk_label_set_ellipsize(op(label), PANGO_ELLIPSIZE_END)
            gtk_label_set_max_width_chars(op(label), 11)
            gtk_label_set_xalign(op(label), 0.5)
            gtk_box_append(ptr(content), label)
        }
        let button = gtk_button_new()!
        Gtk.addClass(button, "flat")
        Gtk.addClass(button, "icon-cell")
        gtk_button_set_child(ptr(button), content)
        tailscode_set_accessible_label(button, avatar.character)
        Gtk.connect(UnsafeMutableRawPointer(button), "clicked") { [weak self] in
            Gtk.onMain { [weak self] in self?.open(avatar) }
        }
        cells.append((avatar, button, worn))
        return button
    }

    /// Every model wears the pack, or none does where it was worn already.
    func wearSet() {
        let pack = self.pack
        MarkLookStore.update { $0.pack = $0.pack == pack ? nil : pack }
    }

    /// Opens an avatar's page over the pack.
    func open(_ avatar: BrandMark) {
        if board != nil { adw_navigation_view_pop(op(navigation)) }
        let made = AvatarBoard(avatar, catalog: catalog)
        let pushed = page(avatar.character, subtitle: pack.title, made.widget)
        board = made
        Gtk.connect(UnsafeMutableRawPointer(pushed), "hidden") { [weak self, weak made] in
            Gtk.onMain { [weak self, weak made] in
                guard let self, let made, self.board === made else { return }
                self.board = nil
            }
        }
        adw_navigation_view_push(op(navigation), ptr(pushed))
    }

    func climb(to tier: PowerTier) { board?.climb(to: tier) }

    func give(toTitled title: String) {
        catalog.sections.flatMap(\.subjects).first { $0.title == title }.map { board?.toggle($0) }
    }

    private func refresh() {
        guard window.widget != nil else { return }
        let looks = MarkLooks.current
        let isWorn = pack.isWorn(in: looks)
        gtk_button_set_label(ptr(wear), isWorn ? AvatarWords.takeOff : AvatarWords.wearSet)
        if isWorn { Gtk.removeClass(wear, "suggested-action") } else { Gtk.addClass(wear, "suggested-action") }
        for cell in cells {
            let worn = AvatarWearers.summary(of: cell.avatar, in: catalog, looks: looks)
            gtk_label_set_text(op(cell.worn), worn ?? "")
            gtk_widget_set_opacity(cell.worn, worn == nil ? 0 : 1)
        }
        board?.refresh()
    }

    var summary: String {
        "\(pack.rawValue) worn=\(pack.isWorn()) cells=\(cells.count) board=\(board?.summary ?? "-")"
    }
}

/// One avatar: its face at the level the person presses, all five levels under it, and everything it can be given
/// to, with a check on what wears it now. It is the picker the other way round.
final class AvatarBoard: @unchecked Sendable {
    /// Power as it is drawn where nobody turned it down, since this page is there to show it.
    static var power: Power { PowerBoard.dressed(in: .named(Power.current.setting.style)) }

    private struct Row {
        let subject: MarkSubject
        let row: UnsafeMutablePointer<GtkWidget>
        let check: UnsafeMutablePointer<GtkWidget>
        let slot: UnsafeMutablePointer<GtkWidget>
    }

    /// The most rows a search draws.
    private static let most = 60

    let widget = Gtk.box(GTK_ORIENTATION_VERTICAL, spacing: 14)
    private let avatar: BrandMark
    private let wearers: AvatarWearers
    private let face = AgentsFace(size: .shown(132), power: AvatarBoard.power)
    private let host = Gtk.box(GTK_ORIENTATION_VERTICAL, spacing: 20)
    private var levels: [(tier: PowerTier, button: UnsafeMutablePointer<GtkWidget>)] = []
    private var rows: [Row] = []
    private var query = ""
    private var tier = PowerTier.top

    init(_ avatar: BrandMark, catalog: MarkCatalog) {
        self.avatar = avatar
        wearers = AvatarWearers(avatar, catalog: catalog)
        Gtk.margins(widget, top: 6, bottom: 26, leading: 22, trailing: 22)
        g_object_set_data_full(
            ptr(widget), "avatar-board", Unmanaged.passRetained(self).toOpaque(),
            { raw in raw.map { Unmanaged<AvatarBoard>.fromOpaque($0).release() } })
        buildStage()
        buildSearch()
        gtk_box_append(ptr(widget), host)
        draw()
    }

    private func buildStage() {
        let stage = Gtk.box(GTK_ORIENTATION_VERTICAL, spacing: 18)
        Gtk.addClass(stage, "avatar-stage")
        gtk_widget_set_halign(face.widget, GTK_ALIGN_CENTER)
        gtk_box_append(ptr(stage), face.widget)
        let strip = Gtk.box(GTK_ORIENTATION_HORIZONTAL, spacing: 6)
        gtk_box_set_homogeneous(ptr(strip), 1)
        gtk_widget_set_hexpand(strip, 1)
        for tier in PowerTier.lit {
            let content = Gtk.box(GTK_ORIENTATION_VERTICAL, spacing: 8)
            let small = AgentsFace.held(size: .shown(40), power: Self.power)
            small.show(.showing(avatar, at: tier), icon: nil, settled: false, seed: "\(avatar.rawValue)\(tier.rawValue)", finishedAt: nil)
            gtk_widget_set_halign(small.widget, GTK_ALIGN_CENTER)
            gtk_widget_set_margin_top(small.widget, 10)
            gtk_box_append(ptr(content), small.widget)
            let words = Self.title(tier)
            let name = Gtk.label(words, css: "icon-cell-name", selectable: false)
            gtk_label_set_xalign(op(name), 0.5)
            gtk_box_append(ptr(content), name)
            let button = gtk_button_new()!
            Gtk.addClass(button, "flat")
            Gtk.addClass(button, "icon-cell")
            gtk_button_set_child(ptr(button), content)
            tailscode_set_accessible_label(button, words)
            Gtk.connect(UnsafeMutableRawPointer(button), "clicked") { [weak self] in self?.climb(to: tier) }
            gtk_box_append(ptr(strip), button)
            levels.append((tier, button))
        }
        gtk_box_append(ptr(stage), strip)
        gtk_box_append(ptr(widget), stage)
        climb(to: tier)
    }

    private func buildSearch() {
        let words = Gtk.label(AvatarWords.giveTo, css: "dim-label", wrap: true, selectable: false)
        gtk_box_append(ptr(widget), words)
        let search = gtk_search_entry_new()!
        gtk_search_entry_set_placeholder_text(op(search), AvatarWords.searchWearers)
        gtk_box_append(ptr(widget), search)
        let bits = UInt(bitPattern: search)
        Gtk.connect(UnsafeMutableRawPointer(search), "search-changed") { [weak self] in
            guard let raw = UnsafeMutableRawPointer(bitPattern: bits) else { return }
            self?.search(Dialogs.entryText(ptr(raw)))
        }
    }

    private static func title(_ tier: PowerTier) -> String { power.setting.style(of: .names).title(tier) ?? "" }

    /// The face takes the level, transforming where it is a climb.
    func climb(to next: PowerTier) {
        tier = next
        face.show(.showing(avatar, at: next), icon: nil, settled: false, seed: avatar.rawValue, finishedAt: nil)
        for level in levels {
            if level.tier == next { Gtk.addClass(level.button, "icon-cell-on") } else { Gtk.removeClass(level.button, "icon-cell-on") }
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
        let searching = !query.trimmingCharacters(in: .whitespaces).isEmpty
        var left = searching ? Self.most : .max
        for section in wearers.sections(query) where left > 0 {
            let group = adw_preferences_group_new()!
            if section.id.hasPrefix("models:"), !searching {
                adw_preferences_group_add(ptr(group), AvatarsPageState.folded(section) { [weak self] in self?.row($0) })
            } else {
                adw_preferences_group_set_title(ptr(group), PangoMarkdown.escape(section.title))
                if let footer = section.footer { adw_preferences_group_set_description(ptr(group), footer) }
                for subject in section.subjects.prefix(left) { adw_preferences_group_add(ptr(group), row(subject)) }
                left -= section.subjects.count
            }
            gtk_box_append(ptr(host), group)
        }
    }

    private func row(_ subject: MarkSubject) -> UnsafeMutablePointer<GtkWidget> {
        let row = adw_action_row_new()!
        adw_preferences_row_set_title(ptr(row), PangoMarkdown.escape(subject.title))
        let slot = Gtk.box(GTK_ORIENTATION_HORIZONTAL, spacing: 0)
        gtk_widget_set_valign(slot, GTK_ALIGN_CENTER)
        gtk_widget_set_size_request(slot, AvatarsPageState.side, AvatarsPageState.side)
        adw_action_row_add_prefix(ptr(row), slot)
        let check = Gtk.label("✓", css: "avatar-check", selectable: false)
        adw_action_row_add_suffix(ptr(row), check)
        gtk_list_box_row_set_activatable(ptr(UnsafeMutableRawPointer(row)), 1)
        Gtk.connect(UnsafeMutableRawPointer(row), "activated") { [weak self] in
            Gtk.onMain { [weak self] in self?.toggle(subject) }
        }
        let made = Row(subject: subject, row: row, check: check, slot: slot)
        dress(made)
        rows.append(made)
        return row
    }

    func toggle(_ subject: MarkSubject) {
        let wearers = self.wearers
        MarkLookStore.update { wearers.toggle(subject, in: &$0) }
    }

    private func dress(_ row: Row) {
        let looks = MarkLooks.current
        let standing = wearers.standing(row.subject, looks: looks)
        Gtk.removeChildren(of: row.slot)
        gtk_box_append(ptr(row.slot), BrandMarkView.slot(row.subject.look(in: looks), side: AvatarsPageState.side))
        adw_action_row_set_subtitle(ptr(row.row), PangoMarkdown.escape(AvatarWords.standing(standing, row.subject, looks: looks)))
        gtk_widget_set_opacity(row.check, standing == .no ? 0 : standing == .follows ? 0.45 : 1)
        tailscode_set_accessible_label(
            row.row, standing == .no ? row.subject.title : "\(row.subject.title), \(AvatarWords.worn)")
    }

    /// The choices changed: each row says what it wears now, where it stands, so nothing moves under the hand.
    func refresh() {
        for row in rows { dress(row) }
    }

    var summary: String {
        "\(avatar.rawValue) tier=\(tier.rawValue) rows=\(rows.count) worn=\(rows.filter { wearers.standing($0.subject) != .no }.count)"
    }
}
