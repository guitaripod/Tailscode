import CAdw
import CGtkShim
import Foundation
import TailscodeCore

/// An agent's living face, the Apple desks' face drawn with Cairo: the house whose model it thinks
/// with as the main character on a tile lit by what it is doing, and the program standing in the
/// tile's upper corner where that is another house's; a program thinking with its own house's
/// model stands alone. Every move is `FaceMotion`'s, so an agent acts the same on every desk. The
/// board, an ask, a peek and every chat row in the sidebar wear it, and the unread dot stands in a
/// notch cut from the tile's lower corner. Each corner is cut out of the tile rather than painted
/// over in a ground colour, so the face sits on a row, a card, the inspector or the wall's sheet
/// alike.
final class AgentsFace: @unchecked Sendable {
    enum Size {
        case row, card, peek
        /// A chat row's face in the sidebar's state column.
        case list
        /// The open chat's face leading the header bar's title.
        case header
        /// Megatron keeping watch over an empty board.
        case keeper

        var side: Double {
            switch self {
            case .row: return 36
            case .card: return 40
            case .peek: return 56
            case .list: return 24
            case .header: return 26
            case .keeper: return 72
            }
        }

        var notch: Double { (side * 0.1).rounded() }
    }

    let widget: UnsafeMutablePointer<GtkWidget>
    private let size: Size
    private let canvas: AgentsCanvas
    private(set) var crest: AgentCrest?
    private(set) var pose = FacePose.idle
    private var unread = false
    private(set) var isMegatron = false
    private var seed: String?
    private var motion = FaceMotion(seed: "")
    private var current: FaceFrame?
    private var lastDrawn = -Double.infinity
    private lazy var lap = RepeatingMotion(holding: false) { [weak self] in self?.step() }

    init(size: Size) {
        self.size = size
        let whole = Int32(size.side + size.notch)
        canvas = AgentsCanvas(width: whole, height: whole)
        widget = canvas.widget
        gtk_widget_set_valign(widget, GTK_ALIGN_START)
        gtk_widget_set_halign(widget, GTK_ALIGN_START)
        gtk_widget_set_can_target(widget, 0)
        canvas.paint = { [weak self] cr, width, height in self?.paint(cr, width: width, height: height) }
        RepeatingMotion.watch(widget) { [weak self] in self?.relay() }
    }

    private static var now: Double { Double(g_get_monotonic_time()) / 1_000_000 }

    /// Wears `crest` acting out `icon` where the board says what the agent waits on or is doing,
    /// and its tone otherwise; a settled agent dozes.
    func show(
        _ crest: AgentCrest?, tone: ActivityTone, motion: ActivityMotion, icon: ActivityIcon? = nil,
        settled: Bool = false, seed: String? = nil
    ) {
        let shown = icon ?? ActivityIcon(symbol: "", glyph: "", tone: tone, motion: motion)
        wear(crest, pose: FacePose.read(shown, settled: settled), unread: false, seed: seed)
    }

    /// Wears `crest` acting out `icon`, or at rest with nothing to act out; a settled agent dozes,
    /// and `finishedAt` lets a face first shown done celebrate only if its agent has only just
    /// finished.
    func show(_ crest: AgentCrest?, icon: ActivityIcon?, settled: Bool, seed: String?, finishedAt: Date?) {
        wear(crest, pose: FacePose.read(icon, settled: settled), unread: false, seed: seed, finishedAt: finishedAt)
    }

    /// A chat row's face: acting out the state the row is in, at rest with the unread dot on a row
    /// with news, and dozing on a read row at rest.
    func show(_ crest: AgentCrest, column: ChatRowInk.ColumnMark, seed: String? = nil) {
        switch column {
        case .activity(let activity): wear(crest, pose: FacePose.read(activity.icon), unread: false, seed: seed)
        case .unread: wear(crest, pose: .idle, unread: true, seed: seed)
        case .none: wear(crest, pose: .asleep, unread: false, seed: seed)
        }
    }

    /// The face of a turn that ended: celebrating a finish that has only just come, resting
    /// content after one that came a while ago, sweating a failure, and dozing after a stop.
    func show(_ crest: AgentCrest?, outcome: AgentFinish.Outcome, seed: String? = nil, finishedAt: Date? = nil) {
        let pose: FacePose
        switch outcome {
        case .done: pose = .done
        case .failed: pose = .error
        case .stopped, .unknown: pose = .asleep
        }
        wear(crest, pose: pose, unread: false, seed: seed, finishedAt: finishedAt)
    }

