import CAdw
import CGtkShim
import Foundation
import TailscodeCore

/// What the Settings window is made of: a sidebar that names every page by its tile, the page
/// itself under a header that wears the same tile, and one search across all of them. It is the
/// shape the iPhone's, the Mac's and Plasma's own settings share, which a switcher of eight grey
/// glyphs squeezed under the rows never was: a page is found by its colour before its name is read.
///
/// The shell is the window's content and nothing more, so a self-test can build one, drive it and
/// read it back without a window on any screen.
final class SettingsShell: @unchecked Sendable {
    let root: UnsafeMutablePointer<GtkWidget>
    let searchEntry: UnsafeMutablePointer<GtkWidget>
    private let toasts: UnsafeMutablePointer<GtkWidget>
    private let sidebar: UnsafeMutablePointer<GtkWidget>
    private let stack: UnsafeMutablePointer<GtkWidget>
    private let content: UnsafeMutablePointer<GtkWidget>
    private let contentPage: UnsafeMutablePointer<AdwNavigationPage>
    private let headerTile: UnsafeMutablePointer<GtkWidget>
    private let headerTitle: UnsafeMutablePointer<GtkWidget>
    private let results: UnsafeMutablePointer<GtkWidget>
    private var resultGroups: [UnsafeMutablePointer<GtkWidget>] = []
    private var pages: [(page: SettingsPage, widget: UnsafeMutablePointer<GtkWidget>)] = []
    private var sidebarRows: [UnsafeMutablePointer<GtkWidget>] = []
    private var choosing = false
    private(set) var current: SettingsPage
    private(set) var shownFindings: [SettingsFinding] = []

    var onPageShown: (@Sendable (SettingsPage) -> Void)?

    static let searchName = "search"

    init(context: SettingsContext, page: SettingsPage) {
        current = page
        searchEntry = gtk_search_entry_new()!
        sidebar = gtk_list_box_new()!
        stack = gtk_stack_new()!
        content = adw_toolbar_view_new()!
        headerTile = Gtk.box(GTK_ORIENTATION_HORIZONTAL, spacing: 0)
        headerTitle = Gtk.label(page.title, css: "settings-page-title", selectable: false)
        results = adw_preferences_page_new()!
        toasts = adw_toast_overlay_new()!
        let split = adw_navigation_split_view_new()!
        let sidebarPage = adw_navigation_page_new(Self.sidebarColumn(sidebar, search: searchEntry), Localized.text("Settings"))!
        contentPage = adw_navigation_page_new(content, page.title)!
        root = toasts

        buildSidebar()
        buildContent(context)
        adw_navigation_split_view_set_sidebar(op(UnsafeMutableRawPointer(split)), sidebarPage)
        adw_navigation_split_view_set_content(op(UnsafeMutableRawPointer(split)), contentPage)
        adw_navigation_split_view_set_min_sidebar_width(op(UnsafeMutableRawPointer(split)), 210)
        adw_navigation_split_view_set_max_sidebar_width(op(UnsafeMutableRawPointer(split)), 264)
        adw_navigation_split_view_set_sidebar_width_fraction(op(UnsafeMutableRawPointer(split)), 0.26)
        adw_toast_overlay_set_child(op(UnsafeMutableRawPointer(toasts)), split)
        listen()
        lend(context)
        show(page)
    }

    /// Hands the pages a way to speak at the foot of the window, which only the shell has.
    private func lend(_ context: SettingsContext) {
        context.toast = { [weak self] words in
            guard let self else { return }
            let shell = self
            Gtk.onMain { shell.toast(words) }
        }
    }

    /// Ties the shell to the window it fills: typing anywhere that is not a field starts a search,
    /// as it did in the preferences window, Ctrl+F goes to the field, and Escape closes the window.
    func attach(to window: UnsafeMutablePointer<GtkWidget>) {
        gtk_search_entry_set_key_capture_widget(op(UnsafeMutableRawPointer(searchEntry)), window)
        let search = Gtk.WeakWidget(searchEntry)
        Gtk.onKey(window) { keyval, state in
            let control = state & GDK_CONTROL_MASK.rawValue != 0
            guard control, keyval == UInt32(GDK_KEY_f) || keyval == UInt32(GDK_KEY_F),
                let entry = search.widget
            else { return false }
            gtk_widget_grab_focus(entry)
            return true
        }
        let shortcuts = gtk_shortcut_controller_new()!
        let close = gtk_shortcut_new(
            gtk_keyval_trigger_new(guint(GDK_KEY_Escape), GdkModifierType(rawValue: 0)),
            gtk_named_action_new("window.close"))
        gtk_shortcut_controller_add_shortcut(op(UnsafeMutableRawPointer(shortcuts)), close)
        gtk_widget_add_controller(window, op(UnsafeMutableRawPointer(shortcuts)))
        if let row = sidebarRow(current) { gtk_widget_grab_focus(row) }
    }

