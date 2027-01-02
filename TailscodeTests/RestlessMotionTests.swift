import QuartzCore
import TailscodeCore
import Testing

@testable import Tailscode

@MainActor
@Suite("Motion that never ends")
struct RestlessMotionTests {
    private func values(_ layer: CALayer, _ key: String) throws -> [[Double]] {
        let motion = try #require(layer.animation(forKey: key))
        let parts = (motion as? CAAnimationGroup)?.animations ?? [motion]
        return parts.compactMap { ($0 as? CAKeyframeAnimation)?.values as? [Double] }
    }

    @Test("a heartbeat never stands still between two knocks, which would take it off the beat of everything else, and looks the same")
    func heartbeat() throws {
        let layer = CALayer(), motion = ActivityMotion.attention
        layer.setActivityMotion(motion)
        let plain = try #require((motion.activityAnimation()?.animations?.first as? CAKeyframeAnimation)?.values as? [Double])
        let laid = try #require(try values(layer, "activity").first)
        #expect(zip(plain, plain.dropFirst()).contains { $0 == $1 }, "nothing to take out")
        #expect(!zip(laid, laid.dropFirst()).contains { $0 == $1 })
        #expect(zip(plain, laid).allSatisfy { abs($0 - $1) < 0.0005 })
    }

    @Test("a spark that is dark nearly all of the time stays at nothing or under it there")
    func spark() throws {
        let layer = CALayer(), flicker = CAKeyframeAnimation(keyPath: "opacity")
        flicker.values = [0, 0, 1, 0.4, 0, 0]
        flicker.keyTimes = [0, 0.5, 0.52, 0.55, 0.6, 1]
        layer.setRepeatingMotion(flicker, forKey: "crackle")
        let laid = try #require(try values(layer, "crackle").first)
        #expect(laid.count == 6 && laid[0] == 0 && laid[1] < 0 && laid[1] > -0.001 && laid[2] == 1 && laid[4] == 0 && laid[5] < 0)
    }
}
