import CAdw
import CGtkShim
import Foundation
import TailscodeCore

/// Draws where a controller is and what its buttons do: the ring, the line of hints at the foot of the window
/// and the card that names every button. They are drawn over what is there and are part of no page, so nothing
/// has to be laid out again for them.
final class PadPaint {
    private(set) var motion: PadRingMotion?
    private var ring = Ease(), bar = Ease(), sheet = Ease(), pressed = Ease(over: 0.06)
    private var share = 0.0
    private var lean: (way: PadDirection, since: TimeInterval)?
    private var insisted: (action: PadAction, since: TimeInterval)?
    private var hints: [PadHint] = []
    private var words: [(title: String, presses: [PadPress])] = []
    private var kind = PadKind.generic
    /// Whether it is over the arena, which is dark in every theme.
    private var isNight = false
    private var line: Sheet?
    private var card: Sheet?

    static let height = 30.0
    /// What is left free over the hints and under them.
    static let air = 5.0
    private static let leans: TimeInterval = 0.22, insists: TimeInterval = 0.4

    /// Something that comes and goes softly.
    private struct Ease {
        var goal = 0.0, at = 0.0
        var over: TimeInterval = 0.14
        var isMoving: Bool { at != goal }

        mutating func step(_ seconds: Double) {
            guard isMoving else { return }
            let far = RepeatingMotion.deskAllows ? seconds / over : 1
            at = goal > at ? min(goal, at + far) : max(goal, at - far)
        }
    }

    /// Something drawn once and shown until it says something else.
    private final class Sheet {
        let node: OpaquePointer?
        let width, height: Double
        let scale: Double
        /// Where each hint is on it, for the one that has to be seen.
        let places: [PadAction: (x: Double, width: Double)]

        init(node: OpaquePointer?, width: Double, height: Double, scale: Double, places: [PadAction: (x: Double, width: Double)] = [:]) {
            (self.node, self.width, self.height, self.scale, self.places) = (node, width, height, scale, places)
        }

        deinit { if let node { gsk_render_node_unref(node) } }
    }

    var isMoving: Bool {
        ring.isMoving || bar.isMoving || sheet.isMoving || pressed.isMoving || motion?.isMoving == true || lean != nil || insisted != nil
    }

    /// Whether any of it can be seen, or is on its way to be.
    var isSeen: Bool { [ring, bar, sheet].contains { $0.at > 0 || $0.goal > 0 } }
    var isHelping: Bool { sheet.goal > 0 }

    func aim(at frame: SplitRect, radius: Double, in surface: SplitRect) {
        let around = PadRingLook.around(frame, radius: radius, in: surface)
        if motion == nil || !RepeatingMotion.deskAllows {
            motion = PadRingMotion(at: around.frame, radius: around.radius)
        } else {
            motion?.aim(at: around.frame, radius: around.radius)
        }
    }

    func carry(by shift: (x: Double, y: Double)) { motion?.carry(by: shift) }

    /// Has the next place taken at once, where a glide would cross a page that has just changed.
    func jump() { motion = nil }

    func show(ring isShown: Bool) { ring.goal = isShown ? 1 : 0 }
    func show(hints isShown: Bool) { bar.goal = isShown && !hints.isEmpty ? 1 : 0 }
    func press(_ isDown: Bool) { pressed.goal = isDown ? 1 : 0 }
    func fill(_ share: Double) { self.share = share }

    /// Leans that way and comes back, for a push that leads nowhere.
    func refuse(_ way: PadDirection) { if RepeatingMotion.deskAllows { lean = (way, PadClock.now) } }

    /// Says louder that something has to be held.
    func insist(on action: PadAction) { insisted = (action, PadClock.now) }

    /// Lets time pass. Whether there is something new to draw.
    func step(over seconds: Double, at now: TimeInterval) -> Bool {
        let was = isMoving
        motion?.step(over: seconds)
        for each in [\PadPaint.ring, \.bar, \.sheet, \.pressed] { self[keyPath: each].step(seconds) }
        if let lean, now - lean.since > Self.leans { self.lean = nil }
        if let insisted, now - insisted.since > Self.insists { self.insisted = nil }
        if ring.at == 0, ring.goal == 0 { motion = nil }
        return was
    }

    /// Puts all of it away at once, for a window that is going.
    func clear() {
        for each in [\PadPaint.ring, \.bar, \.sheet, \.pressed] { self[keyPath: each].goal = 0; self[keyPath: each].at = 0 }
        motion = nil
        share = 0
    }
}

/// What it says.
extension PadPaint {
    func say(_ hints: [PadHint], on kind: PadKind, atNight isNight: Bool) -> Bool {
        guard hints != self.hints || kind != self.kind || isNight != self.isNight else { return false }
        (self.hints, self.kind, self.isNight) = (hints, kind, isNight)
        line = nil
        return true
    }

