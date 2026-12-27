#if DEBUG
    import MidgarCore
    import QuartzCore
    import UIKit

    extension ChatViewController {
        /// One step of a scripted walk over the face's panel, for a run with no finger.
        func tourFace(_ step: String) async {
            let parts = step.split(separator: ":", maxSplits: 1).map(String.init)
            switch parts.first {
            case nil: openFacePanel()
            case "over": facePanel?.stageFinger(over: parts.count > 1 ? Int(parts[1]) ?? 0 : 0)
            case "step": facePanel?.stagePick(parts.count > 1 ? Double(parts[1]) ?? 0.5 : 0.5)
            case "go": facePanel?.stageGo()
            case "gauge": facePanel?.stageGauge(parts.count > 1 ? Int(parts[1]) ?? 0 : 0)
            case "bench": await benchFace(rounds: parts.count > 1 ? Int(parts[1]) ?? 8 : 8)
            case "slow":
                openFacePanel()
                facePanel?.stagePace(parts.count > 1 ? Double(parts[1]) ?? 40 : 40)
            case "leave":
                facePanel?.stagePace(parts.count > 1 ? Double(parts[1]) ?? 40 : 40)
                facePanel?.close()
            case "lift": facePanel?.lift()
            case "close": facePanel?.close()
            case "turn": view.window?.windowScene?.requestGeometryUpdate(.iOS(interfaceOrientations: .landscapeRight))
            case let name?: facePanel?.stagePress(name)
            }
        }

        /// Opens and closes the panel `rounds` times and writes what each took as `FACE_BENCH` lines: how long the press
        /// held the main thread, when every word could be read, when nothing moved any more, when it was gone, and the
        /// longest wait between two frames.
        private func benchFace(rounds: Int) async {
            for round in 0..<rounds {
                let start = CACurrentMediaTime()
                openFacePanel()
                let held = CACurrentMediaTime() - start
                guard let panel = facePanel else { return }
                let watch = FacePanelWatch(panel, since: start)
                try? await Task.sleep(for: .seconds(1.4))
                let opened = watch.stop()
                let left = CACurrentMediaTime()
                panel.close()
                let leaving = FacePanelWatch(panel, since: left)
                try? await Task.sleep(for: .seconds(0.8))
                let closed = leaving.stop()
                func ms(_ time: Double?) -> String { time.map { String(format: "%.0f", $0 * 1000) } ?? "-" }
                MidgarLog.info(
                    "FACE_BENCH round=\(round) held=\(ms(held)) read=\(ms(opened.read)) still=\(ms(opened.still)) gap=\(ms(opened.gap)) gone=\(ms(closed.gone)) closeGap=\(ms(closed.gap))",
                    category: .performance)
            }
        }
    }

    /// Reads the panel off the screen's own copy of it, frame by frame.
    @MainActor
    private final class FacePanelWatch: NSObject {
        struct Reading {
            var read: Double?
            var still: Double?
            var gone: Double?
            var gap: Double = 0
        }

        private weak var panel: FacePanelView?
        private let start: CFTimeInterval
        private var link: CADisplayLink?
        private var last: CFTimeInterval?
        private var pose: [CGFloat] = []
        private var reading = Reading()

        init(_ panel: FacePanelView, since start: CFTimeInterval) {
            self.panel = panel
            self.start = start
            super.init()
            let link = CADisplayLink(target: self, selector: #selector(frame(_:)))
            link.preferredFrameRateRange = MidgarFrameRate.motion.range()
            link.add(to: .main, forMode: .common)
            self.link = link
        }

        func stop() -> Reading {
            link?.invalidate()
            return reading
        }

        @objc private func frame(_ link: CADisplayLink) {
            let now = CACurrentMediaTime()
            if let last { reading.gap = max(reading.gap, now - last) }
            last = now
            guard let panel, panel.window != nil else {
                reading.gone = reading.gone ?? now - start
                return
            }
            let (words, next) = panel.stagedPose
            if words > 0.9, reading.read == nil { reading.read = now - start }
            if words < 0.05, reading.gone == nil { reading.gone = now - start }
            if zip(next, pose).contains(where: { abs($0 - $1) > 0.1 }) || next.count != pose.count { reading.still = now - start }
            pose = next
        }
    }

    extension FacePanelView {
        /// How far the faintest words are up, and where everything that moves stands, both as they are on screen.
        var stagedPose: (words: CGFloat, places: [CGFloat]) {
            let layers = stagedLayers
            let words = layers.words.map { CGFloat($0.presentation()?.opacity ?? 0) }.min() ?? 0
            return (words, layers.moving.flatMap { layer -> [CGFloat] in
                let shown = layer.presentation() ?? layer
                return [shown.frame.minY, shown.frame.height]
            })
        }

        func stagePace(_ times: Double) {
            layer.speed = Float(1 / times)
        }

        private var stagedControls: [UIControl] {
            func controls(in view: UIView) -> [UIControl] {
                view.subviews.flatMap { ($0 as? UIControl).map { [$0] } ?? controls(in: $0) }
            }
            return controls(in: self)
        }

        func stageFinger(over index: Int) {
            let controls = stagedControls
            guard controls.indices.contains(index) else { return }
            slide(to: controls[index].convert(CGPoint(x: controls[index].bounds.midX, y: controls[index].bounds.midY), to: self))
        }

        /// Picks out the step that far along the turn.
        func stagePick(_ share: Double) {
            guard let pulse = stagedControls.compactMap({ $0 as? FacePulse }).first else { return }
            pulse.slide(to: pulse.bounds.width * share)
        }

        func stageGo() { stagedControls.compactMap { $0 as? FaceStepKey }.first?.take() }

        func stageGauge(_ index: Int) {
            let gauges = stagedControls.compactMap { $0 as? FaceGaugeKey }
            if gauges.indices.contains(index) { gauges[index].take() }
        }

        func stagePress(_ name: String) {
            let place = FacePanelReading.Place.allCases.first { "\($0)" == name }
            let key = stagedControls.compactMap { $0 as? FaceKey }.first { key in
                place.map { key.accessibilityLabel == $0.title } ?? (key.bounds.height > 60 && !(key is FaceTurnKey))
            }
            key?.take()
        }
    }
#endif
