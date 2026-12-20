import CAdw
import CGtkShim
import Foundation
import TailscodeCore

/// One bar's motion: Core's `MeterMotion` for the reading it shows, handed to its GSK widget a
/// frame at a time by ``MeterStage``. The widget owns it through its own data, so a bar torn down
/// with its panel takes its motion with it and leaves the stage on the next tick.
final class LiveMeter {
    static let key = "tailscode-live-meter"

    let id: String
    let calm: Bool
    let widget: UnsafeMutablePointer<GtkWidget>
    private var motion: MeterMotion
    fileprivate var lastTempo: MeterTempo = .brisk
    fileprivate var dirty = true
    private(set) var lastFrame: MeterFrame?

    private init(widget: UnsafeMutablePointer<GtkWidget>, id: String, calm: Bool, motion: MeterMotion) {
        self.widget = widget
        self.id = id
        self.calm = calm
        self.motion = motion
    }

    /// Puts a motion on `widget` for `reading`, springing from wherever the same meter was last
    /// shown (from empty the first time it is ever seen), and enlists it on the stage.
    @discardableResult
    static func attach(
        to widget: UnsafeMutablePointer<GtkWidget>, reading: MeterReading, id: String, calm: Bool
    ) -> LiveMeter {
        let start = MeterStage.shared.entrances ? MeterMemory.shared.start(for: id) : nil
        let meter = LiveMeter(
            widget: widget, id: id, calm: calm, motion: MeterMotion(id: id, reading: reading, from: start))
        MeterMemory.shared.remember(reading.head, for: id)
        g_object_set_data_full(
            ptr(widget), key, Unmanaged.passRetained(meter).toOpaque(),
            { raw in
                guard let raw else { return }
                Unmanaged<LiveMeter>.fromOpaque(raw).release()
            })
        RepeatingMotion.watch(widget) { MeterStage.shared.wake() }
        MeterStage.shared.enlist(meter)
        return meter
    }

    static func on(_ widget: UnsafeMutablePointer<GtkWidget>) -> LiveMeter? {
        guard let raw = g_object_get_data(ptr(widget), key) else { return nil }
        return Unmanaged<LiveMeter>.fromOpaque(raw).takeUnretainedValue()
    }

    fileprivate func frame(at time: Double, _ liveliness: MeterLiveliness) -> MeterFrame {
        motion.frame(at: time, liveliness: liveliness)
    }

    fileprivate func draw(_ frame: MeterFrame) {
        lastFrame = frame
        dirty = false
        var drawn = TailscodeMeterFrame(
            fill: frame.fill, chip_from: frame.chipFrom, chip_to: frame.chipTo, chip: frame.chip,
            flow_phase: frame.flowPhase, flow: frame.flow, flow_spacing: MeterTuning.flowSpacing,
            glint: frame.glint ?? -1, glint_strength: frame.glintStrength, heat: frame.heat,
            breath: frame.breath, overload: frame.overload, crackle: frame.crackle, march: frame.march)
        let sparks = frame.sparks.prefix(Int(tailscode_meter_spark_capacity()))
            .flatMap { [$0.back, $0.rise, $0.radius, $0.alpha] }
        sparks.withUnsafeBufferPointer { buffer in
            tailscode_meter_set_frame(widget, &drawn, buffer.baseAddress, Int32(buffer.count / 4))
        }
    }
}

/// The one clock every Linux meter moves on, the GTK peer of the Apple apps' Metal stage: it runs
/// at the fastest tempo any meter somebody can see asks for (thirty frames for the ambient light,
/// a hundred and twenty while a reading springs), polls twice a second while the only meters left
/// are scrolled away or in a window that is not in front, and stops once nothing moves or nothing
/// is left. A meter that goes out of sight is left on a still picture, and the desk's reduced
/// motion or the governor's shed level hold every meter still.
final class MeterStage {
    /// Safe without isolation because every caller is on the GTK thread: the widgets, the GLib
    /// clock and the animation watch all run on the default main context.
    nonisolated(unsafe) static let shared = MeterStage()
    static let watchInterval: guint = 500

    private struct Entry {
        weak var meter: LiveMeter?
    }

    private var entries: [Entry] = []
    private var clock: guint = 0
    private(set) var interval: guint = 0
    /// Whether a meter seen for the first time charges up from empty, off for a harness that wants
    /// a reading drawn where it is.
    var entrances = true
    /// A liveliness every meter takes instead of its own, for a harness.
    var forcedLiveliness: MeterLiveliness?
    /// Stands in for the widget's own visibility, for a harness on a display with no window manager.
    var seeing: ((UnsafeMutablePointer<GtkWidget>) -> Int32)?
    private(set) var ticks = 0
    private(set) var draws = 0

    private init() {
        tailscode_meter_set_cells_rule { length, thickness in
            Int32(MeterCells.bar(length: length, thickness: thickness))
        }
    }

    static var now: Double { Double(g_get_monotonic_time()) / 1_000_000 }

    var enlistedCount: Int { entries.filter { $0.meter != nil }.count }
    var isRunning: Bool { clock != 0 }

    func enlist(_ meter: LiveMeter) {
        entries.removeAll { $0.meter == nil }
        entries.append(Entry(meter: meter))
        meter.draw(meter.frame(at: Self.now, liveliness(for: meter)))
        wake()
    }

    /// Runs a tick soon, whatever the clock was doing.
    func wake() {
        guard interval != guint(1000 / MeterTempo.brisk.framesPerSecond) else { return }
        restart(guint(1000 / MeterTempo.brisk.framesPerSecond))
    }

    func resetStats() {
        ticks = 0
        draws = 0
    }

    private func liveliness(for meter: LiveMeter) -> MeterLiveliness {
        if let forcedLiveliness { return forcedLiveliness }
        return MeterLiveliness.resolve(calm: meter.calm, holdsStill: !RepeatingMotion.allowed)
    }

    /// One pass over every meter at `time`: draws what is seen and moving, leaves a still picture
    /// on what went out of sight, and answers the interval the clock should run at next, 0 to stop.
    @discardableResult
    func tick(at time: Double) -> guint {
        ticks += 1
        entries.removeAll { $0.meter == nil }
        var wanted = MeterTempo.rest
        var watching = false
        for entry in entries {
            guard let meter = entry.meter else { continue }
            let liveliness = liveliness(for: meter)
            if (seeing?(meter.widget) ?? tailscode_meter_visibility(meter.widget)) == Int32(TAILSCODE_METER_SEEN) {
                let frame = meter.frame(at: time, liveliness)
                if meter.dirty || frame.tempo != .rest || meter.lastTempo != .rest {
                    meter.draw(frame)
                    draws += 1
                }
                meter.lastTempo = frame.tempo
                wanted = max(wanted, frame.tempo)
            } else {
                if meter.dirty || meter.lastTempo != .rest {
                    meter.draw(meter.frame(at: time, .still))
                    meter.lastTempo = .rest
                    draws += 1
                }
                if liveliness != .still { watching = true }
            }
        }
        if wanted != .rest { return guint(1000 / wanted.framesPerSecond) }
        return watching ? Self.watchInterval : 0
    }

    private func fired() -> Bool {
        let next = tick(at: Self.now)
        if next == interval { return true }
        clock = 0
        interval = 0
        if next != 0 { restart(next) }
        return false
    }

    private func restart(_ next: guint) {
        if clock != 0 { tailscode_meter_clock_stop(clock) }
        interval = next
        clock = tailscode_meter_clock_start(
            next,
            { _ in MeterStage.shared.fired() ? 1 : 0 }, nil)
    }
}
