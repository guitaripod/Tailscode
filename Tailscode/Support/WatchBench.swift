#if DEBUG
import Darwin
import MidgarCore
import QuartzCore
import TailscodeCore
import TailscodeMetal
import UIKit

/// The measurement rig for the Agents wall: what one open wall costs the device in each state it
/// spends its time in, read on the device with no Instruments attached.
///
/// `TAILSCODE_WATCH_BENCH=<seconds>` with `--demo` and `TAILSCODE_WATCH=<scene>` measures `still`
/// (the wall as it is shown), `events` (the demo's gestures back to back) and `dimmed`, each for that
/// many seconds after two to settle, and writes one `WATCH_BENCH` line a phase to the performance
/// log: frames a second, the main thread's and the process's CPU in ms a second, a drawn frame's CPU
/// (median and p95) and the scene's part of it, GPU ms a frame, and the wall's own passes.
@MainActor
enum WatchBench {
    enum Phase: String, CaseIterable {
        case still, events, dimmed
    }

    private static var running = false
    private static var draws: [TimeInterval] = []
    private static var scenes: [TimeInterval] = []
    private static var passes = 0
    private static var passCPU: TimeInterval = 0

    static var isRunning: Bool { running }

    static func note(pass cpu: TimeInterval, since wall: CFTimeInterval) {
        guard running else { return }
        passes += 1
        passCPU += cpu
        MainSampler.shared?.report("Watch pass", since: wall, every: 10)
    }

    static func startIfAsked(_ wall: WatchViewController) {
        guard !running,
            let seconds = ProcessInfo.processInfo.environment["TAILSCODE_WATCH_BENCH"].flatMap(Double.init),
            seconds > 0, let metal = wall.metalView
        else { return }
        running = true
        let env = ProcessInfo.processInfo.environment
        if let skips = env["TAILSCODE_WALL_SKIP"] {
            WallRenderer.benchSkips = Set(skips.split(separator: ",").map(String.init))
        }
        if let scale = env["TAILSCODE_WALL_SCALE"].flatMap(Double.init), scale > 0 {
            metal.contentScaleFactor = scale
        }
        let phases = env["TAILSCODE_WATCH_BENCH_PHASES"].map { list in
            list.split(separator: ",").compactMap { Phase(rawValue: String($0)) }
        } ?? Phase.allCases
        let provider = metal.sceneProvider
        metal.sceneProvider = { t in
            let began = BoardBench.cpuTime()
            let wall = CACurrentMediaTime()
            let scene = provider?(t)
            scenes.append(BoardBench.cpuTime() - began)
            MainSampler.shared?.report("Watch scene", since: wall, every: 300)
            return scene
        }
        metal.onFrameDrawn = { draws.append($0) }
        Task { @MainActor [weak wall] in
            for phase in phases {
                guard let wall else { break }
                wall.enterBench(phase)
                try? await Task.sleep(for: .seconds(2))
                await measure(phase, seconds: seconds, wall: wall, metal: metal)
            }
            metal.onFrameDrawn = nil
            metal.sceneProvider = provider
            running = false
            MidgarLog.notice("WATCH_BENCH done", category: .performance)
        }
    }

    private static func measure(
        _ phase: Phase, seconds: Double, wall: WatchViewController, metal: WallMetalView
    ) async {
        draws.removeAll(keepingCapacity: true)
        scenes.removeAll(keepingCapacity: true)
        passes = 0
        passCPU = 0
        let threadsBefore = threadTimes()
        let gpuBefore = metal.gpuTally
        let mainBefore = BoardBench.cpuTime()
        let processBefore = processTime()
        let began = CACurrentMediaTime()
        var step = 0
        while CACurrentMediaTime() - began < seconds {
            if phase == .events {
                wall.playDemo(step: step)
                step += 1
            }
            try? await Task.sleep(for: .seconds(phase == .events ? 1.5 : 0.5))
        }
        let elapsed = CACurrentMediaTime() - began
        let gpuAfter = metal.gpuTally
        let gpuFrames = gpuAfter.frames - gpuBefore.frames
        let gpu = gpuFrames > 0 ? (gpuAfter.total - gpuBefore.total) / Double(gpuFrames) : 0
        let main = (BoardBench.cpuTime() - mainBefore) / elapsed
        let threads = busiestThreads(since: threadsBefore, over: elapsed)
        let process = (processTime() - processBefore) / elapsed
        let line = [
            "WATCH_BENCH \(phase.rawValue)",
            "s=\(format(elapsed, 1))",
            "cap=\(metal.framesPerSecond)",
            "fps=\(format(Double(draws.count) / elapsed, 1))",
            "main=\(ms(main))ms/s",
            "proc=\(ms(process))ms/s",
            "draw=\(ms(percentile(draws, 0.5)))/\(ms(percentile(draws, 0.95)))ms",
            "scene=\(ms(percentile(scenes, 0.5)))ms",
            "gpu=\(ms(gpu))ms",
            "gpuload=\(format(gpu * Double(gpuFrames) / elapsed * 100, 1))%",
            "passes=\(passes)/\(ms(passes > 0 ? passCPU / Double(passes) : 0))ms",
            "px=\(Int(metal.drawableSize.width))x\(Int(metal.drawableSize.height))",
            "skip=\(WallRenderer.benchSkips.sorted().joined(separator: "+"))",
            "thermal=\(ProcessInfo.processInfo.thermalState.rawValue)",
            "threads=[\(threads)]",
        ].joined(separator: " ")
        MidgarLog.notice(line, category: .performance)
    }

