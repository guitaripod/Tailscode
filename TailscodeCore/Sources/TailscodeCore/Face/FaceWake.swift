import Foundation

/// The light a lifted agent's journey throws on the page, past what its face has room to draw: the
/// rush it rises out of the message box in, the blow going out across the page as rings, the comet's
/// tail it flies home on with sparks coming off it, and the flash, the ring and the sparks where it
/// hits its title. Each is a part with a life of its own that keeps the same number of points for all
/// of it, so a client that hands its compositor whole paths may do so, and all of them are in the page's
/// own points.
public struct FaceWake: Sendable {
    /// One light: when it is there, and what it is then.
    public struct Part: Sendable {
        public let starts: Double
        public let ends: Double
        private let drawn: @Sendable (Double) -> FaceLight

        init(from starts: Double, to ends: Double, _ drawn: @escaping @Sendable (Double) -> FaceLight) {
            self.starts = starts
            self.ends = ends
            self.drawn = drawn
        }

        public var lasts: Double { ends - starts }
        public var color: FaceRGB { drawn(starts).color }
        /// Whether it is an outline traced rather than filled, which it is for all of its life.
        public var isLine: Bool { drawn(starts).line > 0 }

        /// The light `time` seconds into the journey.
        public func light(at time: Double) -> FaceLight { drawn(min(ends, max(starts, time))) }
    }

    /// One soft round light that swells and dies where it stands.
    public struct Flash: Sendable {
        public let starts: Double
        public let ends: Double
        public let x: Double, y: Double
        public let color: FaceRGB
        private let radius: Double
        private let peak: Double

        init(_ place: FaceJourney.Place, reach: Double, from starts: Double, lasts: Double, color: FaceRGB, alpha: Double) {
            self.starts = starts
            ends = starts + lasts
            (x, y) = (place.x, place.y)
            radius = place.side * reach
            self.color = color
            peak = alpha
        }

        public var lasts: Double { ends - starts }

        /// The light `time` seconds into the journey: full at once, still opening as it fades.
        public func glow(at time: Double) -> FaceGlow {
            let k = min(1, max(0, (time - starts) / lasts))
            return FaceGlow(
                x: x, y: y, radius: radius * (0.6 + 0.4 * (1 - pow(1 - k, 3))), color: color,
                alpha: time < starts ? 0 : peak * pow(1 - k, 2))
        }
    }

    /// The soft lights, under every part.
    public let flashes: [Flash]
    /// The lights, the ones under the others first.
    public let parts: [Part]

    /// The light of `journey`, or of one leg of it, which is all a client asks for again when its title
    /// moved while the agent stood.
    public init(_ journey: FaceJourney, leg: FaceJourney.Leg? = nil, dark: Bool, wear: PowerWear = Power.current.wear(.send)) {
        let inks = Inks(wear.style.aura.light(journey.move.tier), dark: dark, strength: wear.strength)
        let plain = Inks(wear.style.aura.light(.rest), dark: dark, strength: wear.strength)
        var parts: [Part] = []
        if leg != .home { parts += FaceWake.rush(journey, plain) + FaceWake.shock(journey, inks) }
        if leg != .out { parts += FaceWake.tail(journey, inks) + FaceWake.landing(journey, inks) }
        self.parts = parts
        var flashes: [Flash] = []
        if leg != .home, journey.move.tier != .rest {
            flashes.append(
                Flash(journey.stand, reach: 2.1, from: journey.move.impact, lasts: 0.45, color: inks.glow, alpha: inks.lit(0.5)))
        }
        if leg != .out {
            flashes.append(
                Flash(journey.home, reach: 1.45, from: journey.landsAt, lasts: 0.3, color: inks.glow, alpha: inks.lit(0.85)))
        }
        self.flashes = flashes
    }

    /// The colours a journey is lit in: white light on a dark canvas and the tier's own deep edge on a
    /// light one, where white would vanish, as its show is.
    private struct Inks: Sendable {
        let hot: FaceRGB
        let glow: FaceRGB
        let spark: FaceRGB
        let strength: Double

