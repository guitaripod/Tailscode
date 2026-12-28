import CAdw
import CGtkShim
import Foundation
import TailscodeCore

/// A rectangle in the points of the widget it is drawn in.
struct PaintRect: Equatable {
    var x: Double
    var y: Double
    var width: Double
    var height: Double
}

/// A widget whose drawing is built for the GPU: pictures painted once and drawn as textures, and
/// gradients the renderer draws itself. Asked to draw again it builds a handful of nodes and
/// rasterises nothing, so a layer can move on every frame of a fast display for the cost of the nodes.
final class PaintLayer: @unchecked Sendable {
    let widget: UnsafeMutablePointer<GtkWidget>
    var draw: ((PaintSnapshot, Double, Double) -> Void)?
    /// Set when the widget is finalized: a maker that still holds the layer may ask it to draw
    /// again, and a finalized widget must never be asked for anything.
    private(set) var isGone = false

    /// The widget owns the layer, as a drawing area owned its closure: whoever made the layer may
    /// let go of it once the widget has a parent, and the layer lives exactly as long as the widget
    /// it draws. When the widget is finalized the drawing is dropped first, so a closure that holds
    /// its maker strongly cannot keep the pair alive.
    init() {
        _ = Gtk.releaseInstalled
        widget = tailscode_paint_new(nil, nil, nil)
        let held = Unmanaged.passRetained(self).toOpaque()
        tailscode_paint_set_draw(
            widget,
            { snapshot, width, height, raw in
                guard let snapshot, let raw else { return }
                let layer = Unmanaged<PaintLayer>.fromOpaque(raw).takeUnretainedValue()
                guard let draw = layer.draw else { return }
                draw(PaintSnapshot(raw: snapshot, widget: layer.widget), width, height)
            }, held,
            { raw in
                guard let raw else { return }
                let layer = Unmanaged<PaintLayer>.fromOpaque(raw)
                layer.takeUnretainedValue().isGone = true
                layer.takeUnretainedValue().draw = nil
                layer.release()
            })
    }

    func redraw() {
        guard !isGone else { return }
        gtk_widget_queue_draw(widget)
    }
}

/// One draw of a layer: what a frame is made of.
struct PaintSnapshot {
    let raw: OpaquePointer
    let widget: UnsafeMutablePointer<GtkWidget>?

    var scale: Double { widget.map { tailscode_widget_device_scale($0) } ?? 1 }
    var gpu: Bool { widget.map { tailscode_widget_draws_with_gpu($0) != 0 } ?? false }

    func picture(_ picture: PaintPicture, _ rect: PaintRect, opacity: Double = 1) {
        guard opacity > 0.002, rect.width > 0, rect.height > 0 else { return }
        if opacity < 0.998 { gtk_snapshot_push_opacity(raw, min(1, opacity)) }
        picture.append(raw, rect)
        if opacity < 0.998 { gtk_snapshot_pop(raw) }
    }

    func radial(x: Double, y: Double, from inner: Double, to outer: Double, stops: [PaintStop]) {
        let flat = PaintStop.flatten(stops)
        flat.withUnsafeBufferPointer { tailscode_snap_radial(raw, x, y, inner, outer, $0.baseAddress, Int32(stops.count)) }
    }
}

extension PaintSnapshot {
    /// One of a face's lights, in the widget's own points.
    func light(_ light: FaceLight) {
        guard light.alpha > 0.002 else { return }
        if let circle = light.circle, light.line > 0 {
            let ink = light.color
            return tailscode_snap_circle(
                raw, circle.x, circle.y, circle.radius, light.line, ink.red, ink.green, ink.blue, light.alpha)
        }
        var steps: [Double] = []
        steps.reserveCapacity(light.outline.steps.count * 7)
        for step in light.outline.steps {
            switch step {
            case .move(let x, let y): steps += [0, x, y, 0, 0, 0, 0]
            case .line(let x, let y): steps += [1, x, y, 0, 0, 0, 0]
            case .curve(let x1, let y1, let x2, let y2, let x, let y): steps += [2, x, y, x1, y1, x2, y2]
            case .close: steps += [3, 0, 0, 0, 0, 0, 0]
            }
        }
        let ink = light.color
        steps.withUnsafeBufferPointer {
            tailscode_snap_outline(
                raw, $0.baseAddress, Int32($0.count / 7), ink.red, ink.green, ink.blue, light.alpha, light.line)
        }
    }

    /// A soft round light, full at its middle and gone at its edge.
    func glow(_ glow: FaceGlow) {
        guard glow.alpha > 0.002 else { return }
        let ink = PartyInk(red: glow.color.red, green: glow.color.green, blue: glow.color.blue)
        radial(
            x: glow.x, y: glow.y, from: 0, to: glow.radius,
            stops: [(0, 1), (0.45, 0.4), (1, 0)].map { PaintStop(offset: $0.0, ink: ink, alpha: glow.alpha * $0.1) })
    }
}

/// One stop of a gradient the GPU draws.
struct PaintStop {
    var offset: Double
    var ink: PartyInk
    var alpha: Double

    static func flatten(_ stops: [PaintStop]) -> [Double] {
        stops.flatMap { [$0.offset, $0.ink.red, $0.ink.green, $0.ink.blue, $0.alpha] }
    }
}

/// A picture painted once with cairo and drawn as often as asked. It is painted again only when
/// what it shows changes, which its key says: anything a caller folds into the key — a colour, a
/// state, a size — repaints it when it differs, and nothing else does. Its pixels are a texture
/// under a GPU renderer, uploaded once, and a surface the cairo renderer copies otherwise.
final class PaintPicture: @unchecked Sendable {
    private(set) var pixels: OpaquePointer?
    private var key: String?
    private var paintedSize = (width: 0.0, height: 0.0, scale: 0.0)
    private var paintedForGPU = false

    init() {
        pixels = tailscode_picture_new()
    }

    deinit {
        tailscode_picture_free(pixels)
    }

    var hasPixels: Bool { tailscode_picture_has_pixels(pixels) != 0 }

    /// Makes sure the picture shows `key` at `width` by `height` for the snapshot's screen, painting
    /// it with `paint` only when one of them changed.
    func ensure(
        _ key: String, width: Double, height: Double, in snapshot: PaintSnapshot,
        paint: (OpaquePointer, Double, Double) -> Void
    ) {
        let scale = snapshot.scale
        let gpu = snapshot.gpu
        guard key != self.key || width != paintedSize.width || height != paintedSize.height
            || scale != paintedSize.scale || gpu != paintedForGPU || !hasPixels
        else { return }
        self.key = key
        paintedSize = (width, height, scale)
        paintedForGPU = gpu
        withoutActuallyEscaping(paint) { paint in
            let box = PaintBox(paint)
            withExtendedLifetime(box) {
                tailscode_picture_paint(
                    pixels, width, height, scale, gpu ? 1 : 0,
                    { cr, width, height, raw in
                        guard let cr, let raw else { return }
                        Unmanaged<PaintBox>.fromOpaque(raw).takeUnretainedValue().paint(cr, width, height)
                    }, Unmanaged.passUnretained(box).toOpaque())
            }
        }
    }

    fileprivate func append(_ snapshot: OpaquePointer, _ rect: PaintRect) {
        tailscode_picture_append(pixels, snapshot, rect.x, rect.y, rect.width, rect.height)
    }

    private final class PaintBox {
        let paint: (OpaquePointer, Double, Double) -> Void
        init(_ paint: @escaping (OpaquePointer, Double, Double) -> Void) { self.paint = paint }
    }
}
