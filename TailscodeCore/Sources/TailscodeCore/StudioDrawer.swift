import Foundation

/// The shelf as a drawer: a row of tiles over the brief that a drag pulls up into the whole gallery, and
/// the gallery back down into the row.
///
/// A drag moves the drawer with the finger and decides nothing until it has gone far enough that way. From
/// there letting go finishes it, and a flick finishes it from anywhere.
public struct StudioDrawer: Sendable, Equatable {
    public enum Rest: Sendable, Equatable {
        case row
        case gallery
    }

    /// Its height as a row and as the gallery.
    public let row: Double
    public let gallery: Double

    /// How far a pull goes before it counts, and how fast a flick is that counts without going far.
    public static let threshold = 88.0
    public static let flick = 400.0
    /// How far past either end a pull can take it.
    private static let slack = (over: 90.0, under: 18.0)

    public init(row: Double, gallery: Double) {
        self.row = row
        self.gallery = max(row, gallery)
    }

    public var travel: Double { gallery - row }

    /// Whether the gallery would show enough more than the row does to be worth opening.
    public var opens: Bool { travel >= Self.threshold * 2 }

    public func height(at rest: Rest) -> Double { rest == .row ? row : gallery }

    /// How much of the way it is out, from 0 as a row to 1 as the gallery.
    public func openness(_ height: Double) -> Double {
        travel > 0 ? min(max((height - row) / travel, 0), 1) : 0
    }

    /// The height it is shown at when it is pulled to `pulled`: the same, until it is past an end, where
    /// it gives less the further it is taken.
    public func shown(_ pulled: Double) -> Double {
        if pulled > gallery { return gallery + Self.give(pulled - gallery, Self.slack.over) }
        if pulled < row { return row - Self.give(row - pulled, Self.slack.under) }
        return pulled
    }

    private static func give(_ distance: Double, _ slack: Double) -> Double {
        slack * (1 - 1 / (distance * 0.55 / slack + 1))
    }
}

/// One drag of the drawer, and which way it would go if the finger let go now.
public struct StudioDrawerPull: Sendable, Equatable {
    public private(set) var rest: StudioDrawer.Rest
    private let drawer: StudioDrawer
    private var lowest: Double
    private var highest: Double

    public init(_ drawer: StudioDrawer, resting rest: StudioDrawer.Rest, height: Double) {
        self.drawer = drawer
        self.rest = rest
        lowest = height
        highest = height
    }

    /// Takes in where the finger has it now, and says whether that changed its mind. Going a threshold's
    /// length one way decides for that end, counted from the furthest the finger had been the other way,
    /// so a drawer caught in the middle is judged by what is done to it and not by where it was. Brought
    /// back to an end, it stays there.
    public mutating func move(to height: Double) -> Bool {
        lowest = min(lowest, height)
        highest = max(highest, height)
        let before = rest
        let near = StudioDrawer.threshold / 2
        if height <= drawer.row + near, rest == .gallery {
            turn(to: .row, at: height)
        } else if height >= drawer.gallery - near, rest == .row {
            turn(to: .gallery, at: height)
        } else if rest == .row, height - lowest >= StudioDrawer.threshold {
            turn(to: .gallery, at: height)
        } else if rest == .gallery, highest - height >= StudioDrawer.threshold {
            turn(to: .row, at: height)
        }
        return rest != before
    }

    private mutating func turn(to next: StudioDrawer.Rest, at height: Double) {
        rest = next
        lowest = height
        highest = height
    }

    /// Where it goes when it is let go of at `velocity` points a second, upward being positive.
    public func released(velocity: Double) -> StudioDrawer.Rest {
        if velocity >= StudioDrawer.flick { return .gallery }
        if velocity <= -StudioDrawer.flick { return .row }
        return rest
    }
}

/// Something let go of on its way to where it rests: it keeps the speed the finger gave it and arrives
/// with the least bounce that still reads as a thing with weight. Exact for any frame, so a dropped one
/// costs smoothness and never changes the path, and it can be caught at any moment.
public struct StudioSpring: Sendable, Equatable {
    public private(set) var value: Double
    public private(set) var velocity: Double
    public var target: Double
    /// About how long it takes to get there, in seconds, and how little it swings past.
    private let response: Double
    private let damping: Double

    public init(
        from value: Double, to target: Double, velocity: Double = 0, response: Double = 0.34, damping: Double = 0.88
    ) {
        self.value = value
        self.target = target
        self.velocity = velocity
        self.response = response
        self.damping = min(damping, 0.999)
    }

    public mutating func advance(by seconds: Double) {
        guard seconds > 0 else { return }
        let pace = 2 * Double.pi / response
        let swing = pace * (1 - damping * damping).squareRoot()
        let away = value - target
        let turn = (velocity + damping * pace * away) / swing
        let left = exp(-damping * pace * seconds)
        let (across, along) = (cos(swing * seconds), sin(swing * seconds))
        value = target + left * (away * across + turn * along)
        velocity = left
            * ((turn * swing - damping * pace * away) * across - (away * swing + damping * pace * turn) * along)
    }

    /// Whether it is within `reach` of where it is going and all but still.
    public func isSettled(within reach: Double) -> Bool {
        abs(value - target) < reach && abs(velocity) < reach * 24
    }
}
