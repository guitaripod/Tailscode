#if os(macOS)
    import Foundation
    import Metal
    import TailscodeCore
    import TailscodeMetal
    import os

    /// What a tick of the meter stage costs: every meter's motion stepped, laid out and encoded into
    /// its own target in one command buffer, committed once, exactly as the stage does it, with the
    /// CPU timed around the tick and the GPU read from the buffer.
    enum MeterBench {
        static func run(renderer: MeterRenderer, meters: Int, ticks: Int) {
            let scale = 3.0
            let pad = 10.0
            let barSize = (width: 300.0, height: 6.0)
            let width = Int((barSize.width + pad * 2) * scale)
            let height = Int((barSize.height + pad * 2) * scale)
            let descriptor = MTLTextureDescriptor.texture2DDescriptor(
                pixelFormat: MeterRenderer.pixelFormat, width: width, height: height, mipmapped: false)
            descriptor.usage = .renderTarget
            descriptor.storageMode = .private
            let targets = (0..<meters).compactMap { _ in renderer.device.makeTexture(descriptor: descriptor) }
            let spectrum = UsageSpectrum(canvas: "#1c1c1e")
            var motions = (0..<meters).map { index -> MeterMotion in
                let fill = 0.1 + 0.9 * Double(index) / Double(max(meters - 1, 1))
                let state = UsageBarStyle.state(fill: fill, tone: .quiet, tailTone: .quiet)
                return MeterMotion(
                    id: "bench.\(index)", reading: MeterReading(fill: fill, state: state, hasTail: true))
            }
            let looks = motions.map { motion in
                MeterLook(
                    spectrum: spectrum,
                    style: UsageBarStyle(fill: motion.reading.fill, tone: .quiet),
                    track: PresenceRGB(red: 0.33, green: 0.33, blue: 0.35), trackAlpha: 0.6,
                    ground: PresenceRGB(red: 0.11, green: 0.11, blue: 0.12),
                    tickInk: PresenceRGB(red: 1, green: 1, blue: 1))
            }
            let body = CGRect(
                x: pad * scale, y: pad * scale, width: barSize.width * scale,
                height: barSize.height * scale)
            let gpu = OSAllocatedUnfairLock<[Double]>(initialState: [])
            var cpu: [Double] = []
            var last: MTLCommandBuffer?
            for tick in 0..<(ticks + 30) {
                let time = 1000 + Double(tick) / 30
                let started = DispatchTime.now().uptimeNanoseconds
                guard let commands = renderer.queue.makeCommandBuffer() else { return }
                for index in 0..<targets.count {
                    let frame = motions[index].frame(at: time, liveliness: .live)
                    let draw = MeterDraw(
                        shape: .bar, scale: scale, body: body, tickOverhang: 4, frame: frame,
                        marks: MeterMarks(tick: 0.5, tailEnd: min(1, motions[index].reading.fill + 0.2)),
                        look: looks[index])
                    renderer.encode(draw, into: targets[index], commandBuffer: commands)
                }
                commands.addCompletedHandler { done in
                    let seconds = done.gpuEndTime - done.gpuStartTime
                    gpu.withLock { $0.append(seconds) }
                }
                commands.commit()
                let spent = Double(DispatchTime.now().uptimeNanoseconds - started) / 1e9
                if tick >= 30 { cpu.append(spent) }
                last = commands
                if tick % 4 == 3 { commands.waitUntilCompleted() }
            }
            last?.waitUntilCompleted()
            usleep(20_000)
            var gpuTimes = gpu.withLock { Array($0.suffix(ticks)) }
            gpuTimes.sort()
            cpu.sort()
            func median(_ values: [Double]) -> Double { values.isEmpty ? 0 : values[values.count / 2] }
            func p95(_ values: [Double]) -> Double {
                values.isEmpty ? 0 : values[min(values.count - 1, Int(Double(values.count) * 0.95))]
            }
            let device = renderer.device.name
            print("\(device): \(meters) bars \(width)x\(height) px each, \(ticks) ticks")
            print(
                String(
                    format: "tick CPU  median %.1f µs  p95 %.1f µs  per meter %.2f µs",
                    median(cpu) * 1e6, p95(cpu) * 1e6, median(cpu) * 1e6 / Double(meters)))
            print(
                String(
                    format: "tick GPU  median %.1f µs  p95 %.1f µs  per meter %.2f µs",
                    median(gpuTimes) * 1e6, p95(gpuTimes) * 1e6,
                    median(gpuTimes) * 1e6 / Double(meters)))
            let budget = 1.0 / 30
            print(
                String(
                    format: "at 30 fps: %.2f%% of one core, %.2f%% of the GPU",
                    median(cpu) / budget * 100, median(gpuTimes) / budget * 100))
        }
    }
#endif