    /// Wears Megatron, nobody's mark, acting out `pose`.
    func showMegatron(_ pose: FacePose, seed: String = "megatron") {
        wear(nil, megatron: true, pose: pose, unread: false, seed: seed)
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

    /// Whether the face is acting a state out rather than resting or dozing, for a harness that
    /// reads a row's grammar.
    var actsState: Bool { pose != .idle && pose != .asleep }

    /// Whether the face is moving right now, for a harness that has to prove it rather than watch
    /// it.
    var isMoving: Bool { lap.isTurning }

    private func wear(
        _ crest: AgentCrest?, megatron: Bool = false, pose: FacePose, unread: Bool, seed: String?,
        finishedAt: Date? = nil
    ) {
        let seed = seed ?? crest?.name ?? ""
        if seed != self.seed {
            self.seed = seed
            motion = FaceMotion(seed: seed)
            lastDrawn = -.infinity
        }
        if let finishedAt { motion.finished(ago: Date().timeIntervalSince(finishedAt)) }
        guard
            crest != self.crest || megatron != isMegatron || pose != self.pose || unread != self.unread
                || current == nil
        else { return }
        self.crest = crest
        isMegatron = megatron
        self.pose = pose
        self.unread = unread
        relay()
    }

    /// Lays the frame clock on, or holds the face still where the desk asked for less movement,
    /// and draws the frame either way.
    private func relay() {
        guard lap.lay(on: widget, meaning: .working) else {
            render(at: Self.now, still: true)
            return
        }
        render(at: Self.now, still: false)
    }

    private func step() {
        let time = Self.now
        guard ActivityTuning.wantsFrame(at: time, lastDrawn: lastDrawn, rate: FaceMotion.frameRate(pose)) else { return }
        render(at: time, still: false)
    }

    private func render(at time: Double, still: Bool) {
        lastDrawn = time
        let dark = MatrixTheme.palette.isDark
        let cast: FaceCast = isMegatron ? .megatron : .agent(crest)
        current =
            still
            ? FaceMotion.still(pose, cast: cast, dark: dark)
            : motion.frame(at: time, pose: pose, cast: cast, dark: dark)
        canvas.redraw()
    }

    private func paint(_ cr: OpaquePointer, width: Double, height: Double) {
        guard let frame = current else { return }
        let palette = MatrixTheme.palette
        let ink: (FaceInk) -> PartyInk = { [crest] in PartyInk(hex: $0.hex(in: palette, crest: crest)) }
        let side = size.side, notch = size.notch
        let radius = side * 0.3
        let tile = (x: 0.0, y: notch)
        let cornered = !isMegatron && (crest?.corner != nil || crest?.cornerInitial != nil)
        let disc = (side * 0.44).rounded()
        let dot = max(7, (side * 0.26).rounded())
        let dotDisc = dot + 2 * max(2, (side * 0.06).rounded())
        var tint = (red: 0.0, green: 0.0, blue: 0.0)
        for (key, share) in frame.tile.tint {
            let c = ink(key)
            tint.red += c.red * share
            tint.green += c.green * share
            tint.blue += c.blue * share
        }
        let hue = PartyInk(red: tint.red, green: tint.green, blue: tint.blue)

        cairo_save(cr)
        cairo_new_path(cr)
        Self.rounded(cr, x: tile.x, y: tile.y, side: side, radius: radius)
        cairo_clip(cr)
        var cuts: [(x: Double, y: Double, r: Double)] = []
        if cornered { cuts.append((side + notch - disc / 2, disc / 2, disc / 2)) }
        if unread { cuts.append((side + notch - dotDisc / 2, side + notch - dotDisc / 2, dotDisc / 2)) }
        for cut in cuts {
            cairo_new_path(cr)
            cairo_rectangle(cr, -2, -2, width + 4, height + 4)
            cairo_new_sub_path(cr)
            cairo_arc(cr, cut.x, cut.y, cut.r, 0, 2 * .pi)
            cairo_set_fill_rule(cr, CAIRO_FILL_RULE_EVEN_ODD)
            cairo_clip(cr)
        }
        cairo_push_group(cr)
        let ground = cairo_pattern_create_linear(0, tile.y, 0, tile.y + side)
        cairo_pattern_add_color_stop_rgba(ground, 0, hue.red, hue.green, hue.blue, frame.tile.top)
        cairo_pattern_add_color_stop_rgba(ground, 1, hue.red, hue.green, hue.blue, frame.tile.bottom)
        cairo_set_source(cr, ground)
        cairo_paint(cr)
        cairo_pattern_destroy(ground)
        let line = frame.tile.edgeLine(side: side)
        cairo_new_path(cr)
        Self.rounded(cr, x: line / 2, y: tile.y + line / 2, side: side - line, radius: max(0, radius - line / 2))
        hue.set(cr, alpha: frame.tile.edge)
        cairo_set_line_width(cr, line)
        cairo_stroke(cr)
        let light = palette.isDark ? hue.mixed(with: PartyInk(red: 1, green: 1, blue: 1), 0.25) : hue
        cairo_set_line_width(cr, line * 1.8)
        cairo_set_line_cap(cr, CAIRO_LINE_CAP_BUTT)
        for glint in frame.tile.comet(side: side, radius: radius, inset: line / 2) {
            cairo_new_path(cr)
            cairo_move_to(cr, tile.x + glint.x0, tile.y + glint.y0)
            cairo_line_to(cr, tile.x + glint.x1, tile.y + glint.y1)
            light.set(cr, alpha: glint.alpha)
            cairo_stroke(cr)
        }
        let unit = side * 0.56 / 24
        let heroAt = (x: tile.x + side / 2 - 12 * unit, y: tile.y + side / 2 - 12 * unit, unit: unit)
        if !frame.hero.isEmpty {
            cairo_push_group(cr)
            let heroInk = ink(frame.heroInk)
            for role in [FaceShape.Role.ink, .cut, .over] {
                cairo_set_operator(cr, role == .cut ? CAIRO_OPERATOR_DEST_OUT : CAIRO_OPERATOR_OVER)
                for shape in frame.hero where shape.role == role {
                    Self.trace(shape.outline, in: cr, at: heroAt)
                    cairo_set_fill_rule(cr, shape.evenOdd ? CAIRO_FILL_RULE_EVEN_ODD : CAIRO_FILL_RULE_WINDING)
                    heroInk.set(cr, alpha: 1)
                    cairo_fill(cr)
                }
            }
            cairo_set_operator(cr, CAIRO_OPERATOR_OVER)
            cairo_pop_group_to_source(cr)
            cairo_paint_with_alpha(cr, frame.heroAlpha)
        } else {
            Self.letter(
                crest?.initial ?? "·", in: cr, at: (side / 2, tile.y + side / 2), size: side * 0.42, ink: ink(.crest),
                alpha: 1)
        }
        for spark in frame.sparks {
            Self.trace(spark.outline, in: cr, at: heroAt)
            cairo_set_fill_rule(cr, CAIRO_FILL_RULE_WINDING)
            ink(spark.ink).set(cr, alpha: spark.alpha)
            cairo_fill(cr)
        }
        cairo_pop_group_to_source(cr)
        cairo_paint_with_alpha(cr, frame.tile.opacity)
        cairo_restore(cr)

        let discMid = (x: side + notch - disc / 2, y: disc / 2)
        if !frame.corner.isEmpty {
            let small = side * 0.28 / 24
            let at = (x: discMid.x - 12 * small, y: discMid.y - 12 * small, unit: small)
            for shape in frame.corner {
                Self.trace(shape.outline, in: cr, at: at)
                cairo_set_fill_rule(cr, shape.evenOdd ? CAIRO_FILL_RULE_EVEN_ODD : CAIRO_FILL_RULE_WINDING)
                ink(.corner).set(cr, alpha: frame.tile.opacity)
                cairo_fill(cr)
            }
        } else if !isMegatron, let letter = crest?.cornerInitial {
            Self.letter(letter, in: cr, at: discMid, size: side * 0.26, ink: ink(.text), alpha: frame.tile.opacity)
        }
        guard unread else { return }
        cairo_new_path(cr)
        cairo_arc(cr, side + notch - dotDisc / 2, side + notch - dotDisc / 2, dot / 2, 0, 2 * .pi)
        PartyInk(hex: palette.accent).set(cr, alpha: 1)
        cairo_fill(cr)
    }

    /// Lays an outline from the 24-unit box a face is drawn in onto the canvas, `unit` points to a
    /// unit with its box's corner at `x`, `y`.
    private static func trace(
        _ outline: BrandOutline, in cr: OpaquePointer, at place: (x: Double, y: Double, unit: Double)
    ) {
        cairo_new_path(cr)
        func x(_ v: Double) -> Double { place.x + v * place.unit }
        func y(_ v: Double) -> Double { place.y + v * place.unit }
        for step in outline.steps {
            switch step {
            case .move(let px, let py): cairo_move_to(cr, x(px), y(py))
            case .line(let px, let py): cairo_line_to(cr, x(px), y(py))
            case .curve(let x1, let y1, let x2, let y2, let px, let py):
                cairo_curve_to(cr, x(x1), y(y1), x(x2), y(y2), x(px), y(py))
            case .close: cairo_close_path(cr)
            }
        }
    }

    private static func rounded(_ cr: OpaquePointer, x: Double, y: Double, side: Double, radius: Double) {
        cairo_new_sub_path(cr)
        cairo_arc(cr, x + side - radius, y + radius, radius, -.pi / 2, 0)
        cairo_arc(cr, x + side - radius, y + side - radius, radius, 0, .pi / 2)
        cairo_arc(cr, x + radius, y + side - radius, radius, .pi / 2, .pi)
        cairo_arc(cr, x + radius, y + radius, radius, .pi, 3 * .pi / 2)
        cairo_close_path(cr)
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
