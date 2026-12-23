import Foundation

/// Where a lifted agent's face stands at one instant: its middle on the page, how it is turned,
/// stretched and sized about that middle against the size it transforms at, and how much of it shows.
public struct FaceStance: Sendable, Equatable {
    public var x: Double, y: Double
    /// The map about the middle, y down: a point `(u, v)` off it lands at `(a u + c v, b u + d v)`.
    public var a: Double, b: Double, c: Double, d: Double
    public var alpha: Double

    init(x: Double, y: Double, map: FaceAffine, alpha: Double = 1) {
        self.x = x
        self.y = y
        (a, b, c, d) = (map.a, map.b, map.c, map.d)
        self.alpha = alpha
    }
}

/// Everything a lifted agent does between leaving and coming home: it springs out, stands over the
/// chat through the whole of its transformation, flies into the title and is squashed against it as it
/// lands. A chat's first message calls its agent up out of the message box, or out of the title where
/// the person has already seen it there, to the middle of the empty page and home by one of
/// `FaceFlight`'s ways; a later climb lifts it a little out of the title and straight back. Every
/// client draws it from here, so it is one flight on every desk.
public struct FaceJourney: Sendable {
    /// A face on the page: its middle and its side.
    public struct Place: Sendable, Equatable {
        public var x: Double, y: Double, side: Double

        public init(x: Double, y: Double, side: Double) {
            self.x = x
            self.y = y
            self.side = side
        }
    }

    public let move: PowerMoment
    public let from: Place
    /// Where it transforms, at the size it is painted at.
    public let stand: Place
    /// The title's face, which may move under it as the chat is given its name.
    public private(set) var home: Place
    public let flight: FaceFlight
    /// How far off its straight way home the flight may go and stay on the page.
    let room: Double
    private(set) var track: FaceTrack

    /// How long the face takes to settle once it has landed.
    public static let settle = 0.36

    /// A journey from `from` over `stand` to `home`. A flight with no page to fly over goes straight.
    public init(move: PowerMoment, from: Place, stand: Place, home: Place, flight: FaceFlight, room: Double) {
        self.move = move
        self.from = from
        self.stand = stand
        self.home = home
        let far = ((home.x - stand.x) * (home.x - stand.x) + (home.y - stand.y) * (home.y - stand.y)).squareRoot()
        let flight = far > 1.1 * stand.side ? flight : .straight
        self.flight = flight
        self.room = room
        track = FaceTrack(flight, from: (stand.x, stand.y), to: (home.x, home.y), room: room)
    }

    /// A stretch of the page: a title's face, a chat's pane, its message box.
    public struct Area: Sendable, Equatable {
        public var x: Double, y: Double, width: Double, height: Double

        public init(x: Double, y: Double, width: Double, height: Double) {
            self.x = x
            self.y = y
            self.width = width
            self.height = height
        }

        var middle: (x: Double, y: Double) { (x + width / 2, y + height / 2) }
    }

    /// The journey `move` sets off over a chat's `pane`, for a face painted `whole` across: out of
    /// `title`, or out of the message `box` when the chat came onto the screen with the message and its
    /// title was never seen without its agent (`calledUp`). A chat that `begins` with it stands its agent
    /// in the middle of the empty page over the box and draws it a way home by `seed`; in any other it
    /// stands just under the title and goes straight back.
    public init(
        _ move: PowerMoment, begins: Bool, whole: Double, title: Area, pane: Area, box: Area?, calledUp: Bool = false,
        seed: String
    ) {
        let home = Place(x: title.middle.x, y: title.middle.y, side: title.width)
        let top = max(title.y + title.height, pane.y), half = whole * (0.5 + FaceLift.margin / 2)
        let floor = box.map { min($0.y, pane.y + pane.height) } ?? pane.y + pane.height
        let under = top + 22 + half
        let y =
            begins
            ? max(under, min(top + 0.46 * (floor - top), floor - half - 34)) : min(under, pane.middle.y)
        let stand = Place(x: pane.middle.x, y: y, side: whole)
        let from = calledUp ? box.map { Place(x: $0.middle.x, y: $0.middle.y, side: title.width) } ?? home : home
        let flight = begins ? FaceFlight.next(for: seed) : .straight
        let left = min(pane.x, title.x), right = max(pane.x + pane.width, title.x + title.width)
        self = FaceJourney.fitted(
            FaceJourney(move: move, from: from, stand: stand, home: home, flight: flight, room: whole * 1.6),
            between: left, right)
    }

