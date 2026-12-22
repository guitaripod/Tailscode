import CoreMotion
import UIKit

/// Turns the device's own turning into a lean of the world, so it is looked into like a glass box:
/// turned a little, what stands near moves over what stands far. Only the turning counts and it is
/// forgotten in a moment, so it never matters how the device is held. It is read on a queue of its
/// own and goes straight to the world, past the interface's thread.
final class ColosseumTilt: @unchecked Sendable {
    /// How far it has to be turned to lean all the way, in radians.
    private static let reach = 0.30
    /// How soon a turn is forgotten, in seconds.
    private static let forgets = 1.6

    private let motion = CMMotionManager()
    private let queue: OperationQueue = {
        let queue = OperationQueue()
        queue.name = "colosseum.tilt"
        queue.maxConcurrentOperationCount = 1
        queue.qualityOfService = .userInitiated
        return queue
    }()
    private let lock = NSLock()
    private var orientation = UIInterfaceOrientation.portrait
    private var turned = (x: 0.0, y: 0.0)
    private var last: TimeInterval?

    func start(_ leans: @escaping @Sendable (Double, Double) -> Void) {
        guard motion.isDeviceMotionAvailable, !motion.isDeviceMotionActive else { return }
        motion.deviceMotionUpdateInterval = 1.0 / 30
        motion.startDeviceMotionUpdates(to: queue) { [weak self] reading, _ in
            guard let self, let reading else { return }
            let lean = self.lean(by: reading)
            leans(lean.x, lean.y)
        }
    }

    func stop() {
        motion.stopDeviceMotionUpdates()
        lock.withLock {
            turned = (0, 0)
            last = nil
        }
    }

    /// Which way up the interface is, so left stays left when the device is on its side.
    func turn(to orientation: UIInterfaceOrientation) { lock.withLock { self.orientation = orientation } }

    private func lean(by reading: CMDeviceMotion) -> (x: Double, y: Double) {
        lock.withLock {
            let gap = min(0.1, max(0, reading.timestamp - (last ?? reading.timestamp)))
            last = reading.timestamp
            let rate = reading.rotationRate
            let across: Double
            let along: Double
            switch orientation {
            case .landscapeLeft: (across, along) = (-rate.x, rate.y)
            case .landscapeRight: (across, along) = (rate.x, -rate.y)
            case .portraitUpsideDown: (across, along) = (-rate.y, -rate.x)
            default: (across, along) = (rate.y, rate.x)
            }
            let keeps = exp(-gap / Self.forgets)
            turned.x = min(Self.reach, max(-Self.reach, turned.x * keeps + across * gap))
            turned.y = min(Self.reach, max(-Self.reach, turned.y * keeps + along * gap))
            return (-turned.x / Self.reach, -turned.y / Self.reach)
        }
    }
}
