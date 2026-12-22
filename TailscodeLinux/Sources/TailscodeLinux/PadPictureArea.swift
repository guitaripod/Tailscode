import CAdw
import CGtkShim
import Foundation
import TailscodeCore

/// Something drawn by a closure for as long as its widget lives.
final class PadCanvas: @unchecked Sendable {
    let widget = gtk_drawing_area_new()!
    private let paint: (UnsafeMutablePointer<GtkWidget>, OpaquePointer, Double, Double) -> Void

    init(paint: @escaping (UnsafeMutablePointer<GtkWidget>, OpaquePointer, Double, Double) -> Void) {
        self.paint = paint
        gtk_widget_set_can_target(widget, 0)
        gtk_widget_set_can_focus(widget, 0)
        _ = Gtk.releaseInstalled
        gtk_drawing_area_set_draw_func(
            ptr(widget),
            { _, cr, width, height, raw in
                guard let cr, let raw else { return }
                let canvas = Unmanaged<PadCanvas>.fromOpaque(raw).takeUnretainedValue()
                canvas.paint(canvas.widget, cr, Double(width), Double(height))
            }, Unmanaged.passRetained(self).toOpaque(), { raw in if let raw { Unmanaged<PadCanvas>.fromOpaque(raw).release() } })
    }

    /// Draws what is drawn with a snapshot where only cairo is to be had.
    static func put(on cr: OpaquePointer, _ draw: (OpaquePointer) -> Void) {
        let paper = gtk_snapshot_new()!
        draw(paper)
        guard let node = gtk_snapshot_free_to_node(paper) else { return }
        gsk_render_node_draw(node, cr)
        gsk_render_node_unref(node)
    }
}

/// The buttons something comes on, as the pad in hand prints them.
enum PadKeys {
    static func widget(_ presses: [PadPress], on kind: PadKind, none: String = PadWords.unbound, size: Double = 1) -> UnsafeMutablePointer<GtkWidget> {
        guard !presses.isEmpty else { return Gtk.label(none, css: "dim-label", selectable: false) }
        let scale = UIScale.factor * size
        let canvas = PadCanvas { widget, cr, _, high in
            let palette = MatrixTheme.palette, pen = PadPen(widget: widget, scale: scale, kind: kind)
            PadCanvas.put(on: cr) { paper in
                pen.draw(
                    presses, at: 0, middle: high / 2, face: palette.ink(palette.text, 0.9), print: palette.ink(palette.canvas),
                    words: palette.ink(palette.textDim), on: paper)
            }
        }
        let width = PadPen(widget: canvas.widget, scale: scale, kind: kind).width(of: presses).rounded(.up), height = (22 * scale).rounded(.up)
        gtk_drawing_area_set_content_width(ptr(canvas.widget), Int32(width))
        gtk_drawing_area_set_content_height(ptr(canvas.widget), Int32(height))
        gtk_widget_set_valign(canvas.widget, GTK_ALIGN_CENTER)
        return canvas.widget
    }

    static func spoken(_ presses: [PadPress], on kind: PadKind) -> String {
        guard !presses.isEmpty else { return PadWords.unbound }
        return presses.map { press in
            [press.isHeld ? PadWords.held : nil, press.with.map(kind.name(of:)), kind.name(of: press.button)].compactMap { $0 }.joined(separator: " ")
        }.joined(separator: ", ")
    }
}

/// A picture of the pad that is connected, with everything that is being pressed lit as it is pressed.
final class PadPictureArea: @unchecked Sendable {
    private(set) lazy var canvas = PadCanvas { [weak self] _, cr, width, height in self?.paint(cr, width, height) }
    private var pad: PadIdentity?
    private var drawn: PadSnapshot?
    private lazy var clock = RepeatingMotion(followsShed: false) { [weak self] in self?.step() }

    private static let widest = 440.0

    func make() -> UnsafeMutablePointer<GtkWidget> {
        gtk_widget_set_hexpand(canvas.widget, 1)
        tailscode_set_accessible_hidden(canvas.widget, 1)
        clock.lay(on: canvas.widget, meaning: .working)
        show(PadHub.shared.pad)
        return canvas.widget
    }

    func show(_ pad: PadIdentity?) {
        self.pad = pad
        drawn = nil
        gtk_drawing_area_set_content_height(ptr(canvas.widget), Int32(Self.widest * PadPicture.of(kind).height) + 16)
        gtk_widget_queue_draw(canvas.widget)
    }

    private var kind: PadKind { pad?.kind ?? .generic }

    private func step() {
        var now = PadHub.shared.latest
        now.time = 0
        guard now != drawn else { return }
        drawn = now
        gtk_widget_queue_draw(canvas.widget)
    }

    private struct Colours {
        let body, rim, part, ink, lit, litInk, screen: GdkRGBA

        init(_ palette: Palette, isHere: Bool) {
            let faint: Float = isHere ? 1 : 0.45
            body = palette.ink(palette.canvasRaised, faint)
            rim = palette.ink(palette.rule, faint)
            part = palette.ink(palette.text, 0.16 * faint)
            ink = palette.ink(palette.text, 0.8 * faint)
            lit = palette.ink(palette.accent)
            litInk = palette.ink(palette.canvas)
            screen = palette.ink(palette.canvas, faint)
        }
    }

