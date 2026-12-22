import CAdw
import CGtkShim
import Foundation
import TailscodeCore

/// The pane's other hand: it holds the aura its chat's power gives the prompt box and turns it,
/// a band of the form's metal (`ComposerAuraLook`) that breathes, crackles with small bolts of
/// lightning where the form does, and throws a burst of them all the way round with its glow
/// swelling when a transformation lands.
///
/// Frames come from `gtk_widget_add_tick_callback`, like every other moving thing here, and the
/// phase is read off the monotonic clock rather than counted up frame by frame — a dropped frame
/// then costs a frame and not the rhythm, which is the difference between light travelling around
/// a box and something stuttering around it. A widget with no frame clock is a widget nobody can
/// see, so a pane tiled behind another stops painting on its own.
final class AuraPainter: @unchecked Sendable {
    private let area: UnsafeMutablePointer<GtkWidget>
    private var look: ComposerAuraLook?
    private var stops: [Double] = []
    private var lastPainted = 0.0
    private var flareAt = -Double.infinity
    private var held: (look: ComposerAuraLook?, stops: [Double], until: Double)?
    private(set) var form = AuraForm.plain
    private lazy var lap = RepeatingMotion { [weak self] in self?.step() }

    init() {
        area = tailscode_aura_new()
        gtk_widget_set_visible(area, 0)
        paint(at: 0)
        RepeatingMotion.watch(area) { [weak self] in self?.relay() }
    }

    /// The drawing area itself, for the overlay that lays it over the prompt box.
    var widget: UnsafeMutablePointer<GtkWidget> { area }

    /// Whether the ring is turning right now, for a harness that has to prove it rather than watch
    /// it — a lit ring and a turning one are the same picture in any one frame.
    var isTurning: Bool { lap.isTurning }

    private static var now: Double { Double(g_get_monotonic_time()) / 1_000_000 }

    /// Whether the box is lit at all.
    var isActive: Bool { form != .plain }

    /// Wears `form`. Reduced motion keeps the aura — the point of it is that a power is on, which
    /// is a fact and not a flourish — and only stops it moving.
    func wear(_ form: AuraForm) {
        guard form != self.form else { return }
        self.form = form
        look = ComposerAuraLook.of(form)
        stops = look?.metal.flatMap { [$0.red, $0.green, $0.blue] } ?? []
        gtk_widget_set_visible(area, isActive ? 1 : 0)
        relay()
    }

    /// The ring answering the moment its power lands, `delay` seconds from now: it burns at full
    /// and settles back to the form's breath.
    func flare(after delay: Double) {
        flareAt = Self.now + delay / TransformationStage.pace
    }

    /// Keeps the ring in `old`'s light for `delay` seconds more, until a climb's streaks meet, so
    /// the new form lands with the blow rather than under the run.
    func hold(_ old: AuraForm, for delay: Double) {
        let look = ComposerAuraLook.of(old)
        held = (look, look?.metal.flatMap { [$0.red, $0.green, $0.blue] } ?? [], Self.now + delay / TransformationStage.pace)
        relay()
    }

    /// Reads the desk's mind again, and lays the lap or takes it off accordingly.
    ///
    /// A tier stays picked for as long as the conversation lasts, so an aura that asked only at the
    /// moment it lit would keep turning for the rest of that conversation under a preference
    /// already changed — and would never start again for a desk that allowed movement back. What a
    /// desk asking for less is left with is the ring itself, lit and still: a power being on is a
    /// fact, and the fact is the edge rather than the travel around it. An aura whose power is off
    /// has no fact to draw, so it stays dark through the change.
    private func relay() {
        guard isActive else {
            lap.lift()
            return
        }
        guard lap.lay(on: area, meaning: .turning) else {
            paint(at: 0)
            return
        }
        paint(at: Self.now)
    }

