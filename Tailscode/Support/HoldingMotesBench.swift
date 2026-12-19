import Foundation
import Metal
import MidgarCore
import TailscodeCore
import UIKit

#if DEBUG
    /// `TAILSCODE_BENCH_MOTES=1` measures what a held reply's motes cost on the device, in the
    /// `performance` log: placing a frame of the most motes, encoding it and the GPU's time for it
    /// offscreen at a transcript row's size, then, with `TAILSCODE_CLEAN_HOLDING` posing a hold,
    /// the main thread's time for each frame the real row draws and the whole process's CPU over
    /// ten seconds, which a run without the pose gives the baseline for.
    @MainActor
    enum HoldingMotesBench {
        static let isOn = ProcessInfo.processInfo.environment["TAILSCODE_BENCH_MOTES"] != nil
        private static var place: [Double] = []
        private static var drawable: [Double] = []
        private static var total: [Double] = []

        static func runIfRequested() {
            guard isOn else { return }
            DispatchQueue.main.asyncAfter(deadline: .now() + 3) { offscreen() }
            DispatchQueue.main.asyncAfter(deadline: .now() + 15) { census() }
            DispatchQueue.main.asyncAfter(deadline: .now() + 20) {
                let threadsBefore = threadSeconds()
                DispatchQueue.main.asyncAfter(deadline: .now() + 10) {
                    let after = threadSeconds()
                    let spent = after.map { name, seconds in (name, seconds - (threadsBefore[name] ?? 0)) }
                        .filter { $0.1 > 0.005 }.sorted { $0.1 > $1.1 }.prefix(8)
                    MidgarLog.info(
                        "MOTES_BENCH threads 10s: "
                            + spent.map { "\($0.0)=\(String(format: "%.1f", $0.1 * 10))%" }.joined(separator: " "),
                        category: .performance)
                }
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 20) {
                place.removeAll()
                drawable.removeAll()
                total.removeAll()
                let before = cpuSeconds()
                let start = ContinuousClock.now
                DispatchQueue.main.asyncAfter(deadline: .now() + 10) {
                    let wall = ContinuousClock.now - start
                    let seconds = Double(wall.components.seconds) + Double(wall.components.attoseconds) / 1e18
                    let share = (cpuSeconds() - before) / seconds * 100
                    MidgarLog.info(
                        "MOTES_BENCH process cpu=\(String(format: "%.1f", share))% over \(String(format: "%.1f", seconds))s "
                            + "rowFrames=\(total.count) \(summary("rowDraw", total)) \(summary("rowPlace", place)) "
                            + "\(summary("rowDrawable", drawable))",
                        category: .performance)
                }
            }
        }

        /// Every layer in the app's windows with an animation running, by the view that owns it, so
        /// a process that spends its idle time animating can be read for what is doing it.
        static func census() {
            var found: [String: Int] = [:]
            func walk(_ layer: CALayer, owner: String) {
                let view = layer.delegate as? UIView
                var name = view.map { String(describing: type(of: $0)) } ?? owner
                if let view, layer.animationKeys()?.isEmpty == false {
                    var chain: [String] = []
                    var up = view.superview
                    while let next = up, chain.count < (name.hasPrefix("UISDF") ? 14 : 4) {
                        if let refresh = next as? UIRefreshControl { chain.append("Refresh(refreshing:\(refresh.isRefreshing))") }
                        chain.append(String(describing: type(of: next)))
                        up = next.superview
                    }
                    name += "<" + chain.joined(separator: "<") + " seen:\(view.window != nil && !view.isHidden && view.alpha > 0)"
                }
                if let keys = layer.animationKeys(), !keys.isEmpty {
                    let repeating = keys.contains { (layer.animation(forKey: $0)?.repeatCount ?? 0) > 1000 }
                    found["\(name)\(repeating ? "∞" : "")[\(keys.joined(separator: ","))]", default: 0] += 1
                }
                for sub in layer.sublayers ?? [] { walk(sub, owner: name) }
            }
            for scene in UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene }) {
                for window in scene.windows { walk(window.layer, owner: "window") }
            }
            let lines = found.sorted { $0.value > $1.value }.prefix(25).map { "\($0.value)× \($0.key)" }
            MidgarLog.info("MOTES_BENCH animating \(found.values.reduce(0, +)): " + lines.joined(separator: " | "), category: .performance)
        }

        /// One frame the real row drew, in milliseconds of the main thread.
        static func note(place: Double, drawable: Double, total: Double) {
            self.place.append(place)
            self.drawable.append(drawable)
            self.total.append(total)
        }

        static func milliseconds(since start: ContinuousClock.Instant) -> Double {
            let elapsed = ContinuousClock.now - start
            return Double(elapsed.components.seconds) * 1000 + Double(elapsed.components.attoseconds) / 1e15
        }

        private static func offscreen() {
            guard let renderer = HoldingMoteRenderer.shared,
                let queue = renderer.device.makeCommandQueue()
            else { return }
            let size = CGSize(width: 700, height: 104)
            let descriptor = MTLTextureDescriptor.texture2DDescriptor(
                pixelFormat: .bgra8Unorm, width: 1400, height: 208, mipmapped: false)
            descriptor.usage = .renderTarget
            descriptor.storageMode = .private
            guard let texture = renderer.device.makeTexture(descriptor: descriptor) else { return }
            let pass = MTLRenderPassDescriptor()
            pass.colorAttachments[0].texture = texture
            pass.colorAttachments[0].loadAction = .clear
            pass.colorAttachments[0].storeAction = .store
            pass.colorAttachments[0].clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 0)
            let since = Date()
            let key = UUID().uuidString
            var placing: [Double] = []
            var encoding: [Double] = []
            var gpu: [Double] = []
            for frame in 0..<600 {
                let phase: CleanHolding.Phase = frame < 300 ? .arriving : .tidying
                let holding = CleanHolding(
                    key: key, phase: phase, name: "Telegram", level: .telegram, words: 400, writer: nil,
                    since: since.addingTimeInterval(-5))
                let start = ContinuousClock.now
                let motes = CleanMotes.frame(
                    holding, width: 700, step: 26, at: since.addingTimeInterval(Double(frame) / 24), still: false)
                placing.append(milliseconds(since: start))
                let encodeStart = ContinuousClock.now
                guard let commands = queue.makeCommandBuffer() else { return }
                renderer.encode(motes, size: size, ink: SIMD4(1, 1, 1, 1), model: SIMD4(0.8, 0.3, 1, 1), pass: pass, into: commands)
                commands.commit()
                encoding.append(milliseconds(since: encodeStart))
                commands.waitUntilCompleted()
                gpu.append((commands.gpuEndTime - commands.gpuStartTime) * 1000)
            }
            MidgarLog.info(
                "MOTES_BENCH offscreen 1400x208px \(summary("place", placing)) \(summary("encode", encoding)) "
                    + "\(summary("gpu", gpu))",
                category: .performance)
        }

        static func summary(_ name: String, _ samples: [Double]) -> String {
            guard !samples.isEmpty else { return "\(name)=none" }
            let sorted = samples.sorted()
            let median = sorted[sorted.count / 2]
            let p95 = sorted[min(sorted.count - 1, sorted.count * 95 / 100)]
            return "\(name) median=\(String(format: "%.3f", median))ms p95=\(String(format: "%.3f", p95))ms"
        }

        /// CPU seconds each thread has used, summed by name: the main thread, the system's named
        /// threads, and every unnamed worker together.
        static func threadSeconds() -> [String: Double] {
            var list: thread_act_array_t?
            var count: mach_msg_type_number_t = 0
            guard task_threads(mach_task_self_, &list, &count) == KERN_SUCCESS, let list else { return [:] }
            defer {
                vm_deallocate(
                    mach_task_self_, vm_address_t(UInt(bitPattern: list)),
                    vm_size_t(Int(count) * MemoryLayout<thread_t>.stride))
            }
            var out: [String: Double] = [:]
            for index in 0..<Int(count) {
                let thread = list[index]
                var info = thread_basic_info()
                var size = mach_msg_type_number_t(MemoryLayout<thread_basic_info>.size / MemoryLayout<integer_t>.size)
                let read = withUnsafeMutablePointer(to: &info) {
                    $0.withMemoryRebound(to: integer_t.self, capacity: Int(size)) {
                        thread_info(thread, thread_flavor_t(THREAD_BASIC_INFO), $0, &size)
                    }
                }
                mach_port_deallocate(mach_task_self_, thread)
                guard read == KERN_SUCCESS else { continue }
                var name = [CChar](repeating: 0, count: 64)
                if let pthread = pthread_from_mach_thread_np(thread) {
                    pthread_getname_np(pthread, &name, name.count)
                }
                var label = String(cString: name)
                if pthread_from_mach_thread_np(thread) == pthread_self() { label = "main" }
                if label.isEmpty { label = "workers" }
                let seconds = Double(info.user_time.seconds) + Double(info.user_time.microseconds) / 1e6
                    + Double(info.system_time.seconds) + Double(info.system_time.microseconds) / 1e6
                out[label, default: 0] += seconds
            }
            return out
        }

        static func cpuSeconds() -> Double {
            var usage = rusage()
            getrusage(RUSAGE_SELF, &usage)
            let user = Double(usage.ru_utime.tv_sec) + Double(usage.ru_utime.tv_usec) / 1e6
            let system = Double(usage.ru_stime.tv_sec) + Double(usage.ru_stime.tv_usec) / 1e6
            return user + system
        }
    }
#endif
