#if DEBUG
    import Darwin
    import QuartzCore
    import TailscodeCore
    #if canImport(UIKit)
        import UIKit
    #endif

    /// What the Colosseum costs the machine it runs on, read there with no Instruments attached.
    ///
    /// `TAILSCODE_COLOSSEUM_BENCH=<seconds>` measures it at war for that long, then on its way out
    /// and in again four times, and says a `COLOSSEUM_BENCH` line for each:
    /// frames a second, how many came late, what a frame took on the thread that draws it (median,
    /// 95th, 99th and longest), the GPU's milliseconds a frame and its share of the time, and the
    /// processor's milliseconds a second for the main thread, the whole app and its busiest threads,
    /// and the app's instructions and cycles, which no clock's speed changes, and the milliwatts it is billed for.
    /// `TAILSCODE_COLOSSEUM_SKIP=aura,far` leaves the named programs out, and
    /// `TAILSCODE_COLOSSEUM_WEIGH=<frames>` then draws that many frames as fast as the GPU can, whole
    /// and once without each program, and says what each of them costs. `TAILSCODE_COLOSSEUM_HOLD=<rate>`
    /// draws that many frames a second for as long as the bench runs, off the screen, and counts those that
    /// were not done before the next was due: what a faster screen than this one would have missed. In between it
    /// says what the app holds and which textures of the GPU's that is, in megabytes.
    @MainActor
    public enum ColosseumBench {
        /// What the drawing thread leaves here.
        private final class Tally: @unchecked Sendable {
            private let lock = NSLock()
            private var costs: [Double] = []
            private var gaps: [Double] = []
            private var gpu = (seconds: 0.0, frames: 0)
            private var last: Double?

            func note(_ cost: Double, _ worked: (seconds: Double, frames: Int)) {
                let now = CACurrentMediaTime()
                lock.withLock {
                    costs.append(cost)
                    if let last { gaps.append(now - last) }
                    last = now
                    gpu.seconds += worked.seconds
                    gpu.frames += worked.frames
                }
            }

            func take() -> (costs: [Double], gaps: [Double], gpu: (seconds: Double, frames: Int)) {
                lock.withLock {
                    defer {
                        costs = []
                        gaps = []
                        gpu = (0, 0)
                        last = nil
                    }
                    return (costs, gaps, gpu)
                }
            }
        }

        private static var hasStarted = false

        /// Starts it on `world` the first time it is asked for; `home` is where the globe goes back to.
        public static func startIfAsked(
            on world: ColosseumMetalView, home: @escaping @MainActor () -> CGRect?, say: @escaping @MainActor (String) -> Void
        ) {
            let environment = ProcessInfo.processInfo.environment
            guard !hasStarted, let seconds = environment["TAILSCODE_COLOSSEUM_BENCH"].flatMap(Double.init), seconds > 0 else { return }
            hasStarted = true
            let tally = Tally()
            world.meter = { tally.note($0, $1) }
            let skipped = environment["TAILSCODE_COLOSSEUM_SKIP"]?.split(separator: ",").map(String.init) ?? []
            world.leavesOut = ColosseumProgram.allCases.filter { skipped.contains($0.name) }
            Task { @MainActor [weak world] in
                try? await Task.sleep(for: .seconds(3))
                say(await measure("war", tally: tally) { try? await Task.sleep(for: .seconds(seconds)) })
                guard let world else { return }
                say(memory(await world.keeps()))
                #if canImport(UIKit)
                    if let window = world.window { say("COLOSSEUM_BENCH moves " + moves(in: window)) }
                #endif
                say(
                    await measure("passage", tally: tally) {
                        for _ in 0..<4 {
                            world.leave(to: home(), fades: false)
                            try? await Task.sleep(for: .seconds(0.42))
                            world.release(opening: true, speed: 0)
                            try? await Task.sleep(for: .seconds(1.2))
                        }
                    })
                if let rate = environment["TAILSCODE_COLOSSEUM_HOLD"].flatMap(Double.init), rate > 0 { say(await hold(world, rate, seconds)) }
                if let frames = environment["TAILSCODE_COLOSSEUM_WEIGH"].flatMap(Int.init), frames > 0 { say(await weigh(world, frames)) }
                say("COLOSSEUM_BENCH done strays=\(world.strays)")
            }
        }

        /// What a small window onto it costs the app it lies in, asked for with `TAILSCODE_COLOSSEUM_GLIMPSE=<seconds>`:
        /// the app for that long with the window at war and for as long with nothing of it there, and what the main
        /// thread pays to stand it up again. `stand` puts it there or lets go of it whole.
        public static func startGlimpseIfAsked(
            on world: @escaping @MainActor () -> ColosseumMetalView?, stand: @escaping @MainActor (Bool) -> Void, say: @escaping @MainActor (String) -> Void
        ) {
            guard !hasStarted, let seconds = ProcessInfo.processInfo.environment["TAILSCODE_COLOSSEUM_GLIMPSE"].flatMap(Double.init), seconds > 0
            else { return }
            hasStarted = true
            let tally = Tally()
            Task { @MainActor in
                try? await Task.sleep(for: .seconds(6))
                for round in 1...2 {
                    world()?.meter = { tally.note($0, $1) }
                    say(await measure("glimpse\(round)", tally: tally) { try? await Task.sleep(for: .seconds(seconds)) })
                    if let kept = await world()?.keeps() { say(memory(kept)) }
                    stand(false)
                    try? await Task.sleep(for: .seconds(2))
                    say(await measure("without\(round)", tally: tally) { try? await Task.sleep(for: .seconds(seconds)) })
                    say(memory([]))
                    let began = CACurrentMediaTime(), main = threadTime()
                    stand(true)
                    say("COLOSSEUM_BENCH stood ms=\(ms(CACurrentMediaTime() - began)) main=\(ms(threadTime() - main))")
                    try? await Task.sleep(for: .seconds(3))
                }
                say("COLOSSEUM_BENCH done")
            }
        }

        #if canImport(UIKit)
            /// Everything else in `window` that an animation still turns, by the views it stands in.
            private static func moves(in window: UIWindow) -> String {
                var found: [String: Int] = [:]
                var pending: [(layer: CALayer, path: [String])] = [(window.layer, [])]
                while let (layer, path) = pending.popLast() {
                    let name = String(describing: type(of: layer.delegate.map { $0 as AnyObject } ?? layer))
                    let path = path + [name]
                    let isOwn = String(describing: type(of: layer)).hasPrefix("RB")
                    if isOwn || !(layer.animationKeys() ?? []).isEmpty {
                        let hidden = layer.isHidden || layer.opacity == 0 ? "(hidden)" : ""
                        found[path.suffix(4).joined(separator: " ") + (isOwn ? "[symbol]" : "") + hidden, default: 0] += 1
                    }
                    for child in layer.sublayers ?? [] { pending.append((child, path)) }
                }
                return found.sorted { $0.key < $1.key }.map { "\($0.key) ×\($0.value)" }.joined(separator: ", ")
            }
        #endif

        private static func memory(_ kept: [(name: String, bytes: Int)]) -> String {
            let mb = { (bytes: Int) in format(Double(bytes) / 1_048_576, 1) }
            return (["COLOSSEUM_BENCH memory app=\(mb(Int(usage().ri_phys_footprint)))", "textures=\(mb(kept.reduce(0) { $0 + $1.bytes }))"]
                + kept.filter { $0.bytes > 1 << 19 }.map { "\($0.name)=\(mb($0.bytes))" }).joined(separator: " ")
        }

        private static func weigh(_ world: ColosseumMetalView, _ frames: Int) async -> String {
            let programs = ColosseumProgram.allCases
            let costs = await world.weigh(frames, leaving: [programs] + programs.map { [$0] })
            guard costs.count == programs.count + 1 else { return "COLOSSEUM_BENCH weigh nothing" }
            let whole = costs[0].whole
            let shares = zip(programs, costs.dropFirst()).map { ($0.name, whole * (1 - $1.left / $1.whole)) }.sorted { $0.1 > $1.1 }
            return (["COLOSSEUM_BENCH weigh whole=\(format(whole, 2))/\(format(costs[costs.count - 1].whole, 2))", "empty=\(format(costs[0].left, 2))"]
                + shares.map { "\($0.0)=\(format($0.1, 2))" }).joined(separator: " ")
        }

        private static func hold(_ world: ColosseumMetalView, _ rate: Double, _ seconds: Double) async -> String {
            let before = work(), frames = await world.hold(rate, for: seconds), after = work()
            guard !frames.isEmpty else { return "COLOSSEUM_BENCH hold nothing" }
            let spread = { (values: [Double]) in
                [0.5, 0.95, 0.99, 1].map { ms(percentile(values, $0)) }.joined(separator: "/")
            }
            let each = { (after: UInt64, before: UInt64) in format(Double(after - before) / 1e6 / Double(frames.count), 2) }
            return [
                "COLOSSEUM_BENCH hold", "rate=\(format(rate, 0))", "frames=\(frames.count)", "late=\(frames.count { $0.done > 1 / rate })",
                "cpu=\(spread(frames.map(\.cpu)))", "gpu=\(spread(frames.map(\.gpu)))", "done=\(spread(frames.map(\.done)))",
                "minstr=\(each(after.instructions, before.instructions))/frame", "mcycles=\(each(after.cycles, before.cycles))/frame",
                "thermal=\(ProcessInfo.processInfo.thermalState.rawValue)",
            ].joined(separator: " ")
        }

        private static func measure(_ name: String, tally: Tally, _ body: () async -> Void) async -> String {
            _ = tally.take()
            let main = threadTime(), whole = processTime(), work = work(), began = CACurrentMediaTime(), threads = threadTimes()
            await body()
            let lasted = CACurrentMediaTime() - began
            let busiest = threadTimes().map { ($0.key, $0.value - (threads[$0.key] ?? 0)) }.sorted { $0.1 > $1.1 }.prefix(6)
            let (costs, gaps, gpu) = tally.take()
            let worked = self.work()
            let perSecond = { (after: UInt64, before: UInt64, unit: Double) in format(Double(after - before) / unit / lasted, 0) }
            let usual = percentile(gaps, 0.5)
            let late = gaps.filter { $0 > usual * 1.6 }.count
            return [
                "COLOSSEUM_BENCH \(name)", "s=\(format(lasted, 1))", "fps=\(format(Double(costs.count) / lasted, 1))", "late=\(late)",
                "gap=\(ms(usual))/\(ms(percentile(gaps, 0.99)))/\(ms(gaps.max() ?? 0))",
                "cpu=\(ms(percentile(costs, 0.5)))/\(ms(percentile(costs, 0.95)))/\(ms(percentile(costs, 0.99)))/\(ms(costs.max() ?? 0))",
                "gpu=\(ms(gpu.frames > 0 ? gpu.seconds / Double(gpu.frames) : 0))", "gpuload=\(format(gpu.seconds / lasted * 100, 1))%",
                "main=\(ms((threadTime() - main) / lasted))ms/s", "app=\(ms((processTime() - whole) / lasted))ms/s",
                "minstr=\(perSecond(worked.instructions, work.instructions, 1e6))/s", "mcycles=\(perSecond(worked.cycles, work.cycles, 1e6))/s",
                "mwatt=\(perSecond(worked.energy, work.energy, 1e6))",
                "thermal=\(ProcessInfo.processInfo.thermalState.rawValue)",
                "threads=" + busiest.map { "\($0.0):\(ms($0.1 / lasted))" }.joined(separator: ","),
            ].joined(separator: " ")
        }

        /// The processor's seconds each thread has had, by name; those without one go by their number.
        private static func threadTimes() -> [String: Double] {
            var list: thread_act_array_t?
            var count: mach_msg_type_number_t = 0
            guard task_threads(mach_task_self_, &list, &count) == KERN_SUCCESS, let list else { return [:] }
            defer { vm_deallocate(mach_task_self_, vm_address_t(bitPattern: list), vm_size_t(count) * vm_size_t(MemoryLayout<thread_t>.stride)) }
            var times: [String: Double] = [:]
            for index in 0..<Int(count) {
                defer { mach_port_deallocate(mach_task_self_, list[index]) }
                var info = thread_extended_info()
                var size = mach_msg_type_number_t(MemoryLayout<thread_extended_info>.size / MemoryLayout<natural_t>.size)
                let known = withUnsafeMutablePointer(to: &info) { pointer in
                    pointer.withMemoryRebound(to: integer_t.self, capacity: Int(size)) {
                        thread_info(list[index], thread_flavor_t(THREAD_EXTENDED_INFO), $0, &size)
                    }
                }
                guard known == KERN_SUCCESS else { continue }
                let name = withUnsafeBytes(of: info.pth_name) { String(decoding: $0.prefix { $0 != 0 }, as: UTF8.self) }
                let seconds = Double(info.pth_user_time + info.pth_system_time) / 1e9
                times[name.isEmpty ? "#\(list[index])" : name.replacingOccurrences(of: " ", with: "_"), default: 0] += seconds
            }
            return times
        }

        /// What the whole app has asked of the processor so far, and the charge it is billed for in nanojoules.
        private static func work() -> (instructions: UInt64, cycles: UInt64, energy: UInt64) {
            let info = usage()
            return (info.ri_instructions, info.ri_cycles, info.ri_billed_energy)
        }

        /// What the system counts of the whole app, or nothing at all.
        private static func usage() -> rusage_info_v4 {
            var info = rusage_info_v4()
            _ = withUnsafeMutablePointer(to: &info) { processUsage(getpid(), RUSAGE_INFO_V4, UnsafeMutableRawPointer($0)) }
            return info
        }

        private static func percentile(_ values: [Double], _ share: Double) -> Double {
            guard !values.isEmpty else { return 0 }
            return values.sorted()[min(values.count - 1, Int(Double(values.count) * share))]
        }

        private static func threadTime() -> Double { Double(clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID)) / 1e9 }
        private static func processTime() -> Double { Double(clock_gettime_nsec_np(CLOCK_PROCESS_CPUTIME_ID)) / 1e9 }
        private static func ms(_ seconds: Double) -> String { format(seconds * 1000, 2) }
        private static func format(_ value: Double, _ digits: Int) -> String { String(format: "%.\(digits)f", value) }
    }

    @_silgen_name("proc_pid_rusage")
    private func processUsage(_ process: pid_t, _ flavor: Int32, _ info: UnsafeMutableRawPointer) -> Int32
#endif
