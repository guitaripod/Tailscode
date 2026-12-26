#if DEBUG
    import MidgarCore
    import QuartzCore
    import UIKit

    /// Pulls a shelf's drawer out and back and pinches it, one step a frame, and writes down what the main
    /// thread spent on each and how many frames the display went without.
    @MainActor
    final class StudioRackBench {
        private let rack: StudioRack
        private var link: CADisplayLink?
        private var step: ((Int) -> Bool)?
        private var frame = 0
        private var spent: [Double] = []
        private var gaps: [Double] = []
        private var last: CFTimeInterval = 0

        init(_ rack: StudioRack) { self.rack = rack }

        func run() async {
            let mover = rack.mover
            let travel = rack.drawer.travel
            for round in 1...3 {
                mover.stageHold()
                await measure("out \(round)") { frame in
                    mover.stagePull(by: travel * Double(frame) / 60)
                    return frame < 60
                }
                mover.stageRelease(velocity: 900)
                await measure("settle \(round)") { $0 < 90 && (mover.isMoving || $0 < 5) }
                await rest()
                mover.stagePinch(1)
                await measure("pinch \(round)") { frame in
                    mover.stagePinch(1 + 0.4 * sin(Double(frame) / 60 * 2 * .pi))
                    return frame < 60
                }
                mover.stagePinchEnd()
                await rest()
                let grid = rack.grid
                await measure("scroll \(round)") { frame in
                    grid.contentOffset.y += 40
                    return frame < 90
                }
                await rest()
                mover.stageHold()
                await measure("in \(round)") { frame in
                    mover.stagePull(by: -travel * Double(frame) / 60)
                    return frame < 60
                }
                mover.stageRelease(velocity: -900)
                await rest()
            }
            UserDefaults.standard.removeObject(forKey: StudioRack.densityKey)
            MidgarLog.info("GALLERY_BENCH done", category: .performance)
        }

        private func rest() async { try? await Task.sleep(for: .seconds(1)) }

        private func measure(_ name: String, _ step: @escaping (Int) -> Bool) async {
            (frame, spent, gaps, last) = (0, [], [], 0)
            self.step = step
            let link = CADisplayLink(target: self, selector: #selector(tick(_:)))
            link.preferredFrameRateRange = MidgarFrameRate.motion.range()
            link.add(to: .main, forMode: .common)
            self.link = link
            while self.link != nil { try? await Task.sleep(for: .milliseconds(30)) }
            let sorted = spent.sorted()
            guard !sorted.isEmpty, let beat = gaps.sorted().dropFirst(gaps.count / 2).first else { return }
            let missed = gaps.reduce(0) { $0 + max(0, Int(($1 / beat).rounded()) - 1) }
            let figures = [sorted[sorted.count / 2], sorted[sorted.count * 95 / 100], sorted[sorted.count - 1]]
                .map { String(format: "%.2f", $0 * 1000) }.joined(separator: " ")
            MidgarLog.info(
                "GALLERY_BENCH \(name) tiles=\(rack.grid.visibleCells.count) p50/p95/max ms \(figures) "
                    + "beat=\(String(format: "%.1f", beat * 1000)) missed=\(missed)/\(gaps.count)",
                category: .performance)
        }

        @objc private func tick(_ link: CADisplayLink) {
            if last > 0 { gaps.append(link.timestamp - last) }
            last = link.timestamp
            let start = CACurrentMediaTime()
            let goes = step?(frame) ?? false
            spent.append(CACurrentMediaTime() - start)
            frame += 1
            guard !goes else { return }
            link.invalidate()
            self.link = nil
        }
    }
#endif
