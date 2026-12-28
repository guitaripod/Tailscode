import CAdw
import CGtkShim
import Foundation
import TailscodeCore

/// The pane's other hand: it holds the light its chat's power gives the prompt box and turns it,
/// a band of the level's metal (`PowerRing`) that breathes, lights its marks along the edge where
/// the design has any, and throws a burst of them all the way round with its glow swelling when a
/// transformation lands. How it looks is read from the person's setting (`Power.current`), and read
/// again when they change it.
///
/// Frames come from `gtk_widget_add_tick_callback`, like every other moving thing here, and the
/// phase is read off the monotonic clock rather than counted up frame by frame — a dropped frame
/// then costs a frame and not the rhythm, which is the difference between light travelling around
/// a box and something stuttering around it. A widget with no frame clock is a widget nobody can
/// see, so a pane tiled behind another stops painting on its own.
final class AuraPainter: @unchecked Sendable {
    private let area: UnsafeMutablePointer<GtkWidget>
    private var look: PowerRing?
    private var stops: [Double] = []
    private var lastPainted = 0.0
    private var flareAt = -Double.infinity
    private var held: (look: PowerRing?, stops: [Double], until: Double)?
    private(set) var tier = PowerTier.rest
    private var watch: PowerWatch?
    private lazy var lap = RepeatingMotion { [weak self] in self?.step() }

    init() {
        area = tailscode_aura_new()
        gtk_widget_set_visible(area, 0)
        paint(at: 0)
        RepeatingMotion.watch(area) { [weak self] in self?.relay() }
        watch = PowerWatch { [weak self] in self?.dress() }
    }

    /// The ring itself, for the overlay that lays it over the prompt box.
    var widget: UnsafeMutablePointer<GtkWidget> { area }

    /// Whether the ring is turning right now, for a harness that has to prove it rather than watch
    /// it — a lit ring and a turning one are the same picture in any one frame.
    var isTurning: Bool { lap.isTurning }

    private static var now: Double { Double(g_get_monotonic_time()) / 1_000_000 }

    /// Whether the box is lit at all.
    var isActive: Bool { look != nil }

    /// Wears `tier`. Reduced motion keeps the aura — the point of it is that a power is on, which
    /// is a fact and not a flourish — and only stops it moving.
    func wear(_ tier: PowerTier) {
        guard tier != self.tier else { return }
        self.tier = tier
        dress()
    }

    /// Reads what the tier worn looks like as power is set now, for a change of either.
    func dress() {
        look = Power.current.ring(tier)
        stops = Self.stops(look)
        gtk_widget_set_visible(area, isActive ? 1 : 0)
        relay()
    }

    private static func stops(_ look: PowerRing?) -> [Double] {
        look?.metal.flatMap { [$0.red, $0.green, $0.blue] } ?? []
    }

    /// The ring answering the moment its power lands, `delay` seconds from now: it burns at full
    /// and settles back to the level's breath.
    func flare(after delay: Double) {
        flareAt = Self.now + delay / TransformationStage.pace
    }

    /// Keeps the ring in `old`'s light for `delay` seconds more, until a climb's streaks meet, so
    /// the new level lands with the blow rather than under the run.
    func hold(_ old: PowerTier, for delay: Double) {
        let look = Power.current.ring(old)
        held = (look, Self.stops(look), Self.now + delay / TransformationStage.pace)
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
    /// boundary, where a bare comparison silently drops to two thirds of the rate. A power landing is
    /// over in half a second beside light that runs at the display's own rate, so it is drawn at that.
    private func step() {
        let time = Self.now
        guard isAnswering(at: time) || ActivityTuning.wantsFrame(at: time, lastDrawn: lastPainted) else { return }
        lastPainted = time
        paint(at: time)
    }

    /// Whether the ring is waiting for its power to land or still burning with it.
    private func isAnswering(at time: Double) -> Bool {
        if let held, time < held.until { return true }
        let since = (time - flareAt) * TransformationStage.pace
        return since >= 0 && since < max(Self.swellLife, look?.burstSeconds ?? 0)
    }

    private func paint(at time: Double) {
        guard let look else { return }
        if let held, time > 0, time < held.until { return paintHeld(held, landing: look, at: time) }
        held = nil
        let sample = time == 0 ? (phase: 0.0, glow: look.strength) : look.sample(at: time)
        let since = (time - flareAt) * TransformationStage.pace
        let swell = since >= 0 && since < Self.swellLife ? min(1, since / 0.06) * pow(1 - since / Self.swellLife, 2) : 0
        lay(time == 0 ? [] : marks(look, at: time, sinceFlare: since), look)
        stops.withUnsafeBufferPointer { buffer in
            tailscode_aura_set(
                area, sample.phase, sample.glow + (1 - sample.glow) * 0.5 * swell, buffer.baseAddress,
                Int32(look.metal.count))
        }
    }

    private static let swellLife = 0.55

    /// The ring as it was before a climb, or dark when it was not lit, until the climb lands.
    private func paintHeld(
        _ held: (look: PowerRing?, stops: [Double], until: Double), landing: PowerRing, at time: Double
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

    /// Marks lit this frame: the ones at rest and, for a moment after an impact, the burst.
    private func marks(_ look: PowerRing, at time: Double, sinceFlare: Double) -> [(RingMark, Double)] {
        var lit = look.crackling(at: time).map { ($0.spark, $0.light) }
        if sinceFlare >= 0, sinceFlare < look.burstSeconds {
            lit += look.burst.compactMap { spark in
                let light = spark.light(at: sinceFlare)
                return light > 0 ? (spark, light) : nil
            }
        }
        return lit
    }

    /// Hands the marks and the weight of `look`'s lines to the ring. Its drawing ends at the
    /// prompt box's edge, so what leaps out of the ring leaps into the box instead of losing itself
    /// past the edge.
    private func lay(_ marks: [(RingMark, Double)], _ look: PowerRing) {
        tailscode_aura_set_weight(area, look.weight)
        let width = Double(gtk_widget_get_width(area)), height = Double(gtk_widget_get_height(area))
        guard width > 2, height > 2 else { return }
        let loop = EdgeLoop(width: width - 2, height: height - 2, radius: 0)
        var points: [Double] = [], lengths: [Int32] = [], lights: [Double] = []
        for (mark, light) in marks {
            for stroke in mark.strokes(on: loop, leaping: -0.7) {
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