        init(_ light: PowerLight, dark: Bool, strength: Double) {
            hot = dark ? light.glow.mixed(with: .white, 0.75) : light.edge.light.mixed(with: light.glow, 0.25)
            glow = light.glow
            spark = light.spark.on(dark: dark)
            self.strength = strength
        }

        func lit(_ alpha: Double) -> Double { PowerStrength.light(alpha, strength) }
    }

    /// The streak a face rises out of the message box on.
    private static func rush(_ journey: FaceJourney, _ inks: Inks) -> [Part] {
        guard journey.from != journey.home else { return [] }
        let from = journey.from, stand = journey.stand
        let ends = FaceLift.out + 0.16
        return [
            Part(from: 0, to: ends) { time in
                func share(_ time: Double) -> Double { 1 - pow(1 - min(1, max(0, time) / FaceLift.out), 3) }
                let head = share(time), tail = share(time - 0.13)
                let line = (0...points).map { index -> (x: Double, y: Double, heading: Double) in
                    let at = tail + (head - tail) * Double(index) / Double(points)
                    return (
                        from.x + (stand.x - from.x) * at, from.y + (stand.y - from.y) * at,
                        atan2(stand.y - from.y, stand.x - from.x)
                    )
                }
                return FaceLight(
                    outline: ribbon(line, widest: 0.34 * stand.side * min(1, 3 * (head - tail))), color: inks.glow,
                    alpha: inks.lit(0.4) * (1 - FaceScene.smooth((time - 0.16) / (ends - 0.16))))
            }
        ]
    }

    /// The blow going out across the page: streaks thrown clear of the face the way a hit is drawn, and
    /// two rings chasing each other, further and more of them the higher the tier.
    private static func shock(_ journey: FaceJourney, _ inks: Inks) -> [Part] {
        let tier = journey.move.tier
        guard tier != .rest else { return [] }
        let stand = journey.stand, impact = journey.move.impact
        let force = 0.8 + 0.2 * Double(tier.rawValue)
        func ring(after delay: Double, lasts: Double, far: Double, line: Double, alpha: Double, color: FaceRGB) -> Part {
            Part(from: impact + delay, to: impact + delay + lasts) { time in
                let age = time - impact - delay, k = age / lasts
                let round = FaceLight.Circle(
                    x: stand.x, y: stand.y, radius: stand.side * (0.5 + far * force * (1 - exp(-age / (0.3 * lasts)))))
                return FaceLight(
                    outline: circle(round.x, round.y, round.radius), color: color,
                    alpha: inks.lit(alpha) * (1 - FaceScene.smooth(k)), line: line * (1 - 0.85 * k), circle: round)
            }
        }
        let count = 14 + 2 * tier.rawValue
        let streaks = Part(from: impact, to: impact + 0.42) { time in
            let age = time - impact
            var steps: [BrandOutline.Step] = []
            for index in 0..<count {
                let key = UInt64(index), life = 0.2 + 0.16 * FaceScene.unit(key, 530, 0)
                let angle = 2 * .pi * (Double(index) + 0.7 * FaceScene.unit(key, 531, 0)) / Double(count)
                let far = stand.side * force * (0.5 + 0.55 * FaceScene.unit(key, 532, 0))
                let head = 0.62 * stand.side + far * (1 - pow(max(0, 1 - age / life), 3))
                let tail = 0.62 * stand.side + far * (1 - pow(max(0, 1 - max(0, age - 0.05) / life), 2))
                let long = max(0, head - tail)
                needle(
                    stand.x + tail * cos(angle), stand.y + tail * sin(angle), angle: angle, length: long,
                    width: long > 0 ? stand.side * (0.018 + 0.022 * FaceScene.unit(key, 533, 0)) : 0, into: &steps)
            }
            return FaceLight(outline: BrandOutline(steps: steps), color: inks.hot, alpha: inks.lit(0.9))
        }
        return [
            ring(after: 0.05, lasts: 0.5, far: 1.0, line: 0.05 * stand.side, alpha: 0.4, color: inks.glow),
            ring(after: 0, lasts: 0.42, far: 1.25, line: 0.022 * stand.side, alpha: 0.8, color: inks.hot), streaks,
        ]
    }