    /// `journey` kept between `left` and `right` and never over its title: by its other side where that has more room, and
    /// closer to its straight way for as long as either is too wide.
    static func fitted(_ journey: FaceJourney, between left: Double, _ right: Double) -> FaceJourney {
        var room = journey.room
        while room > 0.15 * journey.stand.side {
            for way in [journey.flight.way, -journey.flight.way] {
                let tried = FaceJourney(
                    move: journey.move, from: journey.from, stand: journey.stand, home: journey.home,
                    flight: FaceFlight(journey.flight.route, way: way), room: room)
                let fits = stride(from: 0.0, through: 1, by: 0.005).allSatisfy { share in
                    let (x, y, _) = tried.track.at(share), half = 0.56 * tried.stand.side * tried.size(at: share)
                    return x - half >= min(left, tried.home.x - half) && x + half <= max(right, tried.home.x + half)
                        && y >= tried.home.y - 0.02 * tried.stand.side
                }
                if fits { return tried }
            }
            room *= 0.8
        }
        return FaceJourney(
            move: journey.move, from: journey.from, stand: journey.stand, home: journey.home, flight: .straight, room: 0)
    }

    /// When it sets off home, and when it gets there.
    public var leavesAt: Double { move.duration - flight.route.length }
    public var landsAt: Double { move.duration }
    /// When the last of it is over.
    public var endsAt: Double { move.duration + FaceJourney.settle }

    /// The two halves of it, for a client that hands its compositor whole animations: out and
    /// through the show, and the flight home with the landing.
    public enum Leg: Sendable { case out, home }

    /// The instants worth handing over for `leg`, first to last: a hundred and twenty a second while the
    /// face moves and none between while it stands.
    public func times(_ leg: Leg) -> [Double] {
        let from = leg == .out ? 0 : leavesAt, to = leg == .out ? min(leavesAt, 0.4) : endsAt
        let count = max(1, Int(((to - from) * 120).rounded(.up)))
        let moving = (0...count).map { from + (to - from) * Double($0) / Double(count) }
        return leg == .out && to < leavesAt ? moving + [leavesAt] : moving
    }

    /// The title's face has moved: the flight now ends there.
    public mutating func lands(at home: Place) {
        guard home != self.home else { return }
        self.home = home
        track = FaceTrack(flight, from: (stand.x, stand.y), to: (home.x, home.y), room: room)
    }

    /// Where the face stands `time` seconds in.
    public func stance(at time: Double) -> FaceStance {
        if time < leavesAt { return standing(at: time) }
        if time < landsAt { return flying(at: time) }
        return landed(since: time - landsAt)
    }

    /// The share of the flight's time that has passed since its crouch ended.
    func aloft(at time: Double) -> Double {
        let k = (time - leavesAt) / flight.route.length, crouch = flight.route.crouch
        return min(1, max(0, (k - crouch) / (1 - crouch)))
    }

    /// How far along its line home the face is.
    func progress(at time: Double) -> Double { flight.progress(aloft(at: time)) }

    /// The face's size against the one it transforms at, that far along: large for most of the way.
    func size(at progress: Double) -> Double {
        let shrunk = home.side / stand.side
        return flight.route == .straight ? 1 + (shrunk - 1) * progress : 1 + (shrunk - 1) * pow(progress, 1.3)
    }

