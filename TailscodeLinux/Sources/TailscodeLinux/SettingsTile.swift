import CAdw
import CGtkShim
import Foundation
import TailscodeCore

/// Which of the theme's signals a page of Settings wears. The colour is never typed here: each
/// names a slot the palette fills, so a tile is the theme's own blade under Outer Rim and its own
/// ink on Solarized's cream, and the stylesheet is the only place a slot becomes a colour.
enum SettingsHue: String, CaseIterable, Sendable {
    case neutral
    case accent
    case info
    case special
    case danger
    case warn

    var cssClass: String { "hue-\(rawValue)" }
}

/// The rounded square a page of Settings is known by, the way every page of the iPhone's, the
/// Mac's and Plasma's own settings is: the colour says which page, the glyph what it holds. The
/// same tile stands in the sidebar, beside the page's name over its rows and beside every result a
/// search finds there, so a page is recognised at a glance wherever it is named.
enum SettingsTile {
    enum Size: Sendable {
        case sidebar
        case header
        case result

        var glyph: Int32 {
            switch self {
            case .sidebar: return 16
            case .header: return 14
            case .result: return 14
            }
        }

        var cssClass: String {
            switch self {
            case .sidebar: return "settings-tile-sidebar"
            case .header: return "settings-tile-header"
            case .result: return "settings-tile-result"
            }
        }
    }

    static func make(
        icon: String, hue: SettingsHue, size: Size
    ) -> UnsafeMutablePointer<GtkWidget> {
        let tile = Gtk.box(GTK_ORIENTATION_HORIZONTAL, spacing: 0)
        Gtk.addClass(tile, "settings-tile")
        Gtk.addClass(tile, hue.cssClass)
        Gtk.addClass(tile, size.cssClass)
        gtk_widget_set_halign(tile, GTK_ALIGN_CENTER)
        gtk_widget_set_valign(tile, GTK_ALIGN_CENTER)
        let glyph = gtk_image_new_from_icon_name(icon)!
        gtk_image_set_pixel_size(op(glyph), size.glyph)
        gtk_widget_set_hexpand(glyph, 1)
        gtk_widget_set_halign(glyph, GTK_ALIGN_CENTER)
        gtk_widget_set_valign(glyph, GTK_ALIGN_CENTER)
        gtk_box_append(ptr(tile), glyph)
        gtk_widget_set_hexpand(tile, 0)
        return tile
    }

    static func make(_ page: SettingsPage, size: Size) -> UnsafeMutablePointer<GtkWidget> {
        make(icon: page.icon, hue: page.hue, size: size)
    }

    /// The hue class a widget wears, swapped for another, or taken off: the page behind the header
    /// changes hue as the person moves between pages, and wears none while a search shows rows
    /// from every page, each group of which wears its own.
    static func wear(_ hue: SettingsHue?, on widget: UnsafeMutablePointer<GtkWidget>) {
        for other in SettingsHue.allCases where other != hue { Gtk.removeClass(widget, other.cssClass) }
        if let hue { Gtk.addClass(widget, hue.cssClass) }
    }
}
