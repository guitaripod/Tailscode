import MidgarCore
import UIKit

/// Keeps the display at its fastest while a finger moves something by setting its layers' values. Such a
/// drag has no animation to name a rate for it, and a ProMotion iPhone then hands the app its touches and
/// takes its frames at 60 or fewer a second, however little each one costs.
@MainActor
final class FramePace: NSObject {
    private var link: CADisplayLink?

    func hold(on view: UIView) {
        guard link == nil else { return }
        let link = CADisplayLink(target: self, selector: #selector(tick))
        link.preferredFrameRateRange = MidgarFrameRate.motion.range(on: view)
        link.add(to: .main, forMode: .common)
        self.link = link
    }

    func letGo() {
        link?.invalidate()
        link = nil
    }

    @objc private func tick() {}
}