    /// Puts `page` on screen and lights its row; a search in progress gives way to it.
    func show(_ page: SettingsPage) {
        current = page
        if !query.isEmpty { gtk_editable_set_text(op(UnsafeMutableRawPointer(searchEntry)), "") }
        gtk_stack_set_visible_child_name(op(UnsafeMutableRawPointer(stack)), page.rawValue)
        title(page.title, icon: page.icon, hue: page.hue)
        SettingsTile.wear(page.hue, on: content)
        select(page)
        onPageShown?(page)
    }

    /// Runs a search as typing into the field would, and answers what it shows.
    @discardableResult
    func search(_ text: String) -> [SettingsFinding] {
        gtk_editable_set_text(op(UnsafeMutableRawPointer(searchEntry)), text)
        searchChanged()
        return shownFindings
    }

    /// Opens the page a found row is on and brings the row to the eye: scrolled to, focused, and
    /// lit for a moment so it is the first thing seen. A row inside a closed expander opens it.
    func reveal(_ finding: SettingsFinding) {
        show(finding.page)
        guard let widget = pages.first(where: { $0.page == finding.page })?.widget,
            SettingsSearch.rows(of: finding.page, in: widget).contains(where: { $0.row == finding.row })
        else { return }
        var ancestor = gtk_widget_get_parent(finding.row)
        while let current = ancestor, current != widget {
            if SettingsSearch.isA(current, adw_expander_row_get_type()) {
                adw_expander_row_set_expanded(ptr(current), 1)
            }
            ancestor = gtk_widget_get_parent(current)
        }
        let row = Gtk.WeakWidget(finding.row)
        Gtk.after(90) {
            guard let held = row.widget else { return }
            gtk_widget_grab_focus(held)
            Gtk.addClass(held, "settings-found")
            Gtk.after(1500) {
                guard let held = row.widget else { return }
                Gtk.removeClass(held, "settings-found")
            }
        }
    }

    func toast(_ words: String) {
        guard let toast = adw_toast_new(words) else { return }
        adw_toast_overlay_add_toast(op(UnsafeMutableRawPointer(toasts)), toast)
    }

    var sidebarRowCount: Int { sidebarRows.count }

    var visibleChildName: String {
        gtk_stack_get_visible_child_name(op(UnsafeMutableRawPointer(stack))).map { String(cString: $0) } ?? ""
    }

    func sidebarRow(_ page: SettingsPage) -> UnsafeMutablePointer<GtkWidget>? {
        SettingsPage.allCases.firstIndex(of: page).flatMap { sidebarRows.indices.contains($0) ? sidebarRows[$0] : nil }
    }

    func pageWidget(_ page: SettingsPage) -> UnsafeMutablePointer<GtkWidget>? {
        pages.first(where: { $0.page == page })?.widget
    }

    var contentWidget: UnsafeMutablePointer<GtkWidget> { content }

    private var query: String {
        gtk_editable_get_text(op(UnsafeMutableRawPointer(searchEntry))).map { String(cString: $0) } ?? ""
    }