    /// One frame of the lap, at the tempo everything in this app that moves runs at.
    ///
    /// The lap turns in seconds, not frames, so painting it past that tempo buys nothing an eye can
    /// keep — and on a fast display an uncapped aura redraws every pane it wraps at the panel's own
    /// rate. Which tick the tempo owes is ``ActivityTuning/wantsFrame(at:lastDrawn:)``'s answer and
    /// not a comparison of its own, because the interval falls exactly on a 60Hz and 120Hz tick
    /// boundary, where a bare comparison silently drops to two thirds of the rate.
    private func step() {
        let time = Self.now
        guard ActivityTuning.wantsFrame(at: time, lastDrawn: lastPainted) else { return }
        lastPainted = time
        paint(at: time)
    }

    private func paint(at time: Double) {
        guard let look else { return }
        if let held, time > 0, time < held.until { return paintHeld(held, landing: look, at: time) }
        held = nil
        let sample = time == 0 ? (phase: 0.0, glow: look.strength) : look.sample(at: time)
        let since = (time - flareAt) * TransformationStage.pace
        let swell = since >= 0 && since < Self.swellLife ? min(1, since / 0.06) * pow(1 - since / Self.swellLife, 2) : 0
        lay(time == 0 ? [] : bolts(look, at: time, sinceFlare: since), look)
        stops.withUnsafeBufferPointer { buffer in
            tailscode_aura_set(
                area, sample.phase, sample.glow + (1 - sample.glow) * 0.5 * swell, buffer.baseAddress,
                Int32(look.metal.count))
        }
    }

    private static let swellLife = 0.55

    /// The ring as it was before a climb, or dark when it was not lit, until the climb lands.
    private func paintHeld(
        _ held: (look: ComposerAuraLook?, stops: [Double], until: Double), landing: ComposerAuraLook, at time: Double
    ) {
        guard let before = held.look else {
            lay([], landing)
            tailscode_aura_set(area, 0, 0, stops, Int32(landing.metal.count))
            return
        }
        let sample = before.sample(at: time)
        lay([], before)
        held.stops.withUnsafeBufferPointer { buffer in
            tailscode_aura_set(area, sample.phase, sample.glow, buffer.baseAddress, Int32(before.metal.count))
        }
    }

    /// Bolts lit this frame: the crackling at rest and, for a moment after an impact, the burst.
    private func bolts(_ look: ComposerAuraLook, at time: Double, sinceFlare: Double) -> [(ComposerSpark, Double)] {
        var lit = look.crackling(at: time).map { ($0.spark, $0.light) }
        if sinceFlare >= 0, sinceFlare < look.burstSeconds {
            lit += look.burst.compactMap { spark in
                let light = spark.light(at: sinceFlare)
                return light > 0 ? (spark, light) : nil
            }
        }
        return lit
    }

    /// Hands the bolts to the drawing area. Its drawing ends at the prompt box's edge, so a fork
    /// leaps into the box rather than out of it and losing itself past the edge.
    private func lay(_ bolts: [(ComposerSpark, Double)], _ look: ComposerAuraLook) {
        let width = Double(gtk_widget_get_width(area)), height = Double(gtk_widget_get_height(area))
        guard width > 2, height > 2 else { return }
        let loop = EdgeLoop(width: width - 2, height: height - 2, radius: 0)
        var points: [Double] = [], lengths: [Int32] = [], lights: [Double] = []
        for (spark, light) in bolts {
            for stroke in spark.strokes(on: loop, leaping: -0.7) {
                points += stroke.flatMap { [$0.x + 1, $0.y + 1] }
                lengths.append(Int32(stroke.count))
                lights.append(light)
            }
        }
        let ink = look.boltInk(dark: MatrixTheme.palette.isDark)
        let core = [ink.line.red, ink.line.green, ink.line.blue]
        let glow = [ink.light.red, ink.light.green, ink.light.blue]
        tailscode_aura_set_bolts(area, points, lengths, lights, Int32(lengths.count), core, glow)
    }
}
