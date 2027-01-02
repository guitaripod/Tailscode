import CAdw
import CGtkShim
import Foundation
import TailscodeCore

/// An agent's living face, the Apple desks' face drawn with Cairo: the house whose model it thinks
/// with as the main character, burning with the aura its chat's effort gives off, and the program
/// standing in a disc cut from the face's upper corner where that is another house's; a program
/// thinking with its own house's model stands alone. Every move is `FaceMotion`'s, so an agent
/// acts the same on every desk. The board, an ask, a peek, the header and every chat row in the
/// sidebar wear it, and the unread dot stands in a notch cut from the lower corner. The aura burns
/// past the face's square on a picture of its own, painted again only when its drawing changes, a
/// dozen times a second, under a glow the GPU lights, while the character above it moves with
/// every frame. A climb it sees plays out as a transformation (`FaceEvolution`), its light and
/// lit silhouette drawn with the character at the display's own rate until the show is over.
final class AgentsFace: @unchecked Sendable {
    enum Size {
        case row, card, peek
        /// A chat row's face in the sidebar's state column, larger than the room the row keeps for
        /// it: its square's empty margin lies over the row's own gaps.
        case list
        /// The same in a look of the list that draws its faces larger or smaller, as a share of it.
        case listed(Double)
        /// The open chat's face leading the header bar's title.
        case header
        /// Ironwit keeping watch over an empty board.
        case keeper
        /// An avatar shown off on its pack's page or its own, at whatever size stands there.
        case shown(Double)
        /// The face a transformation lifts out of the chat's title and powers up at this size.
        case stage(Double)

        var side: Double {
            switch self {
            case .row: return 36
            case .card: return 40
            case .peek: return 56
            case .list: return 33
            case .listed(let share): return (33 * share).rounded()
            case .header: return 26
            case .keeper: return 72
            case .stage(let side), .shown(let side): return side
            }
        }

        /// The place a face this size stands in, whose share of power it wears: the open chat's
        /// own, the one lifted out to transform, and the lists' for every other.
        var area: PowerArea {
            switch self {
            case .header: return .chat
            case .stage: return .send
            case .row, .card, .peek, .list, .listed, .keeper, .shown: return .lists
            }
        }

        var notch: Double { (side * 0.1).rounded() }

        /// The face's square.
        var whole: Double { side + notch }

        /// The side of the room a layout keeps for the face, centred under its square.
        var slot: Double {
            switch self {
            case .list: return 26
            case .listed(let share): return (26 * share).rounded()
            default: return whole
            }
        }

        /// How far past its slot the face's canvas draws on every side.
        var reach: Double { bleed + (whole - slot) / 2 }

        /// How far past its square the face's aura burns.
        var bleed: Double {
            if case .stage = self { return (whole * FaceLift.bleed).rounded(.up) }
            return (whole * 0.24).rounded(.up)
        }

        /// The room the aura has on its canvas.
        var room: AuraBounds {
            var around = bleed
            if case .stage = self { around = (whole * FaceLift.room()).rounded(.up) }
            return AuraBounds(side: whole, heroShare: 0.7, above: around, left: around, right: around)
        }
    }

    let widget: UnsafeMutablePointer<GtkWidget>
    private let size: Size
    private let power: Power?
    private let canvas: AgentsCanvas
    private let auraPicture = PaintPicture()
    private(set) var crest: AgentCrest?
    private(set) var pose = FacePose.idle
    private var badge = FaceBadge.none
    private(set) var isIronwit = false
    private var seed: String?
    private var motion = FaceMotion(seed: "")
    private var current: FaceFrame?
    private var hourglass = Hourglass.still
    private var lastDrawn = -Double.infinity
    /// How fast the face's clock runs against the desk's, below one only to slow a transformation
    /// down for a screenshot.
    var pace = 1.0
    private var watch: PowerWatch?
    private lazy var lap = RepeatingMotion(holding: false) { [weak self] in self?.step() }

