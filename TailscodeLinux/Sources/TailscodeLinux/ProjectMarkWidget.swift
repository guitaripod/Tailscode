import CAdw
import CGtkShim
import Foundation
import TailscodeCore

/// The mark before a project's name in a chat row: the project's icon, or the sign that its server
/// worked the project out. It is no taller than the line's words, so no row grows for it.
///
/// Main thread only, like every widget. Decoded icons are kept: a list rebuilds its rows often and
/// wears a handful of them.
enum ProjectMarkWidget {
    static let side: Int32 = 14
    private static let most = 128
    /// Decoded pictures by id, touched on the main thread only.
    nonisolated(unsafe) private static var textures: [String: OpaquePointer] = [:]

    static func make(_ mark: ProjectMark) -> UnsafeMutablePointer<GtkWidget>? {
        switch mark {
        case .traced:
            return Gtk.word(ProjectMark.tracedGlyph, css: "row-project-traced")
        case .icon(let id):
            guard let texture = texture(id), let image = gtk_image_new_from_paintable(texture) else { return nil }
            gtk_image_set_pixel_size(op(image), side)
            gtk_widget_set_overflow(image, GTK_OVERFLOW_HIDDEN)
            gtk_widget_set_valign(image, GTK_ALIGN_CENTER)
            Gtk.addClass(image, "row-project-icon")
            return image
        }
    }

    private static func texture(_ id: String) -> OpaquePointer? {
        if let held = textures[id] { return held }
        guard let data = ProjectIconDesk.shared.data(id) else { return nil }
        let made = data.withUnsafeBytes { buffer -> OpaquePointer? in
            guard let base = buffer.baseAddress else { return nil }
            var width: Int32 = 0
            var height: Int32 = 0
            return tailscode_texture_scaled(base, gsize(buffer.count), side * 3, &width, &height)
        }
        guard let made else { return nil }
        if textures.count >= most {
            for held in textures.values { g_object_unref(UnsafeMutableRawPointer(held)) }
            textures.removeAll()
        }
        textures[id] = made
        return made
    }
}