    func explain(_ words: [(title: String, presses: [PadPress])]?) {
        sheet.goal = words == nil ? 0 : 1
        guard let words else { return }
        self.words = words
        card = nil
    }

    /// The look has changed, so nothing drawn before it is right.
    func wearTheme() {
        line = nil
        card = nil
    }
}

extension PadPaint {
    private struct Inks {
        let ring, under, ground, rim, words, face, print, veil: GdkRGBA

        init(_ palette: Palette, atNight: Bool) {
            guard !atNight else {
                let light = Self.tone(0.95, 0.96, 1)
                ring = light
                under = Self.tone(0.03, 0.04, 0.12, 0.7)
                ground = Self.tone(0.055, 0.065, 0.15, 0.86)
                rim = Self.tone(1, 1, 1, 0.16)
                words = light
                face = Self.tone(0.95, 0.96, 1, 0.92)
                print = Self.tone(0.055, 0.065, 0.15)
                veil = Self.tone(0.02, 0.03, 0.08, 0.6)
                return
            }
            ring = palette.ink(palette.accent)
            under = palette.ink(palette.canvas, 0.65)
            ground = palette.ink(palette.canvasRaised, 0.96)
            rim = palette.ink(palette.rule)
            words = palette.ink(palette.text)
            face = palette.ink(palette.text, 0.9)
            print = palette.ink(palette.canvas)
            veil = palette.ink(palette.canvas, 0.6)
        }

        private static func tone(_ red: Float, _ green: Float, _ blue: Float, _ alpha: Float = 1) -> GdkRGBA {
            GdkRGBA(red: red, green: green, blue: blue, alpha: alpha)
        }
    }

    private var inks: Inks { Inks(MatrixTheme.palette, atNight: isNight) }

    /// Draws what of it belongs on this surface: the ring on the one it is on, the rest on the window.
    func draw(on native: UnsafeMutablePointer<GtkWidget>, isRinged: Bool, isWindow: Bool, _ snapshot: OpaquePointer) {
        if isWindow { drawLine(on: native, snapshot) }
        if isRinged { drawRing(snapshot) }
        if isWindow { drawCard(on: native, snapshot) }
    }

    private func drawRing(_ snapshot: OpaquePointer) {
        guard let motion, ring.at > 0 else { return }
        let inset = PadRingLook.press * pressed.at - PadRingLook.line / 2
        let away = lean.map { Self.lean($0.way, (PadClock.now - $0.since) / Self.leans) } ?? (0, 0)
        var look = TailscodePadRing(
            x: motion.frame.x + inset + away.0, y: motion.frame.y + inset + away.1, width: max(4, motion.frame.width - inset * 2),
            height: max(4, motion.frame.height - inset * 2), radius: max(0, motion.radius - inset), line: PadRingLook.line,
            glow: PadRingLook.glow, alpha: ring.at, share: share, colour: inks.ring, under: inks.under)
        tailscode_pad_draw_ring(snapshot, &look)
    }

    private static func lean(_ way: PadDirection, _ share: Double) -> (Double, Double) {
        let far = (way.isForward ? 7.0 : -7.0) * sin(share * .pi * 2) * exp(-share * 2.2)
        return way.isVertical ? (0, far) : (far, 0)
    }

    private func drawLine(on window: UnsafeMutablePointer<GtkWidget>, _ snapshot: OpaquePointer) {
        guard bar.at > 0 else { return }
        let wide = Double(gtk_widget_get_width(window)), high = Double(gtk_widget_get_height(window)), scale = UIScale.factor
        if line.map({ $0.scale != scale || $0.width > wide - 16 }) ?? true { line = makeLine(on: window, scale, within: wide - 24) }
        guard let line else { return }
        let x = ((wide - line.width) / 2).rounded(), y = (high - line.height - Self.air).rounded()
        put(line, x, y, bar.at, snapshot)
        guard let insisted, let place = line.places[insisted.action] else { return }
        let light = sin(min(1, (PadClock.now - insisted.since) / Self.insists) * .pi)
        var look = TailscodePadRing(
            x: x + place.x - 6, y: y + 3, width: place.width + 12, height: line.height - 6, radius: (line.height - 6) / 2, line: 2, glow: 6,
            alpha: light * bar.at, share: 0, colour: inks.ring, under: inks.under)
        tailscode_pad_draw_ring(snapshot, &look)
    }

