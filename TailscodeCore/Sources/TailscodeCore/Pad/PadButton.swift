import Foundation

/// A button of a controller by the letter or the place everyone knows it by. `a`, `b`, `x` and `y` are
/// the letters printed on the pad, so on a Nintendo one `a` is the button on the right. Where a letter
/// stands is `PadPlace`, and what the pad itself calls a button is `PadKind.name(of:)`.
public enum PadButton: String, CaseIterable, Sendable, Codable {
    case a, b, x, y
    case up, down, left, right
    case l1, r1, l2, r2, l3, r3
    /// The one on the right of the middle: Menu on an Xbox pad, Options on a DualSense, plus on a Switch.
    case menu
    /// The one on the left of the middle: View, Create, minus.
    case options
    /// The small one between them, where there is one.
    case share
    /// The paddles on the back: the upper right, the upper left, the lower right and the lower left.
    case p1, p2, p3, p4

    var bit: UInt32 { 1 << UInt32(Self.allCases.firstIndex(of: self) ?? 0) }

    public var direction: PadDirection? {
        switch self {
        case .up: return .up
        case .down: return .down
        case .left: return .left
        case .right: return .right
        default: return nil
        }
    }

    public var isFace: Bool { self == .a || self == .b || self == .x || self == .y }
}

/// Where one of the four face buttons stands in its diamond.
public enum PadPlace: Sendable, CaseIterable {
    case south, east, west, north
}

public enum PadDirection: String, CaseIterable, Sendable, Codable {
    case up, down, left, right

    public var opposite: PadDirection {
        switch self {
        case .up: return .down
        case .down: return .up
        case .left: return .right
        case .right: return .left
        }
    }

    public var isVertical: Bool { self == .up || self == .down }

    /// Whether it goes the way words are read: on, not back.
    public var isForward: Bool { self == .down || self == .right }

    public var button: PadButton {
        switch self {
        case .up: return .up
        case .down: return .down
        case .left: return .left
        case .right: return .right
        }
    }
}

/// Several buttons at once.
public struct PadButtons: OptionSet, Hashable, Sendable {
    public let rawValue: UInt32

    public init(rawValue: UInt32) { self.rawValue = rawValue }
    public init(_ button: PadButton) { rawValue = button.bit }
    public init(_ buttons: some Sequence<PadButton>) { rawValue = buttons.reduce(0) { $0 | $1.bit } }

    public func has(_ button: PadButton) -> Bool { rawValue & button.bit != 0 }

    public mutating func set(_ button: PadButton, _ isDown: Bool) {
        self = PadButtons(rawValue: isDown ? rawValue | button.bit : rawValue & ~button.bit)
    }

    public var buttons: [PadButton] { PadButton.allCases.filter(has) }
}

/// Which of the two sticks.
public enum PadSide: String, CaseIterable, Sendable {
    case left, right
}

/// How far a stick is pushed: `x` to the right and `y` away from the hand, each from -1 to 1 and never
/// longer than 1 together.
public struct PadStick: Equatable, Sendable {
    public var x: Double
    public var y: Double

    public init(x: Double, y: Double) {
        self.x = x
        self.y = y
    }

    public static let rest = PadStick(x: 0, y: 0)

    public var length: Double { (x * x + y * y).squareRoot() }
    public var isResting: Bool { x == 0 && y == 0 }

    /// The way it points mostly.
    public var direction: PadDirection? {
        guard !isResting else { return nil }
        return abs(x) > abs(y) ? (x > 0 ? .right : .left) : (y > 0 ? .up : .down)
    }

    /// The same push with everything inside `rest` taken out, everything past `reach` counting as all
    /// the way, and what is between eased, so a small push is precise and a whole one is fast. It works on
    /// the length and leaves the angle alone, so a slow diagonal does not stick to an axis.
    public func shaped(rest: Double, reach: Double, power: Double) -> PadStick {
        let length = length
        guard length > rest, reach > rest else { return .rest }
        let share = min(1, (length - rest) / (reach - rest))
        let eased = Foundation.pow(share, power)
        return PadStick(x: x / length * eased, y: y / length * eased)
    }
}
