import CAdw
import CGtkShim
import Foundation

/// `chooser-bench=<rounds>`: how All models comes and goes, as numbers. Each round opens the
/// chooser the way the pill's "All models" does and stamps every frame the window paints: the
/// start (the press to the first frame the sheet moves in, where the room is built and nothing
/// moves yet), the motion until it rests, and the settling after it (the rows the list adds once
/// it has risen), each on a line of its own. It holds the chooser open and still, then closes it
/// and reads the same three: the start, the motion until it has gone, and the room let go of after.
/// Each phase prints the call's own cost, the wait to the first painted frame, the frames and their
/// gaps against the display's refresh, the paint cycle, and the main thread's and the whole
/// process's CPU, so a drop and a watt are both read off one line.
enum ChooserBench {
    static func run(
        rounds: Int, rest: UInt32 = 1000,
        before: @escaping @Sendable (@escaping @Sendable () -> Void) -> Void = { $0() },
        open: @escaping @Sendable () -> Void
    ) {
        guard let stack = SheetStack.shared else {
            say("CHOOSER bench no sheet stack")
            return
        }
        let run = Run(layer: stack.chooserLayer, rounds: max(1, rounds), rest: rest, before: before, open: open)
        Gtk.after(300) { run.round(0) }
    }

    /// How long the settling after a move is metered: the rows the list adds after it rises and
    /// the room let go of after it leaves, kept apart from the move so a slow idle frame after the
    /// sheet has stopped never reads as a drop in its motion.
    private static let tail: UInt32 = 400

    private enum Phase: String {
        case idle
        case openStart = "open-start"
        case open
        case openSettle = "open-settle"
        case rest
        case closeStart = "close-start"
        case close
        case closeSettle = "close-settle"
    }

    private struct Reading {
        var call = 0.0
        var first = 0.0
        var span = 0.0
        var frames = 0
        var gaps: [Double] = []
        var cycles: [Double] = []
        var layouts: [Double] = []
        var mainCPU = 0.0
        var processCPU = 0.0
        var refresh = 0.0
    }

    private final class Run: @unchecked Sendable {
        let layer: SheetLayer
        let rounds: Int
        let rest: UInt32
        let before: @Sendable (@escaping @Sendable () -> Void) -> Void
        let open: @Sendable () -> Void
        var readings: [Phase: [Reading]] = [:]

        init(
            layer: SheetLayer, rounds: Int, rest: UInt32,
            before: @escaping @Sendable (@escaping @Sendable () -> Void) -> Void,
            open: @escaping @Sendable () -> Void
        ) {
            self.before = before
            self.layer = layer
            self.rounds = rounds
            self.rest = rest
            self.open = open
        }

        func round(_ index: Int) {
            guard index < rounds else {
                finish()
                return
            }
            let run = self
            guard index > 0 || readings[.idle] != nil else {
                measure(.idle, act: {}, until: nil, hold: 1000) { run.round(index) }
                return
            }
            before { run.press(index) }
        }

