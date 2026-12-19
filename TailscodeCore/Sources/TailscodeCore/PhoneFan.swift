import Foundation

/// The hand of phones on a desk that draws `PhoneOffer`'s screens itself, with the pace and the
/// lean of MidgarKit's fanned stage, which the Mac draws them on: one phone in front, the others
/// fanned behind it, and every `cycle` the hand moves along by one over `move`, the phone that
/// leaves one end coming back at the other.
public enum PhoneFan {
    public static let cycle = 4.2
    public static let move = 0.9

    /// Where one phone stands in the hand.
    public struct Pose: Sendable, Equatable {
        public var card: Int
        /// Seats from the front, negative to the left.
        public var seat: Double
        /// The share of the front phone's height it stands at.
        public var scale: Double
        /// Its lean in radians, clockwise.
        public var roll: Double
        /// How far it is darkened, from 0 to 1.
        public var dim: Double
        public var opacity: Double
    }

    /// How many phones along the hand is at `time` seconds after it was hung.
    public static func phase(at time: Double) -> Double {
        let turns = max(time, 0) / cycle
        let rested = turns.rounded(.down)
        let within = (turns - rested) * cycle
        let moving = within > cycle - move
        return rested + (moving ? smooth((within - (cycle - move)) / move) : 0)
    }

    /// Whether the hand is between two phones at `time`.
    public static func isMoving(at time: Double) -> Bool {
        let within = max(time, 0).truncatingRemainder(dividingBy: cycle)
        return within > cycle - move
    }

    /// The phone in front, or on its way there, at `phase`.
    public static func front(of count: Int, at phase: Double) -> Int {
        guard count > 0 else { return 0 }
        let card = Int(phase.rounded()) % count
        return card < 0 ? card + count : card
    }

    /// Every phone that shows, the farthest first, so painting them in order leaves the front
    /// one on top.
    public static func poses(count: Int, phase: Double) -> [Pose] {
        guard count > 0 else { return [] }
        let shown = min(count, mostFanned)
        let farthest = Double(shown) / 2 - 0.62
        return (0..<count).compactMap { index -> Pose? in
            let seat = wrapped(Double(index) - phase, around: Double(count))
            let away = abs(seat)
            let opacity = count == 1 ? 1 : 1 - smooth((away - farthest) / 0.5)
            guard opacity > 0.001 else { return nil }
            return Pose(
                card: index, seat: seat, scale: 1 - 0.08 * away, roll: 0.10 * seat,
                dim: min(0.5, 0.26 * away), opacity: opacity)
        }
        .sorted { abs($0.seat) > abs($1.seat) }
    }

    private static let mostFanned = 5

    private static func wrapped(_ value: Double, around count: Double) -> Double {
        var seat = value.truncatingRemainder(dividingBy: count)
        if seat > count / 2 { seat -= count }
        if seat < -count / 2 { seat += count }
        return seat
    }

    private static func smooth(_ value: Double) -> Double {
        let clamped = min(max(value, 0), 1)
        return clamped * clamped * (3 - 2 * clamped)
    }
}
