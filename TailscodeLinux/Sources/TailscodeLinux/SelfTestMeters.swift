import CAdw
import CGtkShim
import CodingAgentKit
import Foundation
import TailscodeCore

extension SelfTest {
    /// What the live meters promise without anybody looking: a meter seen for the first time
    /// charges up from empty and settles on its reading, a seen meter keeps the clock at its own
    /// tempo and draws only the frames that tempo owes, a meter out of sight is left on its still picture while the clock only
    /// watches, a desk that asks for stillness stops the clock, and a meter torn down leaves the
    /// stage.
    static func checkLiveMeters() throws -> Int {
        var checks = 0
        func expect(_ condition: Bool, _ label: String) throws {
            guard condition else { throw SelfTestFailure("live meters: \(label)") }
            checks += 1
        }
        guard gtk_init_check() != 0 else { return checks }
        let stage = MeterStage.shared
        var visible = Int32(TAILSCODE_METER_SEEN)
        stage.seeing = { _ in visible }
        stage.forcedLiveliness = .live
        defer {
            stage.seeing = nil
            stage.forcedLiveliness = nil
        }
        let gauge = UsageQuota.Gauge(
            key: "session", label: "Session", fraction: 0.62,
            resetsAt: Date(timeIntervalSince1970: 1_800_000_000 + 3 * 3600), trustedReset: true)
        let fresh = PaceRow.window(
            provider: "Selftest \(UUID().uuidString)", slug: "claude", gauge: gauge,
            now: Date(timeIntervalSince1970: 1_800_000_000))
        let bar = g_object_ref_sink(UnsafeMutableRawPointer(PaceBar.make(fresh, height: 10, glance: false)))
        try watchOneMeter(ptr(bar!), reading: fresh.fill, seeing: { visible = $0 }, expect)
        let enlisted = stage.enlistedCount
        g_object_unref(bar)
        stage.tick(at: MeterStage.now)
        try expect(stage.enlistedCount == enlisted - 1, "a bar torn down leaves the stage")

        var anchor: String?
        if case .implemented(let named) = ParityManifest.evidence(for: .liveMeters) { anchor = named }
        try expect(anchor == "MeterStage", "the manifest answers the live meters with MeterStage")
        return checks
    }

    /// The live meters' stage of the full run: says what held, or what did not, and answers how many
    /// stages failed.
    static func reportLiveMeters() -> Int {
        do {
            let checks = try checkLiveMeters()
            report(
                "live meters: \(checks) claims hold — a charge that settles, the meter's own tempo, a still picture out of sight and motion back in it, a desk held still, a bar that leaves"
            )
            return 0
        } catch {
            report("live meters: \(error)")
            return 1
        }
    }

    /// Drives one meter through its charge, its own tempo on a faster clock, going out of sight and
    /// coming back, and a desk held still, on a clock of its own so the run does not wait on real time. The meter is only
    /// borrowed here: nothing keeps it past the call, so its widget's teardown can end it.
    private static func watchOneMeter(
        _ widget: UnsafeMutablePointer<GtkWidget>, reading: Double,
        seeing: (Int32) -> Void, _ expect: (Bool, String) throws -> Void
    ) throws {
        let stage = MeterStage.shared
        guard let meter = LiveMeter.on(widget) else { throw SelfTestFailure("live meters: the bar carries no motion") }
        try expect(stage.enlistedCount >= 1, "a bar enlists on the stage")
        try expect((meter.lastFrame?.fill ?? 1) < 0.1, "a meter seen for the first time starts from empty")

        let start = MeterStage.now
        var interval: guint = 0
        for step in 1...240 { interval = stage.tick(at: start + Double(step) / 120) }
        try expect(abs((meter.lastFrame?.fill ?? 0) - reading) < 0.01, "the charge settles on the reading")
        let settled = meter.lastFrame?.tempo ?? .rest
        try expect(
            (settled == .drift || settled == .ambient) && interval == guint(1000 / settled.framesPerSecond),
            "a seen meter keeps the clock at its own tempo once it has settled")
        try expect((meter.lastFrame?.flow ?? 0) > 0, "light flows through a live meter")
        var drawn = 0
        var last = meter.lastDrawn
        for step in 1...240 {
            stage.tick(at: start + 2 + Double(step) / 120)
            if meter.lastDrawn != last { drawn += 1 }
            last = meter.lastDrawn
        }
        try expect(
            drawn >= 29 && drawn <= 61, "a settled meter draws at its own tempo on a faster clock, \(drawn) in 2 s")

        seeing(Int32(TAILSCODE_METER_HIDDEN))
        interval = stage.tick(at: start + 4.5)
        try expect(
            meter.lastFrame.map { $0.tempo == .rest && $0.flowPhase == 0 && $0.glint == nil && $0.sparks.isEmpty }
                == true,
            "a meter out of sight is left on its still picture")
        try expect(interval == MeterStage.watchInterval, "with nothing seen the clock only watches")

        seeing(Int32(TAILSCODE_METER_SEEN))
        stage.tick(at: start + 5)
        try expect(
            meter.lastDrawn == start + 5 && meter.lastFrame?.tempo != .rest,
            "a meter back in sight moves again on the next tick")
        stage.forcedLiveliness = .still
        stage.tick(at: start + 6)
        try expect(meter.lastFrame?.tempo == .rest, "a desk that asks for stillness gets a resting picture")
        stage.forcedLiveliness = .live
    }
}