    private func drawCard(on window: UnsafeMutablePointer<GtkWidget>, _ snapshot: OpaquePointer) {
        guard sheet.at > 0, !words.isEmpty else { return }
        let wide = Double(gtk_widget_get_width(window)), high = Double(gtk_widget_get_height(window)), scale = UIScale.factor
        if card.map({ $0.scale != scale || $0.width > wide || $0.height > high }) ?? true { card = makeCard(on: window, scale, within: (wide, high)) }
        guard let card else { return }
        var veil = inks.veil
        veil.alpha *= Float(sheet.at)
        var all = graphene_rect_t(origin: graphene_point_t(x: 0, y: 0), size: graphene_size_t(width: Float(wide), height: Float(high)))
        gtk_snapshot_append_color(snapshot, &veil, &all)
        put(card, ((wide - card.width) / 2).rounded(), ((high - card.height) / 2).rounded(), sheet.at, snapshot)
    }

    private func put(_ sheet: Sheet, _ x: Double, _ y: Double, _ alpha: Double, _ snapshot: OpaquePointer) {
        guard let node = sheet.node else { return }
        gtk_snapshot_save(snapshot)
        var at = graphene_point_t(x: Float(x), y: Float(y))
        gtk_snapshot_translate(snapshot, &at)
        if alpha < 1 { gtk_snapshot_push_opacity(snapshot, alpha) }
        gtk_snapshot_append_node(snapshot, node)
        if alpha < 1 { gtk_snapshot_pop(snapshot) }
        gtk_snapshot_restore(snapshot)
    }

    private func makeLine(on widget: UnsafeMutablePointer<GtkWidget>, _ scale: Double, within room: Double) -> Sheet? {
        let height = (Self.height * scale).rounded(), side = 16 * scale, between = 16 * scale
        let pen = PadPen(widget: widget, scale: scale, kind: kind)
        var used = side
        var shown: [(hint: PadHint, x: Double, width: Double)] = []
        for hint in hints {
            let width = pen.width(of: hint)
            guard used + width + side <= room else { break }
            shown.append((hint, used, width))
            used += width + between
        }
        guard !shown.isEmpty else { return nil }
        let width = used - between + side
        let paper = gtk_snapshot_new()!
        var ground = inks.ground, rim = inks.rim
        tailscode_pad_draw_card(paper, 0, 0, width, height, height / 2, &ground, &rim)
        for item in shown { pen.draw(item.hint, at: item.x, middle: height / 2, face: inks.face, print: inks.print, words: inks.words, on: paper) }
        return Sheet(
            node: gtk_snapshot_free_to_node(paper), width: width, height: height, scale: scale,
            places: Dictionary(shown.map { ($0.hint.action, ($0.x, $0.width)) }, uniquingKeysWith: { one, _ in one }))
    }

    /// Every button that does something here, in as many columns as it takes to have all of them on the window.
    private func makeCard(on widget: UnsafeMutablePointer<GtkWidget>, _ scale: Double, within room: (width: Double, height: Double)) -> Sheet? {
        let pen = PadPen(widget: widget, scale: scale, kind: kind)
        let step = 30 * scale, side = 24 * scale, head = 50 * scale
        let most = max(1, Int((room.height * 0.86 - head - side) / step))
        let columns = max(1, (words.count + most - 1) / most), rows = (words.count + columns - 1) / columns
        let keys = words.map { pen.width(of: $0.presses) }.max() ?? 0
        let says = words.map { pen.width(of: $0.title) }.max() ?? 0
        let column = keys + 12 * scale + says, gap = 32 * scale
        let width = side * 2 + column * Double(columns) + gap * Double(columns - 1), height = head + Double(rows) * step + side * 0.7
        let paper = gtk_snapshot_new()!
        var ground = inks.ground, rim = inks.rim, ink = inks.words
        tailscode_pad_draw_card(paper, 0, 0, width, height, 16, &ground, &rim)
        tailscode_pad_draw_words(paper, widget, PadWords.help, side, head * 0.52, 16 * scale, 1, &ink)
        for (index, entry) in words.enumerated() {
            let x = side + Double(index / rows) * (column + gap), middle = head + (Double(index % rows) + 0.5) * step
            let own = pen.width(of: entry.presses)
            pen.draw(entry.presses, at: x + keys - own, middle: middle, face: inks.face, print: inks.print, words: inks.words, on: paper)
            pen.draw(entry.title, at: x + keys + 12 * scale, middle: middle, ink: inks.words, on: paper)
        }
        return Sheet(node: gtk_snapshot_free_to_node(paper), width: width, height: height, scale: scale)
    }
}

/// Writes buttons and words in one line.
struct PadPen {
    let widget: UnsafeMutablePointer<GtkWidget>
    let scale: Double
    let kind: PadKind
    private var type: Double { 13 * scale }
    private var key: Double { 19 * scale }
    private var gap: Double { 5 * scale }
    private var plus: Double { 9 * scale }

    init(widget: UnsafeMutablePointer<GtkWidget>, scale: Double, kind: PadKind) { (self.widget, self.scale, self.kind) = (widget, scale, kind) }

    func words(of hint: PadHint) -> String { hint.isHeld ? Localized.text("Hold: %@", hint.words) : hint.words }

