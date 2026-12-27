#if DEBUG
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
            case "lift": facePanel?.lift()
            case "close": facePanel?.close()
            case "turn": view.window?.windowScene?.requestGeometryUpdate(.iOS(interfaceOrientations: .landscapeRight))
            case let name?: facePanel?.stagePress(name)
            }
        }
    }

    extension FacePanelView {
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
