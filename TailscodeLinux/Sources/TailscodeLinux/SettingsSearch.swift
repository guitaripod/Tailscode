import CAdw
import CGtkShim
import Foundation
import TailscodeCore

/// A row of Settings a search can lead to: where it lives and the words it shows, read off the row
/// itself at the moment of the search, so a row a page adds later (a machine that answers, a
/// muted chat) is found as soon as it is drawn, and one it took away is never offered.
struct SettingsFinding: @unchecked Sendable {
    let page: SettingsPage
    let title: String
    let subtitle: String
    let group: String
    let row: UnsafeMutablePointer<GtkWidget>
}

/// Search across every page, which the preferences window used to do and a window with its own
/// sidebar has to do itself: every visible row of every page, matched on its title, its subtitle
/// and the group it sits in, every word of the query somewhere among them.
enum SettingsSearch {
    static let limit = 60

    static func rows(
        of page: SettingsPage, in root: UnsafeMutablePointer<GtkWidget>
    ) -> [SettingsFinding] {
        var found: [SettingsFinding] = []
        var pending: [(UnsafeMutablePointer<GtkWidget>, String)] = [(root, "")]
        while let (widget, group) = pending.popLast() {
            guard gtk_widget_get_visible(widget) != 0 || SettingsCollapse.isFolded(widget) else { continue }
            var inside = group
            if isA(widget, adw_preferences_group_get_type()) {
                inside = adw_preferences_group_get_title(ptr(widget)).map { String(cString: $0) } ?? ""
            }
            if isA(widget, adw_preferences_row_get_type()),
                let finding = finding(widget, page: page, group: inside)
            {
                found.append(finding)
            }
            var children: [UnsafeMutablePointer<GtkWidget>] = []
            var child = gtk_widget_get_first_child(widget)
            while let current = child {
                children.append(current)
                child = gtk_widget_get_next_sibling(current)
            }
            pending.append(contentsOf: children.reversed().map { ($0, inside) })
        }
        return found
    }

    /// The rows whose words hold every word of `query`, those whose title starts with it first and
    /// then those whose title holds it, each set in the order the pages draw them.
    static func matches(_ query: String, in findings: [SettingsFinding]) -> [SettingsFinding] {
        let words = query.split(whereSeparator: \.isWhitespace).map(String.init)
        guard !words.isEmpty else { return [] }
        let hits = findings.filter { finding in
            let haystack = "\(finding.title) \(finding.subtitle) \(finding.group)"
            return words.allSatisfy { holds(haystack, $0) }
        }
        let whole = query.trimmingCharacters(in: .whitespaces)
        func rank(_ finding: SettingsFinding) -> Int {
            if starts(finding.title, with: whole) { return 0 }
            if holds(finding.title, whole) { return 1 }
            return 2
        }
        return
            hits.enumerated()
            .sorted { (rank($0.element), $0.offset) < (rank($1.element), $1.offset) }
            .prefix(limit)
            .map(\.element)
    }

    private static func finding(
        _ row: UnsafeMutablePointer<GtkWidget>, page: SettingsPage, group: String
    ) -> SettingsFinding? {
        let title = plain(adw_preferences_row_get_title(ptr(row)).map { String(cString: $0) } ?? "")
        guard !title.isEmpty else { return nil }
        var subtitle = ""
        if isA(row, adw_action_row_get_type()) {
            subtitle = plain(adw_action_row_get_subtitle(ptr(row)).map { String(cString: $0) } ?? "")
        } else if isA(row, adw_expander_row_get_type()) {
            subtitle = plain(adw_expander_row_get_subtitle(ptr(row)).map { String(cString: $0) } ?? "")
        }
        return SettingsFinding(page: page, title: title, subtitle: subtitle, group: plain(group), row: row)
    }

    /// A row's words as a person reads them: Adwaita titles are markup, so an ampersand arrives
    /// escaped and a bold word arrives tagged.
    private static func plain(_ markup: String) -> String {
        guard markup.contains("<") || markup.contains("&") else { return markup }
        var text = markup.replacingOccurrences(of: "<[^>]+>", with: "", options: .regularExpression)
        for (entity, character) in [("&lt;", "<"), ("&gt;", ">"), ("&quot;", "\""), ("&#39;", "'"), ("&amp;", "&")] {
            text = text.replacingOccurrences(of: entity, with: character)
        }
        return text
    }

    private static func holds(_ text: String, _ word: String) -> Bool {
        text.range(of: word, options: [.caseInsensitive, .diacriticInsensitive]) != nil
    }

    private static func starts(_ text: String, with prefix: String) -> Bool {
        text.range(of: prefix, options: [.caseInsensitive, .diacriticInsensitive, .anchored]) != nil
    }

    static func isA(_ widget: UnsafeMutablePointer<GtkWidget>, _ type: GType) -> Bool {
        let instance = UnsafeMutableRawPointer(widget).assumingMemoryBound(to: GTypeInstance.self)
        return g_type_check_instance_is_a(instance, type) != 0
    }
}
