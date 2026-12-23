import Foundation

/// The way an agent flies home from where it stood to transform. A chat that has just begun has the
/// whole page to fly over, so its agent takes one of several ways there and never the same one twice
/// running, which is what keeps a thing seen for every new chat worth seeing; one lifted a moment out
/// of a chat already under way has a hand's breadth to go and takes it straight.
public struct FaceFlight: Sendable, Equatable {
    public enum Route: String, Sendable, CaseIterable {
        /// Straight in, gathering speed.
        case straight
        /// Out to one side and round into the title on a long curve.
        case swoop
        /// Up, once right round, and on up.
        case loop
        /// Winding round its own way up in tightening turns.
        case corkscrew
        /// Drawn back first, then let go.
        case slingshot
        /// Three quick dashes, each off the end of the last.
        case zigzag

        /// The ways across an open page.
        public static let far: [Route] = [.swoop, .loop, .corkscrew, .slingshot, .zigzag]

        /// How long the flight takes, from the crouch before it to the title.
        var length: Double {
            switch self {
            case .straight: return FaceLift.back
            case .swoop, .slingshot: return 0.6
            case .corkscrew, .zigzag: return 0.66
            case .loop: return 0.74
            }
        }

        /// The share of the flight spent crouching before it sets off.
        var crouch: Double { self == .straight ? 0 : 0.16 }
    }

    public let route: Route
    /// Which side of the straight line the flight goes out to first, 1 or -1.
    public let way: Double

    public init(_ route: Route, way: Double = 1) {
        self.route = route
        self.way = way < 0 ? -1 : 1
    }

    public static let straight = FaceFlight(.straight)

    /// The flight for a chat that begins now: whichever `seed` (its id) draws of the ways `last` was
    /// not.
    static func drawn(for seed: String, after last: Route?) -> FaceFlight {
        var hash: UInt64 = 0xCBF2_9CE4_8422_2325
        for byte in seed.utf8 { hash = (hash ^ UInt64(byte)) &* 0x0000_0100_0000_01B3 }
        let ways = Route.far.filter { $0 != last }
        let index = Int(FaceScene.unit(hash, 501, 0) * Double(ways.count))
        return FaceFlight(ways[min(index, ways.count - 1)], way: FaceScene.unit(hash, 502, 0) < 0.5 ? -1 : 1)
    }

    /// The flight for the chat called `seed`, never by the way the last new chat's agent took.
    public static func next(for seed: String) -> FaceFlight { roster.next(for: seed) }

    private static let roster = Roster()

    private final class Roster: @unchecked Sendable {
        private let lock = NSLock()
        private var last: Route?

        func next(for seed: String) -> FaceFlight {
            lock.withLock {
                let flight = FaceFlight.drawn(for: seed, after: last)
                last = flight.route
                return flight
            }
        }
    }

    /// How far along its way the flight is `share` of the way through its time, once the crouch is
    /// over: moving from the first instant and still gathering speed when it gets there, so it hits
    /// the title rather than arriving at it.
    func progress(_ share: Double) -> Double {
        let share = min(1, max(0, share))
        switch route {
        case .straight: return share * share * share
        case .swoop: return 0.42 * share + 0.58 * share * share
        case .loop: return 0.6 * share + 0.4 * share * share
        case .corkscrew: return 0.5 * share + 0.5 * share * share
        case .zigzag: return dashes(share)
        case .slingshot:
            guard share > FaceFlight.release else {
                let pull = share / FaceFlight.release
                return FaceFlight.drawBack * (1 - (1 - pull) * (1 - pull))
            }
            let loose = (share - FaceFlight.release) / (1 - FaceFlight.release)
            return FaceFlight.drawBack + (1 - FaceFlight.drawBack) * (0.3 * loose + 0.7 * loose * loose)
        }
    }

    /// Three dashes that each start hard and hang a moment at the turn, the last one hardest.
    private func dashes(_ share: Double) -> Double {
        let ends = [0.0, 0.3, 0.68, 1.0], turns = [0.0, 0.36, 0.7, 1.0]
        for leg in 0..<3 where share <= turns[leg + 1] {
            let k = (share - turns[leg]) / (turns[leg + 1] - turns[leg])
            let dash = leg == 2 ? 0.45 * k + 0.55 * k * k : 1 - pow(1 - k, 1.9)
            return ends[leg] + (ends[leg + 1] - ends[leg]) * dash
        }
        return 1
    }

    /// When in the flight a slingshot is let go, and the share of its whole way that drawing it back
    /// was.
    private static let release = 0.4
    private static let drawBack = reach / (1 + 2 * reach)
    /// How far back a slingshot is drawn, as a share of the way home.
    private static let reach = 0.17

