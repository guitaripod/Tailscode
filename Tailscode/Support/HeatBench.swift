#if DEBUG
    import MidgarCore
    import UIKit

    /// Holds the app still enough to be weighed by the device's own power meter, and takes one moving part out of it at a
    /// time, so what heats the phone is read rather than guessed at.
    ///
    /// `TAILSCODE_HEAT=<parts>` keeps the screen lit and leaves the named parts out, joined by `+`: `faces` holds every
    /// living face still, `window` stops the Colosseum's small window, `marks` stops everything that breathes or turns for ever, `ring`
    /// takes the light round the message box away, and `nothing` leaves everything in. `scripts/heat.py` launches the scenes and reads the meter.
    @MainActor
    enum HeatBench {
        enum Part: String, CaseIterable { case faces, window, marks, ring }

        private static let asked = ProcessInfo.processInfo.environment["TAILSCODE_HEAT"]
        private static let named = Set((asked ?? "").split(separator: "+").map(String.init))
        private static let left = Set(named.compactMap(Part.init))

        static func isWithout(_ part: Part) -> Bool { left.contains(part) }
        /// Whether a mark that moves for ever under `key` is to stand still, all of them or that one: `marks`, `mark-swell`.
        static func isWithout(mark key: String) -> Bool { left.contains(.marks) || named.contains("mark-\(key)") }

        static func startIfAsked() {
            guard let asked else { return }
            UIApplication.shared.isIdleTimerDisabled = true
            MidgarLog.info("HEAT without=\(asked)", category: .performance)
            DispatchQueue.main.asyncAfter(deadline: .now() + 12) { tell() }
        }

        /// Writes down everything the render server moves by itself on every screen there is, and at what rate: one that
        /// keeps another tempo than the rest has the whole screen put together for itself alone.
        private static func tell() {
            var found: [String: Int] = [:]
            func walk(_ layer: CALayer, _ path: [String]) {
                let name = layer.delegate.map { String(describing: type(of: $0)) } ?? String(describing: type(of: layer))
                let path = path.last == name ? path : path + [name]
                for key in layer.animationKeys() ?? [] {
                    guard let motion = layer.animation(forKey: key) else { continue }
                    let rate = motion.preferredFrameRateRange
                    found["\(key) rate=\(rate.preferred ?? 0)/\(rate.maximum) hidden=\(layer.isHidden) \(path.suffix(5).joined(separator: ">"))", default: 0] += 1
                }
                for below in (layer.sublayers ?? []) + [layer.mask].compactMap({ $0 }) { walk(below, path) }
            }
            for case let scene as UIWindowScene in UIApplication.shared.connectedScenes { for window in scene.windows { walk(window.layer, []) } }
            for (line, count) in found.sorted(by: { $0.key < $1.key }) { MidgarLog.info("HEAT moves \(count)x \(line)", category: .performance) }
        }
    }
#endif