    /// Every thread's CPU time by its id, read through the task's own thread list.
    private static func threadTimes() -> [UInt64: (name: String, cpu: TimeInterval)] {
        var list: thread_act_array_t?
        var count: mach_msg_type_number_t = 0
        guard task_threads(mach_task_self_, &list, &count) == KERN_SUCCESS, let list else { return [:] }
        defer {
            for index in 0..<Int(count) { mach_port_deallocate(mach_task_self_, list[index]) }
            vm_deallocate(
                mach_task_self_, vm_address_t(UInt(bitPattern: list)),
                vm_size_t(Int(count) * MemoryLayout<thread_act_t>.stride))
        }
        var times: [UInt64: (name: String, cpu: TimeInterval)] = [:]
        for index in 0..<Int(count) {
            let thread = list[index]
            var basic = thread_basic_info()
            var basicCount = mach_msg_type_number_t(MemoryLayout<thread_basic_info>.size / MemoryLayout<integer_t>.size)
            let read = withUnsafeMutablePointer(to: &basic) {
                $0.withMemoryRebound(to: integer_t.self, capacity: Int(basicCount)) {
                    thread_info(thread, thread_flavor_t(THREAD_BASIC_INFO), $0, &basicCount)
                }
            }
            guard read == KERN_SUCCESS else { continue }
            var ident = thread_identifier_info()
            var identCount = mach_msg_type_number_t(
                MemoryLayout<thread_identifier_info>.size / MemoryLayout<integer_t>.size)
            let named = withUnsafeMutablePointer(to: &ident) {
                $0.withMemoryRebound(to: integer_t.self, capacity: Int(identCount)) {
                    thread_info(thread, thread_flavor_t(THREAD_IDENTIFIER_INFO), $0, &identCount)
                }
            }
            guard named == KERN_SUCCESS else { continue }
            var name = [CChar](repeating: 0, count: 64)
            if let pthread = pthread_from_mach_thread_np(thread) {
                pthread_getname_np(pthread, &name, name.count)
            }
            let cpu = TimeInterval(basic.user_time.seconds + basic.system_time.seconds)
                + TimeInterval(basic.user_time.microseconds + basic.system_time.microseconds) / 1_000_000
            let label = String(cString: name)
            times[ident.thread_id] = (label.isEmpty ? "#\(ident.thread_id % 10_000)" : label, cpu)
        }
        return times
    }

    private static func busiestThreads(
        since before: [UInt64: (name: String, cpu: TimeInterval)], over elapsed: TimeInterval
    ) -> String {
        threadTimes()
            .map { id, now in (now.name, (now.cpu - (before[id]?.cpu ?? 0)) / elapsed) }
            .filter { $0.1 > 0.002 }
            .sorted { $0.1 > $1.1 }
            .prefix(6)
            .map { "\($0.0)=\(ms($0.1))" }
            .joined(separator: ",")
    }

    private static func processTime() -> TimeInterval {
        var usage = rusage()
        getrusage(RUSAGE_SELF, &usage)
        let user = TimeInterval(usage.ru_utime.tv_sec) + TimeInterval(usage.ru_utime.tv_usec) / 1_000_000
        let system = TimeInterval(usage.ru_stime.tv_sec) + TimeInterval(usage.ru_stime.tv_usec) / 1_000_000
        return user + system
    }

    private static func percentile(_ values: [TimeInterval], _ rank: Double) -> TimeInterval {
        guard !values.isEmpty else { return 0 }
        let sorted = values.sorted()
        return sorted[min(sorted.count - 1, Int(Double(sorted.count - 1) * rank))]
    }

    private static func ms(_ seconds: TimeInterval) -> String { format(seconds * 1000, 2) }

    private static func format(_ value: Double, _ places: Int) -> String {
        String(format: "%.\(places)f", value)
    }
}

extension WatchViewController {
    /// Puts the wall in the state a bench phase measures.
    func enterBench(_ phase: WatchBench.Phase) {
        switch phase {
        case .still, .events:
            wake()
        case .dimmed:
            stage.dimNow(at: CACurrentMediaTime())
            syncWordsAlpha()
            updateCadence()
        }
    }
}
#endif
