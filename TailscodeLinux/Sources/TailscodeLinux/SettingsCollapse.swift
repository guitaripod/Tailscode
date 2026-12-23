import CAdw
import CGtkShim
import Foundation
import TailscodeCore

/// Every titled section of Settings folds away to its title, the way a section of the iPhone's
/// lists and a disclosure group on the Mac do: a chevron beside the title, the title itself
/// pressable, and the fold remembered per section, so a page someone reads through often keeps
/// only what they come back for open. A folded section still answers a search, and revealing a
/// row inside one opens it again.
enum SettingsCollapse {
    /// The name a folded section's rows carry while hidden, so a search still reads them.
    static let foldedName = "settings-folded"
    private static let markedName = "settings-foldable"

    /// Makes `group` foldable under `key`; a group with no title, or one already made foldable,
    /// is left as it is.
    static func make(_ group: UnsafeMutablePointer<GtkWidget>, key: String, foldedByDefault: Bool = false) {
        guard let title = adw_preferences_group_get_title(ptr(group)).map({ String(cString: $0) }), !title.isEmpty,
            gtk_widget_has_css_class(group, markedName) == 0, let body = body(of: group)
        else { return }
        Gtk.addClass(group, markedName)
        let chevron = gtk_button_new_from_icon_name("pan-down-symbolic")!
        Gtk.addClass(chevron, "flat")
        Gtk.addClass(chevron, "circular")
        Gtk.addClass(chevron, "settings-fold")
        chevron.isKeyPart(TAILSCODE_KEY_DETAIL)
        gtk_widget_set_valign(chevron, GTK_ALIGN_CENTER)
        attach(chevron, to: group)
        let folding = Fold(key: key, group: group, body: body, chevron: chevron)
        Gtk.connect(UnsafeMutableRawPointer(chevron), "clicked") { folding.toggle() }
        if let label = titleLabel(of: group, title: title) {
            Gtk.onPrimaryRelease(label) { Gtk.onMain { folding.toggle() } }
            label.isKeyPart(TAILSCODE_KEY_TWIN)
            gtk_widget_set_cursor_from_name(label, "pointer")
        }
        folds[key] = folding
        folding.set(folded: Preferences.isFolded(key, byDefault: foldedByDefault), remember: false)
    }

    /// Makes every titled group of a page foldable, keyed by the page and the group's title.
    static func makeAll(in page: UnsafeMutablePointer<GtkWidget>, prefix: String) {
        for group in groups(in: page) {
            let title = adw_preferences_group_get_title(ptr(group)).map { String(cString: $0) } ?? ""
            make(group, key: "\(prefix).\(title)")
        }
    }

    /// Opens every folded section `widget` sits inside.
    static func unfold(around widget: UnsafeMutablePointer<GtkWidget>) {
        var ancestor = gtk_widget_get_parent(widget)
        while let current = ancestor {
            if gtk_widget_has_css_class(current, markedName) != 0 {
                set(current, folded: false, remember: true)
            }
            ancestor = gtk_widget_get_parent(current)
        }
    }

    /// Folds or opens a group already made foldable, as pressing its chevron would.
    static func set(_ group: UnsafeMutablePointer<GtkWidget>, folded: Bool, remember: Bool) {
        folds.values.first(where: { $0.group == group })?.set(folded: folded, remember: remember)
    }

    /// Whether a group made foldable is folded now; nil for a group that cannot fold.
    static func folded(_ group: UnsafeMutablePointer<GtkWidget>) -> Bool? {
        folds.values.first(where: { $0.group == group })?.isFolded
    }

    static func isFolded(_ widget: UnsafeMutablePointer<GtkWidget>) -> Bool {
        gtk_widget_get_name(widget).map { String(cString: $0) } == foldedName
    }

    nonisolated(unsafe) private static var folds: [String: Fold] = [:]

    private final class Fold: @unchecked Sendable {
        let key: String
        let group: UnsafeMutablePointer<GtkWidget>
        let body: UnsafeMutablePointer<GtkWidget>
        let chevron: UnsafeMutablePointer<GtkWidget>
        private var folded = false
        var isFolded: Bool { folded }