    /// A face standing where its size says, wearing power as the person has it set, or as `power` has
    /// it for one that shows a style nobody has chosen yet.
    init(size: Size, power: Power? = nil) {
        self.size = size
        self.power = power
        let slot = Int32(size.slot)
        canvas = AgentsCanvas(width: slot, height: slot)
        canvas.bleed = size.reach
        widget = canvas.widget
        gtk_widget_set_valign(widget, GTK_ALIGN_START)
        gtk_widget_set_halign(widget, GTK_ALIGN_START)
        gtk_widget_set_can_target(widget, 0)
        canvas.paint = { [weak self] cr, width, height in self?.paint(cr, width: width, height: height) }
        canvas.underneath = { [weak self] snapshot, rect in self?.underneath(snapshot, rect) }
        RepeatingMotion.watch(widget) { [weak self] in self?.relay() }
        watch = PowerWatch { [weak self] in self?.dress() }
    }

    /// Draws the face again as power is set now, for one that holds still or drew its last frame
    /// before the setting changed.
    func dress() {
        guard current != nil else { return }
        relay()
    }

    private static var now: Double { Double(g_get_monotonic_time()) / 1_000_000 }

    /// Wears `crest` acting out `icon` where the board says what the agent waits on or is doing,
    /// and its tone otherwise; a settled agent dozes.
    func show(
        _ crest: AgentCrest?, tone: ActivityTone, motion: ActivityMotion, icon: ActivityIcon? = nil,
        settled: Bool = false, seed: String? = nil
    ) {
        let shown = icon ?? ActivityIcon(symbol: "", glyph: "", tone: tone, motion: motion)
        wear(crest, pose: FacePose.read(shown, settled: settled), badge: FaceBadge.read(shown, unread: false), seed: seed)
    }

    /// Wears `crest` acting out `icon`, or at rest with nothing to act out; a settled agent dozes,
    /// and `finishedAt` lets a face first shown done celebrate only if its agent has only just
    /// finished.
    func show(_ crest: AgentCrest?, icon: ActivityIcon?, settled: Bool, seed: String?, finishedAt: Date?) {
        wear(crest, pose: FacePose.read(icon, settled: settled), badge: FaceBadge.read(icon, unread: false), seed: seed,
            finishedAt: finishedAt)
    }

