import CAdw
import CGtkShim
import Foundation
import TailscodeCore

/// An agent's face: its program's own mark on a tile of the agent's colour, the mark of the house
/// it thinks with on the tile's upper corner where that is another house's, and what it is doing as
/// a glyph on the lower one, which moves the way the state moves. The board, an ask, a peek and
/// every chat row in the sidebar wear it, the Apple desks' face drawn with Cairo, so an agent looks
/// like itself on every desk. Each corner is cut out of the tile rather than painted over in a
/// ground colour, so the face sits on a row, a card, the inspector or the wall's sheet alike.
final class AgentsFace: @unchecked Sendable {
    enum Size {
        case row, card, peek
        /// A chat row's face in the sidebar's state column.
        case list

        var side: Double {
            switch self {
            case .row: return 30
            case .card: return 34
            case .peek: return 46
            case .list: return 24
            }
        }
    }

    private static let unreadClass = "face-unread"

    let widget: UnsafeMutablePointer<GtkWidget> = gtk_overlay_new()!
    /// The state's glyph on the lower corner, on a disc of the board's own ground.
    let glyph = Gtk.label("", css: "agents-glyph", selectable: false)
    private let size: Size
    private let canvas: AgentsCanvas
    private(set) var crest: AgentCrest?
    private var settled = false
    /// Whether the lower corner holds a glyph and is cut out of the tile for it.
    private var cornered = true
    private var shown: (crest: AgentCrest?, settled: Bool, cornered: Bool)?

    init(size: Size) {
        self.size = size
        let notch = (size.side * 0.1).rounded()
        let whole = Int32(size.side + notch)
        canvas = AgentsCanvas(width: whole, height: whole)
        gtk_overlay_set_child(op(widget), canvas.widget)
        gtk_widget_set_valign(widget, GTK_ALIGN_START)
        gtk_widget_set_halign(widget, GTK_ALIGN_START)
        gtk_widget_set_can_target(canvas.widget, 0)
        Gtk.addClass(glyph, "agents-face-badge")
        Gtk.addClass(glyph, size == .peek ? "agents-face-badge-large" : "agents-face-badge-small")
        let badge = Int32(Self.badgeSide(size.side))
        gtk_widget_set_size_request(glyph, badge, badge)
        gtk_label_set_xalign(op(glyph), 0.5)
        gtk_label_set_yalign(op(glyph), 0.5)
        gtk_widget_set_halign(glyph, GTK_ALIGN_END)
        gtk_widget_set_valign(glyph, GTK_ALIGN_END)
        gtk_widget_set_can_target(glyph, 0)
        tailscode_set_accessible_hidden(glyph, 1)
        gtk_overlay_add_overlay(op(widget), glyph)
        canvas.paint = { [weak self] cr, width, height in self?.paint(cr, width: width, height: height) }
    }

    /// Wears `crest`, with `icon` on the corner when the board says what the agent waits on or is
    /// doing and the tone's own glyph otherwise; a settled agent's tile goes quiet.
    func show(
        _ crest: AgentCrest?, tone: ActivityTone, motion: ActivityMotion, icon: ActivityIcon? = nil,
        settled: Bool = false
    ) {
        if let icon {
            AgentsParts.wear(glyph, icon)
        } else {
            AgentsParts.settleGlyph(glyph, tone: tone, motion: motion)
        }
        wear(crest, settled: settled, cornered: true)
    }

    /// A chat row's face: the state's own glyph on the corner, the unread dot there on a row at
    /// rest with news, and nothing on a read row at rest, whose tile goes quiet.
    func show(_ crest: AgentCrest, column: ChatRowInk.ColumnMark) {
        Gtk.removeClass(glyph, Self.unreadClass)
        switch column {
        case .activity(let activity):
            AgentsParts.wear(glyph, activity.icon)
            wear(crest, settled: false, cornered: true)
        case .unread:
            Gtk.setTone(glyph, nil, from: AgentsParts.toneClasses)
            ActivityPulse.apply(nil, to: glyph)
            Gtk.addClass(glyph, Self.unreadClass)
            gtk_label_set_text(op(glyph), "●")
            wear(crest, settled: false, cornered: true)
        case .none:
            ActivityPulse.apply(nil, to: glyph)
            gtk_label_set_text(op(glyph), "")
            wear(crest, settled: true, cornered: false)
        }
    }

    /// A face for a row that is built and handed over rather than kept: it lives as long as its
    /// widget does, so its canvas can paint whenever the theme asks.
    static func held(size: Size) -> AgentsFace {
        let face = AgentsFace(size: size)
        g_object_set_data_full(
            ptr(face.widget), "agents-face", Unmanaged.passRetained(face).toOpaque(),
            { raw in
                guard let raw else { return }
                Unmanaged<AgentsFace>.fromOpaque(raw).release()
            })
        return face
    }

    private func wear(_ crest: AgentCrest?, settled: Bool, cornered: Bool) {
        guard shown == nil || shown?.crest != crest || shown?.settled != settled || shown?.cornered != cornered
        else { return }
        shown = (crest, settled, cornered)
        self.crest = crest
        self.settled = settled
        self.cornered = cornered
        canvas.redraw()
    }

    /// The face of a turn that ended: its outcome's own glyph, held still.
    func show(_ crest: AgentCrest?, outcome: AgentFinish.Outcome) {
        let face = AgentsParts.finishGlyph(outcome)
        Gtk.setTone(glyph, face.tone.glyphCSS, from: AgentsParts.toneClasses)
        ActivityPulse.apply(nil, to: glyph)
        gtk_label_set_text(op(glyph), face.glyph)
        wear(crest, settled: true, cornered: true)
    }