        private func press(_ index: Int) {
            let run = self
            let rested: @Sendable () -> Bool = { run.layer.state == .open && !run.layer.isMoving }
            let gone: @Sendable () -> Bool = { run.layer.state == .closed }
            measure(.openStart, act: { run.open() }, until: { run.layer.isTravelling || rested() }) {
                run.measure(.open, act: {}, until: rested) {
                    run.measure(.openSettle, act: {}, until: nil, hold: ChooserBench.tail) {
                        run.measure(.rest, act: {}, until: nil, hold: run.rest) {
                            run.measure(
                                .closeStart, act: { ModelChooserWindow.open?.close() },
                                until: { run.layer.isTravelling || gone() }
                            ) {
                                run.measure(.close, act: {}, until: gone) {
                                    run.measure(.closeSettle, act: {}, until: nil, hold: ChooserBench.tail) {
                                        Gtk.after(500) { run.round(index + 1) }
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }

        private func measure(
            _ phase: Phase, act: () -> Void, until: (() -> Bool)?, hold: UInt32 = 0,
            then: @escaping @Sendable () -> Void
        ) {
            let window = layer.windowWidget
            guard tailscode_frame_meter_start(window) != 0 else {
                say("CHOOSER bench no meter")
                return
            }
            let began = now()
            let cpuBefore = processCPU()
            let first = FirstPaint(window: window, since: began)
            act()
            let call = now() - began
            let run = self
            let finishPhase: @Sendable () -> Void = {
                var reading = Reading()
                reading.call = call
                reading.first = first.at ?? -1
                reading.span = now() - began
                reading.processCPU = processCPU() - cpuBefore
                Self.stopMeter(into: &reading)
                run.readings[phase, default: []].append(reading)
                then()
            }
            if let until {
                Poll.every(window, deadline: began + 3000, done: until) { finishPhase() }
            } else {
                Gtk.after(hold) { finishPhase() }
            }
        }

        private static func stopMeter(into reading: inout Reading) {
            let capacity = 4096
            var gaps = [Double](repeating: 0, count: capacity)
            var cycles = [Double](repeating: 0, count: capacity)
            var layouts = [Double](repeating: 0, count: capacity)
            var cpu = 0.0
            var elapsed = 0.0
            var refresh = 0.0
            let count = Int(
                tailscode_frame_meter_stop(
                    &gaps, &cycles, &layouts, Int32(capacity), &cpu, &elapsed, &refresh))
            reading.gaps = Array(gaps.prefix(count))
            reading.cycles = Array(cycles.prefix(count))
            reading.layouts = Array(layouts.prefix(count))
            reading.frames = count + (reading.first >= 0 ? 1 : 0)
            reading.mainCPU = cpu
            reading.refresh = refresh
        }

        private func finish() {
            for phase in [Phase.idle, .openStart, .open, .openSettle, .rest, .closeStart, .close, .closeSettle] {
                guard let all = readings[phase], !all.isEmpty else { continue }
                say(Self.line(phase, all))
                if phase == .open || phase == .close,
                    let worst = all.max(by: { ($0.cycles.max() ?? 0) < ($1.cycles.max() ?? 0) })
                {
                    say(
                        "CHOOSER bench \(phase.rawValue) worst round cycles "
                            + worst.cycles.map { String(format: "%.1f", $0) }.joined(separator: " "))
                    say(
                        "CHOOSER bench \(phase.rawValue) worst round layouts "
                            + worst.layouts.map { String(format: "%.1f", $0) }.joined(separator: " "))
                }
                if phase == .open || phase == .close,
                    let worst = all.max(by: { ($0.gaps.max() ?? 0) < ($1.gaps.max() ?? 0) })
                {
                    say(
                        "CHOOSER bench \(phase.rawValue) worst round gaps "
                            + worst.gaps.map { String(format: "%.1f", $0) }.joined(separator: " "))
                }
            }
            say("CHOOSER bench done rounds=\(rounds)")
        }

        private static func line(_ phase: Phase, _ all: [Reading]) -> String {
            let refresh = all.map(\.refresh).max() ?? 0
            let budget = refresh > 0 ? refresh : 6.94
            let gaps = all.flatMap(\.gaps).sorted()
            let cycles = all.flatMap(\.cycles).sorted()
            let layouts = all.flatMap(\.layouts).sorted()
            let late = gaps.filter { $0 > budget * 1.5 }.count
            let overBudget = cycles.filter { $0 > budget }.count
            let rounds = Double(all.count)
            let span = all.map(\.span).reduce(0, +)
            let frames = all.map(\.frames).reduce(0, +)
            return String(
                format:
                    "CHOOSER bench %@ rounds=%d refresh=%.2f call p50=%.1f max=%.1f first-frame p50=%.1f max=%.1f span=%.0fms frames=%.1f fps=%.1f gap p50=%.2f p99=%.2f max=%.2f late=%d cycle p50=%.2f p99=%.2f max=%.2f over-budget=%d layout max=%.2f main-cpu=%.1fms process-cpu=%.1fms per round",
                phase.rawValue, all.count, refresh, at(all.map(\.call).sorted(), 0.5),
                all.map(\.call).max() ?? 0, at(all.map(\.first).sorted(), 0.5),
                all.map(\.first).max() ?? 0, span / rounds, Double(frames) / rounds,
                Double(frames) / max(span / 1000, 0.001), at(gaps, 0.5), at(gaps, 0.99),
                gaps.last ?? 0, late, at(cycles, 0.5), at(cycles, 0.99), cycles.last ?? 0,
                overBudget, layouts.last ?? 0, all.map(\.mainCPU).reduce(0, +) / rounds,
                all.map(\.processCPU).reduce(0, +) / rounds)
        }

        private static func at(_ values: [Double], _ fraction: Double) -> Double {
            values.isEmpty ? 0 : values[min(values.count - 1, Int(Double(values.count) * fraction))]
        }
    }

    /// The first frame the window's clock paints after a phase begins, in milliseconds from it.
    private final class FirstPaint: @unchecked Sendable {
        var at: Double?

        init(window: UnsafeMutablePointer<GtkWidget>, since: Double) {
            guard let clock = gtk_widget_get_frame_clock(window) else { return }
            Gtk.connect(UnsafeMutableRawPointer(clock), "after-paint") { [weak self] in
                guard let self, self.at == nil else { return }
                self.at = now() - since
            }
            gtk_widget_queue_draw(window)
        }
    }

    /// Checks a condition on every frame of the window's clock and calls back once it holds.
    private final class Poll: @unchecked Sendable {
        let deadline: Double
        let done: () -> Bool
        let then: @Sendable () -> Void

        init(deadline: Double, done: @escaping () -> Bool, then: @escaping @Sendable () -> Void) {
            self.deadline = deadline
            self.done = done
            self.then = then
        }

        static func every(
            _ widget: UnsafeMutablePointer<GtkWidget>, deadline: Double, done: @escaping () -> Bool,
            then: @escaping @Sendable () -> Void
        ) {
            let poll = Poll(deadline: deadline, done: done, then: then)
            _ = Gtk.releaseInstalled
            _ = tailscode_add_owned_tick(
                widget,
                { raw in
                    guard let raw else { return 0 }
                    let poll = Unmanaged<Poll>.fromOpaque(raw).takeUnretainedValue()
                    guard poll.done() || now() > poll.deadline else { return 1 }
                    let then = poll.then
                    Gtk.onMain { then() }
                    return 0
                }, Unmanaged.passRetained(poll).toOpaque())
        }
    }

    private static func processCPU() -> Double {
        var usage = rusage()
        getrusage(RUSAGE_SELF.rawValue, &usage)
        let user = Double(usage.ru_utime.tv_sec) * 1000 + Double(usage.ru_utime.tv_usec) / 1000
        let system = Double(usage.ru_stime.tv_sec) * 1000 + Double(usage.ru_stime.tv_usec) / 1000
        return user + system
    }

    private static func now() -> Double { Double(DispatchTime.now().uptimeNanoseconds) / 1e6 }

    private static func say(_ line: String) {
        FileHandle.standardOutput.write(Data((line + "\n").utf8))
        AppLog.write(.ui, line)
    }
}
