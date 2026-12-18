import Foundation

/// Whether the car is moving, from the phone's own guess at what it is doing. The guess lags and misreads, so the reading
/// only ever relaxes after it has held: the car counts as parked once the phone has read stationary for `parkAfter`
/// seconds without a break, any movement makes it moving again at once, and a phone that may not read motion is always
/// moving.
public struct CarMotionReading: Sendable, Equatable {
    public enum State: Sendable, Equatable {
        case moving
        case parked
    }

    /// One reading of the motion sensor, as a client hears it.
    public struct Sample: Sendable, Equatable {
        public let stationary: Bool
        public let automotive: Bool
        public let at: Date

        public init(stationary: Bool, automotive: Bool, at: Date) {
            self.stationary = stationary
            self.automotive = automotive
            self.at = at
        }
    }

    public static let parkAfter: TimeInterval = 5

    public private(set) var state: State = .moving
    private var stillSince: Date?
    private var permitted: Bool

    public init(permitted: Bool = true) {
        self.permitted = permitted
    }

    public var isMoving: Bool { state == .moving }

    public mutating func permit(_ permitted: Bool) {
        self.permitted = permitted
        if !permitted {
            stillSince = nil
            state = .moving
        }
    }

    @discardableResult
    public mutating func hear(_ sample: Sample) -> State {
        guard permitted else { return state }
        if sample.stationary {
            stillSince = stillSince ?? sample.at
        } else {
            stillSince = nil
            state = .moving
        }
        return tick(now: sample.at)
    }

    /// The reading at `now`, which is what turns a long enough stillness into parked without a new sample.
    @discardableResult
    public mutating func tick(now: Date) -> State {
        guard permitted, let since = stillSince else { return state }
        if now.timeIntervalSince(since) >= Self.parkAfter { state = .parked }
        return state
    }
}