    /// The comet's tail: a broad one in the tier's light, a narrow hot one inside it, and the sparks
    /// that come off it and burn out where they were left. It is still drawn in for a moment after the
    /// face has landed.
    private static func tail(_ journey: FaceJourney, _ inks: Inks) -> [Part] {
        let ends = journey.landsAt + lag
        func streak(width: Double, lag: Double, color: FaceRGB, alpha: Double) -> Part {
            Part(from: journey.leavesAt, to: ends) { time in
                let head = journey.progress(at: time), tail = journey.progress(at: time - lag)
                let line = (0...points).map { journey.track.at(tail + (head - tail) * Double($0) / Double(points)) }
                let side = journey.stand.side * journey.size(at: head)
                return FaceLight(
                    outline: ribbon(line, widest: width * side), color: color,
                    alpha: inks.lit(alpha) * (1 - FaceScene.smooth((time - journey.landsAt) / (ends - journey.landsAt))))
            }
        }
        let shed = (0..<14).map { index -> (born: Double, seed: UInt64) in
            (journey.leavesAt + journey.flight.route.length * (0.24 + 0.72 * Double(index) / 14), UInt64(index))
        }
        let sparks = Part(from: journey.leavesAt, to: journey.endsAt) { time in
            var steps: [BrandOutline.Step] = []
            for spark in shed {
                let age = time - spark.born, life = 0.28 + 0.1 * FaceScene.unit(spark.seed, 510, 0)
                let at = journey.track.at(journey.progress(at: spark.born))
                let side = FaceScene.unit(spark.seed, 511, 0) < 0.5 ? -1.0 : 1.0
                let away = at.heading + side * (.pi / 2 + 0.5 * FaceScene.unit(spark.seed, 512, 0))
                let drift = journey.stand.side * (0.08 + 0.34 * (1 - exp(-max(0, age) / 0.12)) * FaceScene.unit(spark.seed, 513, 0))
                let lit = age > 0 && age < life ? sin(.pi * pow(age / life, 0.6)) : 0
                star(
                    at.x + drift * cos(away), at.y + drift * sin(away),
                    lit * journey.stand.side * (0.03 + 0.035 * FaceScene.unit(spark.seed, 514, 0)), into: &steps)
            }
            return FaceLight(outline: BrandOutline(steps: steps), color: inks.spark, alpha: inks.lit(0.95))
        }
        return [
            streak(width: 0.62, lag: lag, color: inks.glow, alpha: 0.42),
            streak(width: 0.24, lag: 0.7 * lag, color: inks.hot, alpha: 0.85),
            sparks,
        ]
    }

    /// Where the face hits its title: a ring off it and sparks thrown clear.
    private static func landing(_ journey: FaceJourney, _ inks: Inks) -> [Part] {
        let home = journey.home, hit = journey.landsAt
        let ring = Part(from: hit, to: hit + 0.34) { time in
            let k = (time - hit) / 0.34
            let round = FaceLight.Circle(x: home.x, y: home.y, radius: home.side * (0.42 + 0.85 * (1 - pow(1 - k, 3))))
            return FaceLight(
                outline: circle(round.x, round.y, round.radius), color: inks.hot,
                alpha: inks.lit(0.9) * (1 - FaceScene.smooth(k)), line: max(1.5, 0.06 * home.side) * (1 - 0.8 * k),
                circle: round)
        }
        let thrown = Part(from: hit, to: journey.endsAt) { time in
            let age = time - hit
            var steps: [BrandOutline.Step] = []
            for index in 0..<10 {
                let key = UInt64(index), life = 0.24 + 0.12 * FaceScene.unit(key, 520, 0)
                let angle = 2 * .pi * (Double(index) + 0.6 * FaceScene.unit(key, 521, 0)) / 10
                let out = home.side * (0.45 + (0.5 + 0.5 * FaceScene.unit(key, 522, 0)) * (1 - exp(-age / 0.09)))
                let long = age < life ? home.side * 0.26 * (1 - age / life) : 0
                needle(
                    home.x + out * cos(angle), home.y + out * sin(angle), angle: angle, length: long,
                    width: max(1.2, 0.05 * home.side) * (long > 0 ? 1 : 0), into: &steps)
            }
            return FaceLight(outline: BrandOutline(steps: steps), color: inks.spark, alpha: inks.lit(1))
        }
        return [ring, thrown]
    }