    private func standing(at time: Double) -> FaceStance {
        let (share, scale) = FaceLift.flight(at: max(0, time), duration: .infinity, shrunk: from.side / stand.side)
        let x = from.x + (stand.x - from.x) * share, y = from.y + (stand.y - from.y) * share
        let rising = pow(1 - min(1, max(0, time) / FaceLift.out), 2)
        let far = ((stand.x - from.x) * (stand.x - from.x) + (stand.y - from.y) * (stand.y - from.y)).squareRoot()
        let stretch = 1 + 0.35 * rising * min(1, far / (2 * stand.side))
        return FaceStance(
            x: x, y: y,
            map: FaceJourney.map(
                size: scale, turn: 0, along: atan2(stand.y - from.y, stand.x - from.x), stretch: from == home ? 1 : stretch),
            alpha: from == home ? 1 : min(1, max(0, time) / 0.06))
    }

    private func flying(at time: Double) -> FaceStance {
        let share = aloft(at: time), progress = flight.progress(share)
        let at = track.at(progress)
        guard flight.route != .straight else {
            return FaceStance(x: at.x, y: at.y, map: FaceJourney.map(size: size(at: progress), turn: 0, along: 0, stretch: 1))
        }
        guard share > 0 else {
            let crouch = sin(.pi * min(1, (time - leavesAt) / (flight.route.length * flight.route.crouch)))
            return FaceStance(
                x: at.x - 0.05 * crouch * stand.side * cos(track.bearing), y: at.y - 0.05 * crouch * stand.side * sin(track.bearing),
                map: FaceJourney.map(size: 1, turn: 0, along: track.bearing, stretch: 1 - 0.17 * crouch))
        }
        let step = 0.01
        let speed = (flight.progress(min(1, share + step)) - flight.progress(max(0, share - step))) / (2 * step)
        let eased = FaceScene.smooth(share / 0.12)
        let stretch = 1 + 0.26 * min(1.2, max(0, speed) / 1.5) * eased
        let heading = flight.route == .slingshot ? track.bearing : leaning(at: share), turned = heading - track.bearing
        let turn =
            flight.route == .loop
            ? turned : 0.55 * sin(turned) * eased * (1 - FaceScene.smooth((share - 0.82) / 0.18))
        return FaceStance(
            x: at.x, y: at.y,
            map: FaceJourney.map(size: size(at: progress), turn: turn, along: heading, stretch: stretch))
    }

    /// Which way the body lies `share` of the way through the flight: where the line goes round about
    /// then, so it swings through a corner the line turns at once.
    private func leaning(at share: Double) -> Double {
        let around = (-3...3).map { min(1, max(0, share + 0.03 * Double($0))) }
        return around.map { track.at(flight.progress($0)).heading }.reduce(0, +) / Double(around.count)
    }

    /// Squashed against the title along the way it came in, springing back past its size and still.
    private func landed(since age: Double) -> FaceStance {
        let shrunk = home.side / stand.side
        guard age < FaceJourney.settle else {
            return FaceStance(x: home.x, y: home.y, map: .scale(shrunk, shrunk))
        }
        return FaceStance(
            x: home.x, y: home.y,
            map: FaceJourney.map(
                size: shrunk, turn: 0, along: track.at(1).heading, stretch: FaceJourney.recoil(since: age)))
    }

    /// How long the face is along the way it came in, `age` seconds after it hit.
    private static func recoil(since age: Double) -> Double {
        guard age >= 0, age < settle else { return 1 }
        return 1 - 0.34 * exp(-age / 0.085) * cos(2 * .pi * age / 0.2) * (1 - FaceScene.smooth((age - 0.7 * settle) / (0.3 * settle)))
    }

    /// Sized, turned, and drawn out along `along` by `stretch`, giving back across it what it takes, so
    /// it reads as one body being thrown.
    private static func map(size: Double, turn: Double, along: Double, stretch: Double) -> FaceAffine {
        let across = pow(stretch, -0.75)
        return FaceAffine.scale(size, size).then(.turn(turn)).then(.turn(-along)).then(.scale(stretch, across))
            .then(.turn(along))
    }
}