    private func paint(_ cr: OpaquePointer, _ width: Double, _ height: Double) {
        let picture = PadPicture.of(kind), colours = Colours(MatrixTheme.palette, isHere: pad != nil)
        let size = min(Self.widest, width - 16, (height - 8) / picture.height), snapshot = pad == nil ? PadSnapshot(time: 0) : PadHub.shared.latest
        cairo_save(cr)
        cairo_translate(cr, (width - size) / 2, (height - size * picture.height) / 2)
        cairo_new_path(cr)
        for stroke in picture.body {
            switch stroke {
            case .move(let x, let y): cairo_move_to(cr, x * size, y * size)
            case .line(let x, let y): cairo_line_to(cr, x * size, y * size)
            case .curve(let ax, let ay, let bx, let by, let x, let y): cairo_curve_to(cr, ax * size, ay * size, bx * size, by * size, x * size, y * size)
            case .close: cairo_close_path(cr)
            }
        }
        cairo_set_line_width(cr, max(1, size * 0.005))
        Self.dip(cr, colours.body)
        cairo_fill_preserve(cr)
        Self.dip(cr, colours.rim)
        cairo_stroke(cr)
        if let screen = picture.screen {
            Self.round(cr, screen, 0.02, size)
            Self.dip(cr, colours.screen)
            cairo_fill(cr)
        }
        let has = pad?.buttons ?? PadButtons(PadButton.allCases)
        for part in picture.parts(for: kind) where has.has(part.button) || ![.p1, .p2, .p3, .p4, .share].contains(part.button) {
            paint(part, snapshot, colours, size, cr)
        }
        cairo_restore(cr)
    }

    private func paint(_ part: PadPicture.Part, _ snapshot: PadSnapshot, _ colours: Colours, _ size: Double, _ cr: OpaquePointer) {
        let isDown = snapshot.isDown(part.button)
        let pull = part.button == .l2 ? snapshot.l2 : part.button == .r2 ? snapshot.r2 : isDown ? 1 : 0
        let isLeaning = part.stick.map { !snapshot.stick($0).isResting } ?? false
        var frame = PadPicture.frame(of: part.shape)
        if let side = part.stick {
            cairo_new_path(cr)
            cairo_arc(cr, frame.midX * size, frame.midY * size, (frame.width / 2 + 0.012) * size, 0, .pi * 2)
            Self.dip(cr, colours.rim)
            cairo_stroke(cr)
            let lean = snapshot.stick(side)
            frame = SplitRect(x: frame.x + lean.x * 0.026, y: frame.y - lean.y * 0.026, width: frame.width, height: frame.height)
        }
        if [.a, .b, .x, .y].contains(part.button) {
            let (glyph, letters) = PadPen.glyph(of: part.button, on: kind)
            var face = isDown ? colours.lit : colours.part, print = isDown ? colours.litInk : colours.ink
            let widget = canvas.widget
            PadCanvas.put(on: cr) { paper in
                tailscode_pad_draw_glyph(paper, widget, glyph, letters, frame.x * size, frame.y * size, frame.height * size, &face, &print)
            }
            return
        }
        outline(part.shape, frame, size, cr)
        Self.dip(cr, colours.part)
        cairo_fill(cr)
        guard pull > 0.02 || isLeaning else { return }
        cairo_save(cr)
        outline(part.shape, frame, size, cr)
        cairo_clip(cr)
        var lit = colours.lit
        if part.stick != nil, !isDown { lit.alpha = 0.55 }
        Self.dip(cr, lit)
        cairo_rectangle(cr, frame.x * size, frame.y * size, frame.width * size * (part.stick == nil ? pull : 1), frame.height * size)
        cairo_fill(cr)
        cairo_restore(cr)
    }

    private func outline(_ shape: PadPicture.Shape, _ frame: SplitRect, _ size: Double, _ cr: OpaquePointer) {
        switch shape {
        case .round:
            cairo_new_path(cr)
            cairo_arc(cr, frame.midX * size, frame.midY * size, frame.width / 2 * size, 0, .pi * 2)
        case .bar(_, let corner): Self.round(cr, frame, corner, size)
        }
    }

    private static func round(_ cr: OpaquePointer, _ frame: SplitRect, _ corner: Double, _ size: Double) {
        let x = frame.x * size, y = frame.y * size, width = frame.width * size, height = frame.height * size
        let radius = min(corner * size, width / 2, height / 2)
        cairo_new_path(cr)
        cairo_arc(cr, x + width - radius, y + radius, radius, -.pi / 2, 0)
        cairo_arc(cr, x + width - radius, y + height - radius, radius, 0, .pi / 2)
        cairo_arc(cr, x + radius, y + height - radius, radius, .pi / 2, .pi)
        cairo_arc(cr, x + radius, y + radius, radius, .pi, .pi * 1.5)
        cairo_close_path(cr)
    }

    private static func dip(_ cr: OpaquePointer, _ ink: GdkRGBA) {
        cairo_set_source_rgba(cr, Double(ink.red), Double(ink.green), Double(ink.blue), Double(ink.alpha))
    }
}

extension Palette {
    /// One of its colours as GTK wants it.
    func ink(_ hex: String, _ alpha: Float = 1) -> GdkRGBA {
        let ink = PartyInk(hex: hex)
        return GdkRGBA(red: Float(ink.red), green: Float(ink.green), blue: Float(ink.blue), alpha: alpha)
    }
}
