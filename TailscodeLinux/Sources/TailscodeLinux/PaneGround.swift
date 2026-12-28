import CAdw
import CGtkShim
import TailscodeCore

/// The banks of cloud a sky stands on the lower edge of the pane canvas, laid by the canvas itself and
/// not by the stylesheet: a background GTK repeats is a picture it draws again in every frame that
/// touches the canvas, and each of those is a new piece of the GPU's memory. Everything else of the sky
/// is the canvas's background (`MatrixStylesheet.sceneryRules`), and so are the banks behind Settings,
/// a page that nothing moves on.
enum PaneGround {
    private nonisolated(unsafe) static var canvas: Gtk.WeakWidget?
    private nonisolated(unsafe) static var laid: [CloudBank] = []

    /// The banks `scenery` stands on its ground, the farthest first.
    static func banks(of scenery: Scenery?) -> [CloudBank] {
        (scenery?.ground ?? []).compactMap { if case .clouds(let bank) = $0 { bank } else { nil } }
    }

    static func stand(on widget: UnsafeMutablePointer<GtkWidget>) {
        canvas = Gtk.WeakWidget(widget)
        laid = []
        lay()
    }

    /// Lays the banks of the theme worn now, for a canvas just made and a theme just changed.
    static func lay() {
        let banks = banks(of: MatrixTheme.palette.scenery)
        guard let canvas = canvas?.widget, banks != laid else { return }
        laid = banks
        let strips = banks.compactMap(SceneryPictures.texture)
        var pictures = strips.map { Optional($0.texture) }
        tailscode_tile_canvas_set_ground(
            canvas, &pictures, strips.flatMap { [$0.width, $0.height] }, Int32(strips.count))
        for strip in strips { g_object_unref(UnsafeMutableRawPointer(strip.texture)) }
    }

    /// How many banks stand on the canvas, for the harness.
    static var standing: Int { canvas?.widget.map { Int(tailscode_tile_canvas_ground($0)) } ?? 0 }
}
