import Foundation

/// The clock everything about a pad is told by: seconds since the machine started, as the display links of
/// every client count them too.
public enum PadClock {
    public static var now: TimeInterval { Held.shared.time ?? ProcessInfo.processInfo.systemUptime }

    /// Has the clock stand at a moment, for a pad that is played from a line of text: on a machine too busy to
    /// run it on time a tap would else be told as a hold. `nil` lets it go on by itself.
    public static func stand(at time: TimeInterval?) { Held.shared.time = time }

    private final class Held: @unchecked Sendable {
        static let shared = Held()
        private let lock = NSLock()
        private var held: TimeInterval?
        var time: TimeInterval? {
            get { lock.withLock { held } }
            set { lock.withLock { held = newValue } }
        }
    }
}

/// What a controller's hardware says at one moment, by where things are on it: `a`, `b`, `x` and `y` in
/// `down` are the bottom, right, left and top face buttons whatever is printed on them, and the triggers are
/// only told by how far they are pulled. Sources hand these to `PadHub`, which reads the letters off the pad
/// and takes the sticks' rest out.
public struct PadReading: Equatable, Sendable {
    public var time: TimeInterval
    public var down: PadButtons
    public var l2: Double
    public var r2: Double
    public var left: PadStick
    public var right: PadStick

    public init(
        time: TimeInterval = PadClock.now, down: PadButtons = [], l2: Double = 0, r2: Double = 0, left: PadStick = .rest,
        right: PadStick = .rest
    ) {
        self.time = time
        self.down = down
        self.l2 = l2
        self.r2 = r2
        self.left = left
        self.right = right
    }

    /// The same reading with the face buttons under the letters printed on this pad, and those of `a` and
    /// `b` changed over for a person who wants it so.
    func lettered(for kind: PadKind, swaps: Bool) -> PadReading {
        guard kind == .nintendo || swaps else { return self }
        var lettered = self
        for (place, usual) in Self.places {
            var letter = kind.letter(at: place)
            if swaps { letter = letter == .a ? .b : letter == .b ? .a : letter }
            lettered.down.set(letter, down.has(usual))
        }
        return lettered
    }

    private static let places: [(PadPlace, PadButton)] = [(.south, .a), (.east, .b), (.west, .x), (.north, .y)]
}

/// Where everything on the pad in hand is now: the buttons under their letters, the triggers' travel, and
/// the sticks with their rest taken out and their push eased.
public struct PadSnapshot: Equatable, Sendable {
    public var time: TimeInterval
    public var down: PadButtons
    public var l2: Double
    public var r2: Double
    public var left: PadStick
    public var right: PadStick

    public init(
        time: TimeInterval, down: PadButtons = [], l2: Double = 0, r2: Double = 0, left: PadStick = .rest,
        right: PadStick = .rest
    ) {
        self.time = time
        self.down = down
        self.l2 = l2
        self.r2 = r2
        self.left = left
        self.right = right
    }

    public static let still = PadSnapshot(time: 0)

    public func isDown(_ button: PadButton) -> Bool { down.has(button) }
    public func stick(_ side: PadSide) -> PadStick { side == .left ? left : right }

    /// Whether nothing is touched.
    public var isResting: Bool { down.isEmpty && l2 == 0 && r2 == 0 && left.isResting && right.isResting }
}

/// Something that happened on a pad.
public struct PadEvent: Equatable, Sendable {
    public enum Kind: Equatable, Sendable {
        /// A button went down.
        case pressed(PadButton)
        /// It has now been down long enough to count as held.
        case held(PadButton)
        /// It is still down, once more each time this comes, at the pace the moves have.
        case repeated(PadButton, step: Int)
        /// It came up again before it counted as held.
        case tapped(PadButton)
        /// It came up, which is always said, whatever was said before it.
        case released(PadButton, after: TimeInterval)
        /// The cross or the left stick points that way: once when it begins, `step` 0, and again and
        /// again, faster and faster, for as long as it does.
        case moved(PadDirection, step: Int)
        /// The right stick has left its rest, for who draws nothing until there is something to follow. How far
        /// it is pushed is in the snapshot.
        case pushed
        case arrived(PadIdentity)
        case left(PadIdentity)
    }

    public let kind: Kind
    /// On `PadClock`.
    public let time: TimeInterval
    /// Every button that was down once it had happened.
    public let down: PadButtons
    /// The stick a move came from, and nothing for one the cross made.
    public let stick: PadSide?
    /// Whether the hand did not do it: the pad went away, or the app lost the front with the button down. A
    /// hold ends on it, and nothing is ever pressed by it.
    public let isCut: Bool

    public init(_ kind: Kind, time: TimeInterval, down: PadButtons = [], stick: PadSide? = nil, isCut: Bool = false) {
        self.kind = kind
        self.time = time
        self.down = down
        self.stick = stick
        self.isCut = isCut
    }

    /// The button it is about, where it is about one.
    public var button: PadButton? {
        switch kind {
        case .pressed(let button), .held(let button), .repeated(let button, _), .tapped(let button), .released(let button, _): return button
        case .moved(let way, _): return stick == nil ? way.button : nil
        case .pushed, .arrived, .left: return nil
        }
    }
}
