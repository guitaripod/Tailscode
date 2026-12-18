import CoreMotion
import MidgarCore
import TailscodeCore

/// The phone's own guess at whether it is in a moving car, read into `CarMotionReading`. Only motion is read, never
/// location. A phone that cannot or may not read motion stays moving, and `TAILSCODE_CAR=moving|parked` (DEBUG) holds
/// the reading still for a screenshot or a selftest.
@MainActor
final class CarMotionSource {
    private let manager = CMMotionActivityManager()
    fileprivate var reading = CarMotionReading()
    private var clock: Timer?
    var onChange: ((CarMotionReading.State) -> Void)?

    var state: CarMotionReading.State { reading.state }

    func start() {
        if let held = Self.held {
            reading.permit(true)
            if held == .parked {
                let now = Date()
                reading.hear(.init(stationary: true, automotive: true, at: now.addingTimeInterval(-CarMotionReading.parkAfter)))
                reading.tick(now: now)
            }
            onChange?(reading.state)
            return
        }
        let permitted =
            CMMotionActivityManager.isActivityAvailable()
            && CMMotionActivityManager.authorizationStatus() != .denied
            && CMMotionActivityManager.authorizationStatus() != .restricted
        reading.permit(permitted)
        MidgarLog.info("car motion: \(permitted ? "reading" : "not permitted, always moving")", category: .ui)
        guard permitted else {
            onChange?(reading.state)
            return
        }
        manager.startActivityUpdates(to: .main) { [weak self] activity in
            guard let activity else { return }
            MainActor.assumeIsolated {
                self?.hear(activity)
            }
        }
        clock = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                let before = self.reading.state
                if self.reading.tick(now: Date()) != before { self.onChange?(self.reading.state) }
            }
        }
    }

    func stop() {
        manager.stopActivityUpdates()
        clock?.invalidate()
        clock = nil
    }

    private func hear(_ activity: CMMotionActivity) {
        if CMMotionActivityManager.authorizationStatus() == .denied { reading.permit(false) }
        let before = reading.state
        let sample = CarMotionReading.Sample(
            stationary: activity.stationary && !activity.walking && !activity.running && !activity.cycling,
            automotive: activity.automotive, at: activity.startDate)
        reading.hear(sample)
        reading.tick(now: Date())
        if reading.state != before {
            MidgarLog.info("car motion: \(reading.state == .parked ? "parked" : "moving")", category: .ui)
            onChange?(reading.state)
        }
    }

    private static var held: CarMotionReading.State? {
        #if DEBUG
            switch ProcessInfo.processInfo.environment["TAILSCODE_CAR"] {
            case "parked": return .parked
            case "moving": return .moving
            default: return nil
            }
        #else
            nil
        #endif
    }
}

#if DEBUG
    extension CarMotionSource {
        /// Holds the reading at `state` from now on, as `TAILSCODE_CAR` does from the start.
        func holdForDebug(_ state: CarMotionReading.State) {
            stop()
            var held = CarMotionReading()
            held.permit(true)
            if state == .parked {
                let now = Date()
                held.hear(.init(stationary: true, automotive: true, at: now.addingTimeInterval(-CarMotionReading.parkAfter)))
                held.tick(now: now)
            }
            reading = held
            onChange?(reading.state)
        }
    }
#endif