    /// The line the flight follows over a distance of `far`, as points along the straight way home and
    /// off to its first side, never further off it than `room`.
    func line(far: Double, room: Double) -> [(along: Double, off: Double)] {
        let count = 96
        let shares = (0...count).map { Double($0) / Double(count) }
        switch route {
        case .straight:
            return shares.map { ($0 * far, 0) }
        case .swoop:
            let wide = min(0.55 * far, room)
            return shares.map { s in
                let r = 1 - s
                let first = 3 * r * r * s, second = 3 * r * s * s
                return (far * (-0.1 * first + 0.7 * second + s * s * s), wide * (1.25 * first + 1.3 * second))
            }
        case .loop:
            let radius = min(0.19 * far, room / 2), foot = 0.42 * far
            let into = shares.filter { Int(($0 * 96).rounded()).isMultiple(of: 4) }
            return into.map { ($0 * foot, 0) }
                + shares.dropFirst().map { (foot + radius * sin(2 * .pi * $0), radius * (1 - cos(2 * .pi * $0))) }
                + into.dropFirst().map { (foot + $0 * (far - foot), 0) }
        case .corkscrew:
            let wide = min(0.25 * far, room)
            return shares.map { s in (s * far, wide * sin(3 * .pi * s) * pow(sin(.pi * s), 0.6) * (1 - 0.4 * s)) }
        case .slingshot:
            let back = FaceFlight.reach * far
            return shares.map { (-$0 * back, 0) } + shares.dropFirst().map { (-back + $0 * (far + back), 0) }
        case .zigzag:
            let wide = min(0.34 * far, room)
            var corners = [(along: 0.0, off: 0.0), (0.3 * far, wide), (0.64 * far, -0.85 * wide), (far, 0)]
            for _ in 0..<3 { corners = FaceFlight.rounded(corners) }
            return corners
        }
    }

    /// The same line with every corner cut, its ends where they were.
    private static func rounded(_ line: [(along: Double, off: Double)]) -> [(along: Double, off: Double)] {
        guard let first = line.first, let last = line.last else { return line }
        var cut = [first]
        for (a, b) in zip(line, line.dropFirst()) {
            cut.append((a.along + (b.along - a.along) * 0.2, a.off + (b.off - a.off) * 0.2))
            cut.append((a.along + (b.along - a.along) * 0.8, a.off + (b.off - a.off) * 0.8))
        }
        return cut + [last]
    }
}

/// A flight's line laid over the page from where the agent stands to its title, walked by the share of
/// its length.
struct FaceTrack: Sendable {
    private let xs: [Double]
    private let ys: [Double]
    /// How far along each point is, as a share of the whole.
    private let walked: [Double]
    /// Which way the line is heading at each point, never turned back by a whole turn.
    private let headings: [Double]
    /// Which way the title lies.
    let bearing: Double

    init(_ flight: FaceFlight, from: (x: Double, y: Double), to: (x: Double, y: Double), room: Double) {
        let dx = to.x - from.x, dy = to.y - from.y
        let bearing = atan2(dy, dx)
        self.bearing = bearing
        let line = flight.line(far: (dx * dx + dy * dy).squareRoot(), room: max(0, room))
        let c = cos(bearing), s = sin(bearing)
        let xs = line.map { from.x + $0.along * c - $0.off * flight.way * s }
        let ys = line.map { from.y + $0.along * s + $0.off * flight.way * c }
        self.xs = xs
        self.ys = ys
        var walked = [0.0], headings: [Double] = []
        var heading = bearing
        for index in 1..<xs.count {
            let x = xs[index] - xs[index - 1], y = ys[index] - ys[index - 1]
            let step = (x * x + y * y).squareRoot()
            walked.append(walked[index - 1] + step)
            if step > 1e-9 {
                let turned = atan2(y, x) - heading
                heading += turned - 2 * .pi * (turned / (2 * .pi)).rounded()
            }
            headings.append(heading)
        }
        let whole = max(walked.last ?? 0, 1e-9)
        self.walked = walked.map { $0 / whole }
        self.headings = [headings.first ?? bearing] + headings
    }

    func at(_ share: Double) -> (x: Double, y: Double, heading: Double) {
        let share = min(1, max(0, share))
        var low = 0, high = walked.count - 1
        while high - low > 1 {
            let middle = (low + high) / 2
            if walked[middle] <= share { low = middle } else { high = middle }
        }
        let gap = walked[high] - walked[low]
        let k = gap > 1e-12 ? min(1, max(0, (share - walked[low]) / gap)) : 1
        return (
            xs[low] + (xs[high] - xs[low]) * k, ys[low] + (ys[high] - ys[low]) * k,
            headings[low] + (headings[high] - headings[low]) * k
        )
    }
}