    private static func sidebarColumn(
        _ list: UnsafeMutablePointer<GtkWidget>, search: UnsafeMutablePointer<GtkWidget>
    ) -> UnsafeMutablePointer<GtkWidget> {
        let view = adw_toolbar_view_new()!
        Gtk.addClass(view, "settings-sidebar")
        let header = adw_header_bar_new()!
        adw_header_bar_set_title_widget(
            op(UnsafeMutableRawPointer(header)), adw_window_title_new(Localized.text("Settings"), nil))
        adw_toolbar_view_add_top_bar(op(UnsafeMutableRawPointer(view)), header)

        let column = Gtk.box(GTK_ORIENTATION_VERTICAL, spacing: 0)
        gtk_search_entry_set_placeholder_text(op(UnsafeMutableRawPointer(search)), Localized.text("Search settings"))
        Gtk.addClass(search, "settings-search")
        gtk_box_append(ptr(column), search)
        let scroller = gtk_scrolled_window_new()!
        gtk_scrolled_window_set_policy(op(UnsafeMutableRawPointer(scroller)), GTK_POLICY_NEVER, GTK_POLICY_AUTOMATIC)
        gtk_widget_set_vexpand(scroller, 1)
        gtk_scrolled_window_set_child(op(UnsafeMutableRawPointer(scroller)), list)
        gtk_box_append(ptr(column), scroller)
        adw_toolbar_view_set_content(op(UnsafeMutableRawPointer(view)), column)
        return view
    }

    private func buildSidebar() {
        Gtk.addClass(sidebar, "navigation-sidebar")
        gtk_list_box_set_selection_mode(op(UnsafeMutableRawPointer(sidebar)), GTK_SELECTION_SINGLE)
        for page in SettingsPage.allCases {
            let line = Gtk.box(GTK_ORIENTATION_HORIZONTAL, spacing: 12)
            gtk_box_append(ptr(line), SettingsTile.make(page, size: .sidebar))
            let name = Gtk.label(page.title, css: "settings-sidebar-name", selectable: false)
            gtk_label_set_ellipsize(op(UnsafeMutableRawPointer(name)), PANGO_ELLIPSIZE_END)
            gtk_label_set_xalign(op(UnsafeMutableRawPointer(name)), 0)
            gtk_widget_set_hexpand(name, 1)
            gtk_box_append(ptr(line), name)
            let row = gtk_list_box_row_new()!
            gtk_list_box_row_set_child(ptr(row), line)
            Gtk.addClass(row, page.hue.cssClass)
            gtk_widget_set_name(row, "settings-sidebar-\(page.rawValue)")
            gtk_list_box_append(op(UnsafeMutableRawPointer(sidebar)), row)
            sidebarRows.append(row)
        }
    }

    private func buildContent(_ context: SettingsContext) {
        Gtk.addClass(content, "settings-content")
        let header = adw_header_bar_new()!
        Gtk.addClass(header, "settings-content-header")
        let title = Gtk.box(GTK_ORIENTATION_HORIZONTAL, spacing: 10)
        gtk_box_append(ptr(title), headerTile)
        gtk_box_append(ptr(title), headerTitle)
        adw_header_bar_set_title_widget(op(UnsafeMutableRawPointer(header)), title)
        adw_toolbar_view_add_top_bar(op(UnsafeMutableRawPointer(content)), header)

        gtk_stack_set_transition_type(op(UnsafeMutableRawPointer(stack)), GTK_STACK_TRANSITION_TYPE_CROSSFADE)
        gtk_stack_set_transition_duration(op(UnsafeMutableRawPointer(stack)), 140)
        for page in SettingsPage.allCases {
            let widget = page.build(context)
            gtk_stack_add_named(op(UnsafeMutableRawPointer(stack)), widget, page.rawValue)
            pages.append((page, widget))
        }
        Gtk.addClass(results, "settings-results")
        gtk_stack_add_named(op(UnsafeMutableRawPointer(stack)), results, Self.searchName)
        adw_toolbar_view_set_content(op(UnsafeMutableRawPointer(content)), stack)
    }

    private func listen() {
        Gtk.connect(UnsafeMutableRawPointer(sidebar), "selected-rows-changed") { [weak self] in
            self?.selectionChanged()
        }
        Gtk.connect(UnsafeMutableRawPointer(searchEntry), "search-changed") { [weak self] in
            self?.searchChanged()
        }
        Gtk.connect(UnsafeMutableRawPointer(searchEntry), "stop-search") { [weak self] in
            guard let self else { return }
            gtk_editable_set_text(op(UnsafeMutableRawPointer(self.searchEntry)), "")
        }
        Gtk.connect(UnsafeMutableRawPointer(searchEntry), "activate") { [weak self] in
            guard let self, let first = self.shownFindings.first else { return }
            self.reveal(first)
        }
    }