    func width(of words: String) -> Double { tailscode_pad_words_width(widget, words, type, 0) }

    func width(of hint: PadHint) -> Double {
        hint.presses.map { width(of: $0) }.reduce(0, +) + gap * Double(hint.presses.count) + width(of: words(of: hint))
    }

    /// The buttons one thing comes on, the ones that are held saying so.
    func width(of presses: [PadPress]) -> Double {
        presses.map { width(of: $0) + ($0.isHeld ? width(of: PadWords.held) + gap : 0) }.reduce(0, +) + gap * 2 * Double(max(0, presses.count - 1))
    }

    private func width(of press: PadPress) -> Double { (press.with.map { width(of: $0) + plus } ?? 0) + width(of: press.button) }

    func width(of button: PadButton) -> Double {
        let (glyph, letters) = Self.glyph(of: button, on: kind)
        return tailscode_pad_glyph_width(widget, glyph, letters, key)
    }

    func draw(_ hint: PadHint, at x: Double, middle: Double, face: GdkRGBA, print: GdkRGBA, words ink: GdkRGBA, on paper: OpaquePointer) {
        var x = x
        for press in hint.presses { x = draw(press, at: x, middle: middle, face: face, print: print, words: ink, on: paper) + gap }
        draw(words(of: hint), at: x, middle: middle, ink: ink, on: paper)
    }

    func draw(_ presses: [PadPress], at x: Double, middle: Double, face: GdkRGBA, print: GdkRGBA, words ink: GdkRGBA, on paper: OpaquePointer) {
        var x = x
        for press in presses {
            if press.isHeld {
                draw(PadWords.held, at: x, middle: middle, ink: ink, on: paper)
                x += width(of: PadWords.held) + gap
            }
            x = draw(press, at: x, middle: middle, face: face, print: print, words: ink, on: paper) + gap * 2
        }
    }

    func draw(_ words: String, at x: Double, middle: Double, ink: GdkRGBA, on paper: OpaquePointer) {
        var ink = ink
        tailscode_pad_draw_words(paper, widget, words, x, middle, type, 0, &ink)
    }

    private func draw(
        _ press: PadPress, at x: Double, middle: Double, face: GdkRGBA, print: GdkRGBA, words ink: GdkRGBA, on paper: OpaquePointer
    ) -> Double {
        var x = x
        if let with = press.with {
            x = draw(with, at: x, middle: middle, face: face, print: print, on: paper)
            draw("+", at: x + plus / 2 - width(of: "+") / 2, middle: middle, ink: ink, on: paper)
            x += plus
        }
        return draw(press.button, at: x, middle: middle, face: face, print: print, on: paper)
    }

    func draw(_ button: PadButton, at x: Double, middle: Double, face: GdkRGBA, print: GdkRGBA, on paper: OpaquePointer) -> Double {
        let (glyph, letters) = Self.glyph(of: button, on: kind)
        var face = face, print = print
        tailscode_pad_draw_glyph(paper, widget, glyph, letters, x, middle - key / 2, key, &face, &print)
        return x + width(of: button)
    }

    static func glyph(of button: PadButton, on kind: PadKind) -> (TailscodePadGlyph, String) {
        let glyph = PadGlyph.of(button, on: kind)
        switch glyph {
        case .letter(let letter), .stick(let letter): return (TAILSCODE_PAD_GLYPH_ROUND, letter)
        case .shoulder(let name), .trigger(let name), .paddle(let name): return (TAILSCODE_PAD_GLYPH_LONG, name)
        case .shape(.cross): return (TAILSCODE_PAD_GLYPH_CROSS, "")
        case .shape(.circle): return (TAILSCODE_PAD_GLYPH_CIRCLE, "")
        case .shape(.square): return (TAILSCODE_PAD_GLYPH_SQUARE, "")
        case .shape(.triangle): return (TAILSCODE_PAD_GLYPH_TRIANGLE, "")
        case .arm(.up): return (TAILSCODE_PAD_GLYPH_ARM_UP, "")
        case .arm(.down): return (TAILSCODE_PAD_GLYPH_ARM_DOWN, "")
        case .arm(.left): return (TAILSCODE_PAD_GLYPH_ARM_LEFT, "")
        case .arm(.right): return (TAILSCODE_PAD_GLYPH_ARM_RIGHT, "")
        case .mark(.lines): return (TAILSCODE_PAD_GLYPH_LINES, "")
        case .mark(.squares): return (TAILSCODE_PAD_GLYPH_SQUARES, "")
        case .mark(.plus): return (TAILSCODE_PAD_GLYPH_PLUS, "")
        case .mark(.minus): return (TAILSCODE_PAD_GLYPH_MINUS, "")
        case .mark(.share): return (TAILSCODE_PAD_GLYPH_SHARE, "")
        }
    }
}