    /// How long behind the face the end of its tail is, in seconds.
    private static let lag = 0.17
    /// How many stretches a streak is drawn in.
    private static let points = 28

    /// A streak along `line`, a point at its tail and `widest` across at its head, rounded off there.
    private static func ribbon(_ line: [(x: Double, y: Double, heading: Double)], widest: Double) -> BrandOutline {
        guard let head = line.last else { return BrandOutline(steps: []) }
        var left: [(Double, Double)] = [], right: [(Double, Double)] = []
        for (index, at) in line.enumerated() {
            let half = widest / 2 * pow(Double(index) / Double(max(1, line.count - 1)), 1.25)
            let nx = -sin(at.heading), ny = cos(at.heading)
            left.append((at.x + nx * half, at.y + ny * half))
            right.append((at.x - nx * half, at.y - ny * half))
        }
        let cap = (1..<8).map { index -> (Double, Double) in
            let angle = head.heading + .pi / 2 - .pi * Double(index) / 8
            return (head.x + widest / 2 * cos(angle), head.y + widest / 2 * sin(angle))
        }
        let round = left + cap + right.reversed()
        return BrandOutline(steps: [.move(x: round[0].0, y: round[0].1)] + round.dropFirst().map { .line(x: $0.0, y: $0.1) } + [.close])
    }

    private static func circle(_ x: Double, _ y: Double, _ r: Double) -> BrandOutline {
        let k = 0.5523 * r
        return BrandOutline(steps: [
            .move(x: x + r, y: y),
            .curve(x1: x + r, y1: y + k, x2: x + k, y2: y + r, x: x, y: y + r),
            .curve(x1: x - k, y1: y + r, x2: x - r, y2: y + k, x: x - r, y: y),
            .curve(x1: x - r, y1: y - k, x2: x - k, y2: y - r, x: x, y: y - r),
            .curve(x1: x + k, y1: y - r, x2: x + r, y2: y - k, x: x + r, y: y),
            .close,
        ])
    }

    /// A four-pointed glint about a point, nothing at size naught.
    private static func star(_ x: Double, _ y: Double, _ size: Double, into steps: inout [BrandOutline.Step]) {
        let w = size * 0.24
        let round = [(0, -size), (w, -w), (size, 0), (w, w), (0, size), (-w, w), (-size, 0), (-w, -w)]
        for (index, point) in round.enumerated() {
            steps.append(index == 0 ? .move(x: x + point.0, y: y + point.1) : .line(x: x + point.0, y: y + point.1))
        }
        steps.append(.close)
    }

    /// A thin streak from a point outward, nothing at length naught.
    private static func needle(
        _ x: Double, _ y: Double, angle: Double, length: Double, width: Double, into steps: inout [BrandOutline.Step]
    ) {
        let c = cos(angle), s = sin(angle), half = width / 2
        steps += [
            .move(x: x, y: y), .line(x: x + c * length * 0.7 - s * half, y: y + s * length * 0.7 + c * half),
            .line(x: x + c * length, y: y + s * length),
            .line(x: x + c * length * 0.7 + s * half, y: y + s * length * 0.7 - c * half), .close,
        ]
    }
}