    /// A chat row's face: acting out the state the row is in, at rest with the unread dot on a row
    /// with news, and dozing on a read row at rest.
    func show(_ crest: AgentCrest, column: ChatRowInk.ColumnMark, seed: String? = nil) {
        switch column {
        case .activity(let activity):
            wear(crest, pose: FacePose.read(activity.icon), badge: FaceBadge.read(activity.icon, unread: false), seed: seed)
        case .unread: wear(crest, pose: .idle, badge: .unread, seed: seed)
        case .none: wear(crest, pose: .asleep, badge: .none, seed: seed)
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
        wear(crest, pose: pose, badge: .none, seed: seed, finishedAt: finishedAt)
    }

    /// Wears Ironwit, nobody's mark, acting out `pose`.
    func showIronwit(_ pose: FacePose, seed: String = "ironwit") {
        wear(nil, ironwit: true, pose: pose, badge: .none, seed: seed)
    }

    /// A face for a row that is built and handed over rather than kept: it lives as long as its
    /// widget does, so its canvas can paint whenever the theme asks.
    static func held(size: Size, power: Power? = nil) -> AgentsFace {
        let face = AgentsFace(size: size, power: power)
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

    /// Whether the face is transforming, drawn at the display's own rate until it is done.
    var evolving: Bool { current?.evolving ?? false }

    private func wear(
        _ crest: AgentCrest?, ironwit: Bool = false, pose: FacePose, badge: FaceBadge, seed: String?,
        finishedAt: Date? = nil
    ) {
        let seed = seed ?? crest?.name ?? ""
        if seed != self.seed {
            self.seed = seed
            motion = FaceMotion(seed: seed, room: size.room, area: size.area, power: power)
            lastDrawn = -.infinity
        }
        if let finishedAt { motion.finished(ago: Date().timeIntervalSince(finishedAt)) }
        guard
            crest != self.crest || ironwit != isIronwit || pose != self.pose || badge != self.badge
                || current == nil
        else { return }
        self.crest = crest
        isIronwit = ironwit
        self.pose = pose
        self.badge = badge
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
        var rate = evolving ? FaceFrame.evolutionFrameRate : FaceMotion.frameRate(pose)
        if badge == .hourglass(runs: true) { rate = max(rate, Hourglass.frameRate(at: time)) }
        guard ActivityTuning.wantsFrame(at: time, lastDrawn: lastDrawn, rate: rate) else { return }
        render(at: time, still: false)
    }

    private func render(at time: Double, still: Bool) {
        lastDrawn = time
        hourglass = still || badge != .hourglass(runs: true) ? Hourglass.still : Hourglass.pose(at: time)
        let dark = MatrixTheme.palette.isDark
        let cast: FaceCast = isIronwit ? .ironwit : .agent(crest)
        current =
            still
            ? FaceMotion.still(pose, cast: cast, dark: dark, room: size.room, area: size.area, power: power)
            : motion.frame(at: time * pace, pose: pose, cast: cast, dark: dark)
        canvas.redraw()
    }

    private var cornered: Bool { !isIronwit && (crest?.corner != nil || crest?.cornerInitial != nil) }

    /// The corner mark's disc and the one what stands in the lower corner has, as centre and radius
    /// in the canvas, and that mark's side.
    private var cuts: (disc: (x: Double, y: Double, r: Double)?, notch: (x: Double, y: Double, r: Double)?, mark: Double) {
        let whole = size.whole, bleed = size.bleed
        let disc = (whole * 0.4).rounded()
        let (mark, notch) = badge.measure(side: whole)
        return (
            cornered ? (bleed + whole - disc / 2, bleed + disc / 2, disc / 2) : nil,
            badge == .none ? nil : (bleed + whole - notch / 2, bleed + whole - notch / 2, notch / 2), mark
        )
    }

    /// Where the 24-unit box the marks are drawn in lands on the canvas: the character across most
    /// of the square, in its middle.
    private var heroAt: (x: Double, y: Double, unit: Double) {
        let unit = size.whole * 0.7 / 24
        let middle = size.bleed + size.whole / 2
        return (middle - 12 * unit, middle - 12 * unit, unit)
    }

    /// The glow the GPU lights, a transformation's with it, and the aura's flames on a picture
    /// painted again only when their drawing changes.
    private func underneath(_ snapshot: PaintSnapshot, _ rect: PaintRect) {
        guard let frame = current, !frame.aura.isEmpty || !frame.burst.glows.isEmpty else { return }
        let at = heroAt
        for glow in frame.aura.glows + frame.burst.glows where glow.alpha > 0.005 {
            let ink = PartyInk(red: glow.color.red, green: glow.color.green, blue: glow.color.blue)
            let alpha = glow.alpha * frame.opacity
            snapshot.radial(
                x: rect.x + at.x + glow.x * at.unit, y: rect.y + at.y + glow.y * at.unit, from: 0,
                to: glow.radius * at.unit,
                stops: [
                    PaintStop(offset: 0, ink: ink, alpha: alpha), PaintStop(offset: 0.45, ink: ink, alpha: alpha * 0.4),
                    PaintStop(offset: 1, ink: ink, alpha: 0),
                ])
        }
        guard !frame.aura.isEmpty else { return }
        let key = "\(frame.aura.drawing)/\(cornered)/\(badge)"
        auraPicture.ensure(key, width: rect.width, height: rect.height, in: snapshot) { cr, width, height in
            cairo_save(cr)
            clipCuts(cr, width: width, height: height)
            Self.lights(frame.aura.behind, in: cr, at: at)
            cairo_restore(cr)
        }
        snapshot.picture(auraPicture, rect, opacity: frame.opacity)
    }

    /// Clips the corner disc and the lower corner's notch out of whatever is drawn next.
    private func clipCuts(_ cr: OpaquePointer, width: Double, height: Double) {
        let cuts = cuts
        for cut in [cuts.disc, cuts.notch].compactMap({ $0 }) {
            cairo_new_path(cr)
            cairo_rectangle(cr, -2, -2, width + 4, height + 4)
            cairo_new_sub_path(cr)
            cairo_arc(cr, cut.x, cut.y, cut.r, 0, 2 * .pi)
            cairo_set_fill_rule(cr, CAIRO_FILL_RULE_EVEN_ODD)
            cairo_clip(cr)
        }
    }

    private static func lights(_ lights: [FaceLight], in cr: OpaquePointer, at: (x: Double, y: Double, unit: Double)) {
        for light in lights where light.alpha > 0.005 {
            trace(light.outline, in: cr, at: at)
            cairo_set_source_rgba(cr, light.color.red, light.color.green, light.color.blue, min(1, light.alpha))
            if light.line > 0 {
                cairo_set_line_width(cr, light.line * at.unit)
                cairo_set_line_join(cr, CAIRO_LINE_JOIN_BEVEL)
                cairo_stroke(cr)
            } else {
                cairo_set_fill_rule(cr, CAIRO_FILL_RULE_WINDING)
                cairo_fill(cr)
            }
        }
    }

    private func paint(_ cr: OpaquePointer, width: Double, height: Double) {
        guard let frame = current else { return }
        let palette = MatrixTheme.palette
        let ink: (FaceInk) -> PartyInk = { [crest] in PartyInk(hex: $0.hex(in: palette, crest: crest)) }
        let at = heroAt
        let cuts = cuts
        let scale = Self.scale(of: cr)
        let middle = size.bleed + size.whole / 2

        cairo_save(cr)
        clipCuts(cr, width: width, height: height)
        cairo_push_group(cr)
        Self.lights(frame.burst.behind, in: cr, at: at)
        if let sculpt = frame.sculpt, SculptPaint.lay(sculpt, in: cr, at: at, scale: scale, flash: frame.flash, alpha: frame.heroAlpha) {
        } else if !frame.hero.isEmpty {
            cairo_push_group(cr)
            let heroInk = ink(frame.heroInk)
            for role in [FaceShape.Role.ink, .cut, .over] {
                cairo_set_operator(cr, role == .cut ? CAIRO_OPERATOR_DEST_OUT : CAIRO_OPERATOR_OVER)
                for shape in frame.hero where shape.role == role {
                    Self.trace(shape.outline, in: cr, at: at)
                    cairo_set_fill_rule(cr, shape.evenOdd ? CAIRO_FILL_RULE_EVEN_ODD : CAIRO_FILL_RULE_WINDING)
                    heroInk.set(cr, alpha: 1)
                    cairo_fill(cr)
                }
            }
            cairo_set_operator(cr, CAIRO_OPERATOR_OVER)
            cairo_pop_group_to_source(cr)
            cairo_paint_with_alpha(cr, frame.heroAlpha)
            if let flash = frame.flash { Self.silhouette(frame, lit: flash, in: cr, at: at) }
        } else {
            Self.letter(
                crest?.initial ?? "·", in: cr, at: (middle, middle), size: size.whole * 0.42, ink: ink(.crest),
                alpha: 1)
        }
        for spark in frame.sparks {
            Self.trace(spark.outline, in: cr, at: at)
            cairo_set_fill_rule(cr, CAIRO_FILL_RULE_WINDING)
            ink(spark.ink).set(cr, alpha: spark.alpha)
            cairo_fill(cr)
        }
        Self.lights(frame.aura.front, in: cr, at: at)
        Self.lights(frame.burst.front, in: cr, at: at)
        cairo_pop_group_to_source(cr)
        cairo_paint_with_alpha(cr, frame.opacity)
        cairo_restore(cr)

        if let disc = cuts.disc {
            if let sculpt = frame.cornerSculpt, Self.lay(sculpt, in: disc, of: cr, scale: scale, alpha: frame.opacity) {
            } else if !frame.corner.isEmpty {
                let small = disc.r * 2 * 0.66 / 24
                let place = (x: disc.x - 12 * small, y: disc.y - 12 * small, unit: small)
                for shape in frame.corner {
                    Self.trace(shape.outline, in: cr, at: place)
                    cairo_set_fill_rule(cr, shape.evenOdd ? CAIRO_FILL_RULE_EVEN_ODD : CAIRO_FILL_RULE_WINDING)
                    ink(.corner).set(cr, alpha: frame.opacity)
                    cairo_fill(cr)
                }
            } else if let letter = crest?.cornerInitial {
                Self.letter(letter, in: cr, at: (disc.x, disc.y), size: size.whole * 0.24, ink: ink(.text), alpha: frame.opacity)
            }
        }
        guard let notch = cuts.notch else { return }
        guard badge == .unread else {
            HourglassMark.paint(
                hourglass, in: cr, x: notch.x - cuts.mark / 2, y: notch.y - cuts.mark / 2, side: cuts.mark, tone: badge.tone)
            return
        }
        cairo_new_path(cr)
        cairo_arc(cr, notch.x, notch.y, cuts.mark / 2, 0, 2 * .pi)
        PartyInk(hex: palette.accent).set(cr, alpha: 1)
        cairo_fill(cr)
    }

    /// How many pixels a point of the picture a face is painted on is across.
    private static func scale(of cr: OpaquePointer) -> Double {
        var x = 1.0, y = 1.0
        cairo_surface_get_device_scale(cairo_get_target(cr), &x, &y)
        return max(0.01, x)
    }

    /// The corner mark as it was sculpted, which stands closer to its disc's edge than the flat one: its own shade
    /// tells it from what is round it.
    private static func lay(
        _ sculpt: SculptPose, in disc: (x: Double, y: Double, r: Double), of cr: OpaquePointer, scale: Double, alpha: Double
    ) -> Bool {
        let unit = disc.r * 2 * 0.84 / 24
        return SculptPaint.lay(
            sculpt, in: cr, at: (disc.x - 12 * unit, disc.y - 12 * unit, unit), scale: scale, room: 2, alpha: alpha)
    }

    /// The character's whole silhouette, eyes and windows filled, in `flash`'s light over its own
    /// inks, faded as one.
    private static func silhouette(
        _ frame: FaceFrame, lit flash: FaceFlash, in cr: OpaquePointer, at: (x: Double, y: Double, unit: Double)
    ) {
        let shapes = frame.hero.filter { $0.role != .cut }
        guard flash.alpha > 0.005, !shapes.isEmpty else { return }
        cairo_push_group(cr)
        cairo_set_source_rgba(cr, flash.color.red, flash.color.green, flash.color.blue, 1)
        for shape in shapes {
            trace(shape.outline, in: cr, at: at)
            cairo_set_fill_rule(cr, shape.evenOdd ? CAIRO_FILL_RULE_EVEN_ODD : CAIRO_FILL_RULE_WINDING)
            cairo_fill(cr)
        }
        cairo_pop_group_to_source(cr)
        cairo_paint_with_alpha(cr, flash.alpha * frame.heroAlpha)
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

extension AgentsFace {
    /// Films characters acting out poses, each as numbered pictures with nothing behind them, for the site and
    /// for films about the app: `<folder>/<character>-<pose>/0001.png` and on, thirty to a second and `side`
    /// pixels a side. Every take starts two seconds into its pose, so nobody is seen getting into it.
    static func film(_ marks: [BrandMark], _ poses: [FacePose], seconds: Double, side: Int, to folder: String) -> Int {
        var taken = 0
        for mark in marks {
            for pose in poses {
                let face = AgentsFace(size: .keeper)
                face.crest = AgentCrest(agent: mark, name: mark.rawValue, maker: mark)
                face.motion = FaceMotion(seed: mark.rawValue, room: face.size.room, area: face.size.area, power: nil)
                let take = "\(folder)/\(mark.rawValue)-\(pose)"
                try? FileManager.default.createDirectory(atPath: take, withIntermediateDirectories: true)
                for number in -60..<Int(seconds * 30) {
                    face.current = face.motion.frame(at: 60 + Double(number) / 30, pose: pose, crest: face.crest, dark: true)
                    if number == -60 { face.develop(side: side, to: nil, awaiting: mark) }
                    guard number >= 0 else { continue }
                    face.develop(side: side, to: take + String(format: "/%04d.png", number + 1))
                    taken += 1
                }
            }
        }
        return taken
    }

    /// One picture of the face as it stands now, written to `path`; with none it is only drawn, which has the
    /// character's fine page read, and waits up to three seconds for `mark`'s.
    private func develop(side: Int, to path: String?, awaiting mark: BrandMark? = nil) {
        let across = size.whole + 2 * size.bleed
        guard let surface = cairo_image_surface_create(CAIRO_FORMAT_ARGB32, Int32(side), Int32(side)) else { return }
        defer { cairo_surface_destroy(surface) }
        cairo_surface_set_device_scale(surface, Double(side) / across, Double(side) / across)
        guard let cr = cairo_create(surface) else { return }
        paint(cr, width: across, height: across)
        cairo_destroy(cr)
        if let path { _ = cairo_surface_write_to_png(surface, path) }
        guard let mark else { return }
        let fine = size.whole * 0.7 * Double(side) / across
        for _ in 0..<300 where !SculptStudio.shared.isFine(mark, side: fine) { usleep(10_000) }
    }
}