    private func selectionChanged() {
        guard !choosing,
            let row = gtk_list_box_get_selected_row(op(UnsafeMutableRawPointer(sidebar)))
        else { return }
        let index = Int(gtk_list_box_row_get_index(row))
        guard SettingsPage.allCases.indices.contains(index) else { return }
        show(SettingsPage.allCases[index])
    }

    private func select(_ page: SettingsPage) {
        choosing = true
        defer { choosing = false }
        guard let row = sidebarRow(page) else { return }
        gtk_list_box_select_row(op(UnsafeMutableRawPointer(sidebar)), ptr(row))
    }

    private func title(_ words: String, icon: String, hue: SettingsHue) {
        Gtk.removeChildren(of: headerTile)
        gtk_box_append(ptr(headerTile), SettingsTile.make(icon: icon, hue: hue, size: .header))
        gtk_label_set_text(op(UnsafeMutableRawPointer(headerTitle)), words)
        adw_navigation_page_set_title(contentPage, words)
    }

    private func searchChanged() {
        let text = query.trimmingCharacters(in: .whitespaces)
        guard !text.isEmpty else {
            shownFindings = []
            gtk_stack_set_visible_child_name(op(UnsafeMutableRawPointer(stack)), current.rawValue)
            title(current.title, icon: current.icon, hue: current.hue)
            SettingsTile.wear(current.hue, on: content)
            select(current)
            return
        }
        let everything = pages.flatMap { SettingsSearch.rows(of: $0.page, in: $0.widget) }
        shownFindings = SettingsSearch.matches(text, in: everything)
        fillResults(shownFindings, query: text)
        gtk_stack_set_visible_child_name(op(UnsafeMutableRawPointer(stack)), Self.searchName)
        title(Localized.text("Search"), icon: "system-search-symbolic", hue: .neutral)
        SettingsTile.wear(nil, on: content)
        choosing = true
        gtk_list_box_unselect_all(op(UnsafeMutableRawPointer(sidebar)))
        choosing = false
    }

    /// The results as their own page: one group per page they were found on, in the sidebar's
    /// order, each row wearing its page's tile and saying which group it sits in.
    private func fillResults(_ findings: [SettingsFinding], query: String) {
        for group in resultGroups { adw_preferences_page_remove(ptr(results), ptr(group)) }
        resultGroups = []
        guard !findings.isEmpty else {
            let group = adw_preferences_group_new()!
            let note = adw_action_row_new()!
            adw_preferences_row_set_use_markup(ptr(note), 0)
            adw_preferences_row_set_title(ptr(note), Localized.text("No settings match \"%@\"", query))
            gtk_list_box_row_set_activatable(ptr(note), 0)
            Gtk.addClass(note, "dim-label")
            adw_preferences_group_add(ptr(group), note)
            adw_preferences_page_add(ptr(results), ptr(group))
            resultGroups.append(group)
            return
        }
        for page in SettingsPage.allCases {
            let found = findings.filter { $0.page == page }
            guard !found.isEmpty else { continue }
            let group = adw_preferences_group_new()!
            adw_preferences_group_set_title(ptr(group), page.title)
            Gtk.addClass(group, page.hue.cssClass)
            for finding in found {
                adw_preferences_group_add(ptr(group), resultRow(finding))
            }
            adw_preferences_page_add(ptr(results), ptr(group))
            resultGroups.append(group)
        }
    }

    private func resultRow(_ finding: SettingsFinding) -> UnsafeMutablePointer<GtkWidget> {
        let row = adw_action_row_new()!
        adw_preferences_row_set_use_markup(ptr(row), 0)
        adw_preferences_row_set_title(ptr(row), finding.title)
        let place = finding.group.isEmpty ? finding.subtitle : finding.group
        if !place.isEmpty { adw_action_row_set_subtitle(ptr(row), place) }
        adw_action_row_set_subtitle_lines(ptr(row), 1)
        adw_action_row_add_prefix(ptr(row), SettingsTile.make(finding.page, size: .result))
        gtk_list_box_row_set_activatable(ptr(row), 1)
        Gtk.connect(UnsafeMutableRawPointer(row), "activated") { [weak self] in
            guard let self else { return }
            let shell = self
            Gtk.onMain { shell.reveal(finding) }
        }
        return row
    }
}
