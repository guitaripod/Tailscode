import CAdw
import CGtkShim
import Foundation

/// `colosseum=bench:<seconds>`: how the Colosseum draws, as one line of numbers. What its own thread
/// and the GPU spent on a frame and the beats that found none ready, how evenly the window put the
/// frames up and what each cost the interface's thread, and how much of a core the whole app took.
enum ColosseumBench {
    static func run(seconds: Double) {
        guard let door = ColosseumDoor.shared, let view = door.view, let root = gtk_widget_get_root(view.widget),
            tailscode_frame_meter_start(ptr(UnsafeMutableRawPointer(root))) != 0
        else { return say("COLOSSEUM bench: it is not open") }
        _ = view.glass.takeSpent()
        let began = processSeconds()
        Gtk.after(UInt32(min(600, max(0.1, seconds)) * 1000)) {
            let spent = view.glass.takeSpent(), took = processSeconds() - began
            say(line(spent, took: took, screen: view.glass.screen.width, by: view.glass.screen.height))
        }
    }

    private static func line(_ spent: ColosseumGlass.Spent, took: Double, screen width: Double, by height: Double) -> String {
        let capacity = 65_536
        var gaps = [Double](repeating: 0, count: capacity), cycles = gaps, layouts = gaps
        var main = 0.0, elapsed = 0.0, refresh = 0.0
        let count = Int(tailscode_frame_meter_stop(&gaps, &cycles, &layouts, Int32(capacity), &main, &elapsed, &refresh))
        let between = gaps.prefix(count).sorted(), cycle = cycles.prefix(count).sorted()
        let frames = Double(max(1, spent.frames)), span = max(elapsed, 0.001)
        func at(_ values: [Double], _ share: Double) -> Double {
            values.isEmpty ? 0 : values[min(values.count - 1, Int(Double(values.count) * share))]
        }
        return String(
            format: "COLOSSEUM bench %.0fx%.0f fps=%.1f of %.1f late=%d drawn=%d | thread %.2f ms, gpu %.2f ms a frame"
                + " | gap median=%.2f p99=%.2f max=%.2f | interface cycle mean=%.2f p99=%.2f max=%.2f, %.1f%% of a core | app %.1f%% of a core",
            width, height, Double(count) / span, refresh > 0 ? 1000 / refresh : 0, spent.late, spent.frames, spent.seconds * 1000 / frames,
            spent.gpu / frames, at(between, 0.5), at(between, 0.99), between.last ?? 0,
            cycle.isEmpty ? 0 : cycle.reduce(0, +) / Double(cycle.count), at(cycle, 0.99), cycle.last ?? 0, main / span / 10, took / span * 100)
    }

    private static func processSeconds() -> Double {
        var spec = timespec()
        clock_gettime(CLOCK_PROCESS_CPUTIME_ID, &spec)
        return Double(spec.tv_sec) + Double(spec.tv_nsec) / 1e9
    }

    private static func say(_ line: String) {
        FileHandle.standardOutput.write(Data((line + "\n").utf8))
        AppLog.write(.ui, line)
    }
}