        init(
            key: String, group: UnsafeMutablePointer<GtkWidget>, body: UnsafeMutablePointer<GtkWidget>,
            chevron: UnsafeMutablePointer<GtkWidget>
        ) {
            self.key = key
            self.group = group
            self.body = body
            self.chevron = chevron
        }

        func toggle() { set(folded: !folded, remember: true) }

        func set(folded: Bool, remember: Bool) {
            self.folded = folded
            gtk_widget_set_visible(body, folded ? 0 : 1)
            gtk_widget_set_name(body, folded ? SettingsCollapse.foldedName : "")
            gtk_button_set_icon_name(ptr(UnsafeMutableRawPointer(chevron)), folded ? "pan-end-symbolic" : "pan-down-symbolic")
            let words = folded ? Localized.text("Show this section") : Localized.text("Hide this section")
            gtk_widget_set_tooltip_text(chevron, words)
            tailscode_set_accessible_label(chevron, words)
            AgentsParts.setClass(group, "settings-section-folded", folded)
            if remember { Preferences.setFolded(key, folded) }
        }
    }

    /// Puts the chevron after whatever the group already shows beside its title.
    private static func attach(_ chevron: UnsafeMutablePointer<GtkWidget>, to group: UnsafeMutablePointer<GtkWidget>) {
        guard let existing = adw_preferences_group_get_header_suffix(ptr(UnsafeMutableRawPointer(group))) else {
            adw_preferences_group_set_header_suffix(ptr(group), chevron)
            return
        }
        g_object_ref(UnsafeMutableRawPointer(existing))
        adw_preferences_group_set_header_suffix(ptr(group), nil)
        let both = Gtk.box(GTK_ORIENTATION_HORIZONTAL, spacing: 6)
        gtk_box_append(ptr(both), existing)
        g_object_unref(UnsafeMutableRawPointer(existing))
        gtk_box_append(ptr(both), chevron)
        adw_preferences_group_set_header_suffix(ptr(group), both)
    }

    /// The part of a group below its header: the box holding its list and whatever else was added.
    private static func body(of group: UnsafeMutablePointer<GtkWidget>) -> UnsafeMutablePointer<GtkWidget>? {
        guard let list = first(gtk_list_box_get_type(), in: group) else { return nil }
        return gtk_widget_get_parent(list)
    }

    private static func titleLabel(of group: UnsafeMutablePointer<GtkWidget>, title: String) -> UnsafeMutablePointer<GtkWidget>? {
        var pending = [group]
        while !pending.isEmpty {
            let widget = pending.removeFirst()
            if SettingsSearch.isA(widget, gtk_label_get_type()),
                gtk_label_get_text(op(UnsafeMutableRawPointer(widget))).map({ String(cString: $0) }) == title
            {
                return widget
            }
            if SettingsSearch.isA(widget, gtk_list_box_get_type()) { continue }
            var child = gtk_widget_get_first_child(widget)
            while let current = child {
                pending.append(current)
                child = gtk_widget_get_next_sibling(current)
            }
        }
        return nil
    }

    private static func groups(in root: UnsafeMutablePointer<GtkWidget>) -> [UnsafeMutablePointer<GtkWidget>] {
        var found: [UnsafeMutablePointer<GtkWidget>] = []
        var pending = [root]
        while !pending.isEmpty {
            let widget = pending.removeFirst()
            if SettingsSearch.isA(widget, adw_preferences_group_get_type()) {
                found.append(widget)
                continue
            }
            var child = gtk_widget_get_first_child(widget)
            while let current = child {
                pending.append(current)
                child = gtk_widget_get_next_sibling(current)
            }
        }
        return found
    }

    private static func first(_ type: GType, in root: UnsafeMutablePointer<GtkWidget>) -> UnsafeMutablePointer<GtkWidget>? {
        var pending = [root]
        while !pending.isEmpty {
            let widget = pending.removeFirst()
            if widget != root, SettingsSearch.isA(widget, type) { return widget }
            var child = gtk_widget_get_first_child(widget)
            while let current = child {
                pending.append(current)
                child = gtk_widget_get_next_sibling(current)
            }
        }
        return nil
    }
}