    private static func badgeSide(_ side: Double) -> Double { (side * 0.5).rounded() }

    private func paint(_ cr: OpaquePointer, width: Double, height: Double) {
        let palette = MatrixTheme.palette
        let side = size.side
        let notch = width - side
        let hue = PartyInk(hex: crest?.hex(in: palette) ?? palette.textDim)
        let fade = settled ? 0.6 : 1
        let radius = (side * 0.3).rounded()
        Self.rounded(cr, x: 0.5, y: notch + 0.5, side: side - 1, radius: radius)
        hue.set(cr, alpha: (palette.isDark ? 0.2 : 0.14) * fade)
        cairo_fill_preserve(cr)
        hue.set(cr, alpha: (palette.isDark ? 0.42 : 0.3) * fade)
        cairo_set_line_width(cr, 1)
        cairo_stroke(cr)
        let markSide = (side * 0.56).rounded()
        let tileMid = (x: side / 2, y: notch + side / 2)
        if let mark = crest?.agent {
            let ink = crest?.inksAgent == true ? hue : PartyInk(hex: palette.text)
            Self.fill(
                mark, in: cr, x: tileMid.x - markSide / 2, y: tileMid.y - markSide / 2, side: markSide, ink: ink,
                alpha: fade)
        } else {
            Self.letter(crest?.initial ?? "·", in: cr, at: tileMid, size: side * 0.42, ink: hue, alpha: fade)
        }
        let badge = Self.badgeSide(side)
        if cornered { Self.cut(cr, x: width - badge / 2, y: height - badge / 2, radius: badge / 2) }
        guard let mind = crest?.mind else { return }
        let disc = (side * 0.44).rounded()
        Self.cut(cr, x: width - disc / 2, y: disc / 2, radius: disc / 2)
        let mindSide = (side * 0.28).rounded()
        Self.fill(
            mind, in: cr, x: width - disc / 2 - mindSide / 2, y: disc / 2 - mindSide / 2, side: mindSide,
            ink: PartyInk(hex: mind.hex(in: palette) ?? palette.text), alpha: fade)
    }

    /// Clears a disc out of what is painted, down to whatever the face sits on.
    private static func cut(_ cr: OpaquePointer, x: Double, y: Double, radius: Double) {
        cairo_save(cr)
        cairo_set_operator(cr, CAIRO_OPERATOR_CLEAR)
        cairo_new_path(cr)
        cairo_arc(cr, x, y, radius, 0, 2 * .pi)
        cairo_fill(cr)
        cairo_restore(cr)
    }

    private static func rounded(_ cr: OpaquePointer, x: Double, y: Double, side: Double, radius: Double) {
        cairo_new_sub_path(cr)
        cairo_arc(cr, x + side - radius, y + radius, radius, -.pi / 2, 0)
        cairo_arc(cr, x + side - radius, y + side - radius, radius, 0, .pi / 2)
        cairo_arc(cr, x + radius, y + side - radius, radius, .pi / 2, .pi)
        cairo_arc(cr, x + radius, y + radius, radius, .pi, 3 * .pi / 2)
        cairo_close_path(cr)
    }

    private static func fill(
        _ mark: BrandMark, in cr: OpaquePointer, x: Double, y: Double, side: Double, ink: PartyInk, alpha: Double
    ) {
        cairo_save(cr)
        cairo_translate(cr, x, y)
        cairo_scale(cr, side / BrandOutline.box, side / BrandOutline.box)
        cairo_set_fill_rule(cr, CAIRO_FILL_RULE_EVEN_ODD)
        cairo_new_path(cr)
        for step in mark.outline.steps {
            switch step {
            case .move(let x, let y): cairo_move_to(cr, x, y)
            case .line(let x, let y): cairo_line_to(cr, x, y)
            case .curve(let x1, let y1, let x2, let y2, let x, let y): cairo_curve_to(cr, x1, y1, x2, y2, x, y)
            case .close: cairo_close_path(cr)
            }
        }
        ink.set(cr, alpha: alpha)
        cairo_fill(cr)
        cairo_restore(cr)
    }

    private static func letter(
        _ text: String, in cr: OpaquePointer, at centre: (x: Double, y: Double), size: Double, ink: PartyInk,
        alpha: Double
    ) {
        cairo_select_font_face(cr, "sans-serif", CAIRO_FONT_SLANT_NORMAL, CAIRO_FONT_WEIGHT_BOLD)
        cairo_set_font_size(cr, size)
        var extents = cairo_text_extents_t()
        cairo_text_extents(cr, text, &extents)
        ink.set(cr, alpha: alpha)
        cairo_move_to(
            cr, centre.x - extents.width / 2 - extents.x_bearing, centre.y - extents.height / 2 - extents.y_bearing)
        cairo_show_text(cr, text)
    }
}

extension AgentsParts {
    /// A glyph that wears an icon the board named: its own glyph in its tone, moving the way it
    /// moves and held still where it is settled or the desk asked for less movement.
    static func wear(_ label: UnsafeMutablePointer<GtkWidget>, _ icon: ActivityIcon) {
        Gtk.setTone(label, icon.tone.glyphCSS, from: toneClasses)
        guard icon.motion.isAnimated else {
            ActivityPulse.apply(nil, to: label)
            gtk_label_set_text(op(label), icon.glyph)
            return
        }
        gtk_label_set_text(op(label), icon.glyph)
        ActivityPulse.apply(icon, to: label)
    }
}
