import CAdw
import CGtkShim
import Foundation
import TailscodeCore

/// What a part of the app is for and what it cannot do: a question mark on the part's own window,
/// and every part together on a page of Settings.
enum FeatureGuideView {
    /// The parts this desktop has, group by group.
    static var groups: [(title: String, areas: [FeatureArea])] {
        FeatureArea.Group.allCases.map { group in
            (
                group.title,
                FeatureGuide.areas(in: group, distribution: .direct, evidence: ParityManifest.evidence(for:))
            )
        }.filter { !$0.areas.isEmpty }
    }

    /// The help button of a window, whose popover is built on every opening.
    /// - Parameter area: asked at the press, for a window whose page changes under one bar. With no
    ///   answer the press opens the page that has every part.
    static func button(_ area: @escaping @Sendable () -> FeatureArea?) -> UnsafeMutablePointer<GtkWidget> {
        let button = gtk_menu_button_new()!
        gtk_menu_button_set_icon_name(op(button), AppIcon.guide.name)
        Gtk.addClass(button, "flat")
        gtk_widget_set_valign(button, GTK_ALIGN_CENTER)
        tailscode_set_accessible_label(button, FeatureGuide.title)
        Tip.set(button, FeatureGuide.title)
        let popover = gtk_popover_new()!
        gtk_menu_button_set_popover(op(button), popover)
        let bits = UInt(bitPattern: popover)
        Gtk.connect(UnsafeMutableRawPointer(popover), "map") {
            guard let raw = UnsafeMutableRawPointer(bitPattern: bits) else { return }
            gtk_popover_set_child(ptr(raw), page(area(), popover: bits))
        }
        return button
    }

    static func page(_ area: FeatureArea?, popover: UInt) -> UnsafeMutablePointer<GtkWidget> {
        let column = Gtk.box(GTK_ORIENTATION_VERTICAL, spacing: 8)
        Gtk.margins(column, top: 12, bottom: 10, leading: 14, trailing: 14)
        if let guide = area?.guide {
            gtk_box_append(ptr(column), line(guide.title, css: "settings-page-title"))
            gtk_box_append(ptr(column), line(guide.purpose, css: nil))
            for limit in guide.limits { gtk_box_append(ptr(column), Self.limit(limit)) }
        } else {
            gtk_box_append(ptr(column), line(FeatureGuide.summary, css: nil))
        }
        let all = Gtk.button(Localized.text("Every part of Tailscode"), css: ["flat"]) {
            Gtk.onMain {
                if let raw = UnsafeMutableRawPointer(bitPattern: popover) { gtk_popover_popdown(ptr(raw)) }
                mainWindow?.presentSettings(page: .guide)
            }
        }
        gtk_widget_set_halign(all, GTK_ALIGN_START)
        gtk_box_append(ptr(column), all)
        return column
    }

    /// What somebody new to a part would ask before they begin, each question over its answer.
    static func page(_ answers: [FirstPictureAnswer]) -> UnsafeMutablePointer<GtkWidget> {
        let column = Gtk.box(GTK_ORIENTATION_VERTICAL, spacing: 4)
        Gtk.margins(column, top: 12, bottom: 12, leading: 14, trailing: 14)
        for (index, answer) in answers.enumerated() {
            let question = line(answer.question, css: "heading")
            if index > 0 { gtk_widget_set_margin_top(question, 10) }
            gtk_box_append(ptr(column), question)
            gtk_box_append(ptr(column), line(answer.answer, css: "dim-label"))
        }
        return column
    }

    private static func line(_ words: String, css: String?) -> UnsafeMutablePointer<GtkWidget> {
        let label = Gtk.label(words, css: css, wrap: true, selectable: false)
        gtk_label_set_max_width_chars(op(label), 48)
        return label
    }

    private static func limit(_ words: String) -> UnsafeMutablePointer<GtkWidget> {
        let row = Gtk.box(GTK_ORIENTATION_HORIZONTAL, spacing: 8)
        let mark = Gtk.label("–", css: "dim-label", selectable: false)
        gtk_widget_set_valign(mark, GTK_ALIGN_START)
        gtk_box_append(ptr(row), mark)
        gtk_box_append(ptr(row), line(words, css: "dim-label"))
        return row
    }
}

/// Every part of the app on one page: its name, what it is for and, under that, its limits. A
/// search in Settings reads these rows like any other.
enum SettingsGuidePage {
    static func fill(_ page: UnsafeMutablePointer<GtkWidget>, _ context: SettingsContext) {
        for (index, group) in FeatureGuideView.groups.enumerated() {
            let box = SettingsRows.group(group.title, on: page, description: index == 0 ? FeatureGuide.summary : nil)
            for area in group.areas { SettingsRows.add(row(area.guide), to: box) }
        }
    }

    private static func row(_ guide: FeatureGuide) -> UnsafeMutablePointer<GtkWidget> {
        let row = adw_action_row_new()!
        adw_preferences_row_set_use_markup(ptr(row), 0)
        adw_preferences_row_set_title(ptr(row), guide.title)
        adw_action_row_set_subtitle(
            ptr(row), ([guide.purpose] + guide.limits.map { "–  \($0)" }).joined(separator: "\n"))
        gtk_list_box_row_set_activatable(ptr(UnsafeMutableRawPointer(row)), 0)
        return row
    }
}
