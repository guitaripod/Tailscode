import Foundation

/// The land over the Journal's page, made of the page itself: a ridge as high at every hour as the
/// work of that hour, a light on it for every change, and over it the sky of the hour the sun is
/// at. Two days never look alike, and the same day always looks the same.
public struct JournalLake: Sendable, Equatable {
    /// How finely the ridges are drawn from side to side.
    public static let samples = 512
    static let mostLights = 180

    /// One change, as a light on the hillside.
    public struct Light: Sendable, Equatable {
        /// When it was made, 0 to 1 across the span.
        public let x: Double
        /// How far up the ridge it stands, 0 at the water to 1 at the crest.
        public let lift: Double
        public let size: Double
        /// It is on its machine alone.
        public let isUnsent: Bool

        public init(x: Double, lift: Double, size: Double, isUnsent: Bool) {
            self.x = x
            self.lift = lift
            self.size = size
            self.isUnsent = isUnsent
        }
    }

    /// The heights of the three ridges, far to near, 0 to 1, side to side.
    public let far: [Float]
    public let middle: [Float]
    public let near: [Float]
    public let lights: [Light]
    /// How many days it is across: 1, or 7.
    public let days: Int
    /// How far across the span is lived; past it the shore is flat and the sky is only a promise.
    public let lived: Double?
    /// Where the sun stands until somebody moves it: now while the span is being lived, or the
    /// hour with the most in it.
    public let rest: Double
    public let isQuiet: Bool

    public init(_ page: JournalPage) {
        let counts = page.hours.map { Double($0.changes) * 1.5 + Double($0.turns) }
        let seed = Self.seed(page.span.key)
        let most = max(counts.max() ?? 0, 6)
        let levels = counts.map { pow($0 / most, 0.62) }
        days = page.span.dayCount
        lived = page.lived
        isQuiet = page.isQuiet
        let hour = 1 / Double(max(counts.count, 1))
        let wide = days == 1 ? 1 : Double(days) * 0.6
        near = Self.ridge(levels, slope: 0.36 / wide, blur: 0.8 * wide, rough: 0.165, floor: 0.012, seed: seed)
        middle = Self.ridge(levels, slope: 0.17 / wide, blur: 1.9 * wide, rough: 0.12, floor: 0.10, seed: seed &+ 11).map { $0 * 0.78 }
        far = Self.ridge(levels, slope: 0.08 / wide, blur: 3.6 * wide, rough: 0.09, floor: 0.20, seed: seed &+ 29).map { $0 * 0.74 }
        if let lived = page.lived {
            rest = min(max(lived, 0.02), 0.98)
        } else if let peak = counts.indices.max(by: { counts[$0] < counts[$1] }), counts[peak] > 0 {
            rest = (Double(peak) + 0.5) * hour
        } else {
            rest = page.span.isWeek ? 0.5 : 0.78
        }
        lights = Self.lights(page, seed: seed)
    }

    /// A lake nobody has worked at, for while the day is still being read.
    public init(waiting span: JournalSpan) {
        self.init(
            JournalPage(
                span: span, chapters: [], talks: [],
                hours: [JournalPage.Hour](repeating: .init(), count: span.dayCount * 24)))
    }

    /// The height of the near ridge at `x`, for what is laid over it.
    public func height(at x: Double) -> Double {
        guard !near.isEmpty else { return 0 }
        return Double(near[min(max(Int(x * Double(near.count)), 0), near.count - 1)])
    }

    /// How much of the day's light the sky has with the sun at `x`, 0 for night to 1 for noon. The
    /// picture's own sky is lit by the same rule.
    public static func daylight(at x: Double, days: Int) -> Double {
        let along = min(max(x, 0), 0.999_99) * Double(max(days, 1))
        let hour = (along - along.rounded(.down)) * 24
        return eased(hour, from: 4.4, to: 10.8) * (1 - eased(hour, from: 15, to: 21.4))
    }

    private static func eased(_ value: Double, from: Double, to: Double) -> Double {
        let part = min(max((value - from) / (to - from), 0), 1)
        return part * part * (3 - 2 * part)
    }

    /// The hour of the page under `x`.
    public static func hour(at x: Double, of count: Int) -> Int { min(max(Int(x * Double(count)), 0), count - 1) }

    static func seed(_ key: String) -> UInt64 {
        key.utf8.reduce(0xcbf2_9ce4_8422_2325) { ($0 ^ UInt64($1)) &* 0x100_0000_01b3 }
    }

    /// A mountain line through `levels`: every hour is a peak as high as its work with slopes as
    /// steep as any other's, so a great hour is broad and a small one a foothill, softened over
    /// `blur` hours and broken into crags that are as rough as the place is high. An hour with
    /// nothing in it and nothing beside it is flat shore.
    private static func ridge(
        _ levels: [Double], slope: Double, blur: Double, rough: Double, floor: Double, seed: UInt64
    ) -> [Float] {
        let count = levels.count
        guard count > 0 else { return [Float](repeating: Float(floor), count: samples) }
        let scale = Double(samples) / Double(count)
        let reach = Int((max(blur * 3, 1 / slope)).rounded(.up))
        return (0..<samples).map { index in
            let at = (Double(index) + 0.5) / scale - 0.5
            var peak = 0.0, sum = 0.0, weight = 0.0
            for step in (Int(at.rounded()) - reach)...(Int(at.rounded()) + reach) {
                let away = abs(Double(step) - at), level = levels.indices.contains(step) ? levels[step] : 0
                let share = exp(-pow(away / blur, 2) / 2)
                peak = max(peak, level - (away * away + 0.09).squareRoot() * slope * (0.55 + 0.45 * level))
                sum += share * level
                weight += share
            }
            let level = peak * 0.72 + sum / weight * 0.34
            let place = Double(index) / Double(samples)
            let crag = noise(place * 9, seed) * 0.34 + noise(place * 23, seed &+ 3) * 0.32 + noise(place * 53, seed &+ 7) * 0.21
                + noise(place * 113, seed &+ 9) * 0.13
            let low = floor * (0.7 + 0.6 * (noise(place * 5, seed &+ 13) + 0.5))
            return Float(min(max(low + level * (1 + crag * rough * 4), 0), 1.25))
        }
    }

    /// Smooth noise from -0.5 to 0.5 along a line.
    static func noise(_ x: Double, _ seed: UInt64) -> Double {
        let cell = x.rounded(.down)
        let part = x - cell
        let ease = part * part * (3 - 2 * part)
        let a = chance(UInt64(bitPattern: Int64(cell)) &+ seed), b = chance(UInt64(bitPattern: Int64(cell) &+ 1) &+ seed)
        return a + (b - a) * ease - 0.5
    }

    /// The same number from 0 to 1 for the same seed, everywhere.
    static func chance(_ seed: UInt64) -> Double {
        var value = seed &+ 0x9e37_79b9_7f4a_7c15
        value = (value ^ (value >> 30)) &* 0xbf58_476d_1ce4_e5b9
        value = (value ^ (value >> 27)) &* 0x94d0_49bb_1331_11eb
        return Double((value ^ (value >> 31)) >> 11) / Double(UInt64(1) << 53)
    }

    /// Every change where it was made. A page with more of them than the eye can part keeps an even
    /// share from all of it.
    private static func lights(_ page: JournalPage, seed: UInt64) -> [Light] {
        let interval = page.span.interval()
        let changes = page.chapters.flatMap(\.pieces).flatMap(\.changes).sorted { ($0.at, $0.hash) < ($1.at, $1.hash) }
        let step = max(1, Double(changes.count) / Double(mostLights))
        return stride(from: 0.0, to: Double(changes.count), by: step).map { place in
            let change = changes[Int(place)]
            let own = Self.seed(change.hash) ^ seed
            let x = change.at.timeIntervalSince(interval.start) / max(interval.duration, 1)
            return Light(
                x: min(max(x, 0.004), 0.996), lift: 0.10 + 0.74 * pow(chance(own), 1.3),
                size: 0.7 + 0.6 * chance(own &+ 5), isUnsent: change.pushed == false)
        }
    }
}

/// What the lake's air is doing, which is how the page says what is going on without a spinner.
public enum JournalWeather: Sendable, Equatable {
    /// The servers are being asked: mist lies on the water and the land is only guessed at.
    case mist
    /// The model is writing: northern lights over the ridge, brighter with every word.
    case aurora
    case clear
    /// Nothing happened: the lake lies still.
    case still
    /// Nobody answered.
    case fog

    public init(_ phase: JournalReading.Phase, hasPage: Bool) {
        switch phase {
        case .gathering: self = hasPage ? .clear : .mist
        case .writing: self = .aurora
        case .written, .plain: self = .clear
        case .quiet: self = .still
        case .unreachable, .noServers: self = .fog
        }
    }
}

/// One moment of the lake, for whoever draws it.
public struct JournalLakeFrame: Sendable, Equatable {
    public struct Ripple: Sendable, Equatable {
        public var x: Double
        public var y: Double
        public var age: Double
        public var strength: Double
    }

    public var width = 0.0
    public var height = 0.0
    /// How much of its top lies under a bar: neither the sun nor a crest goes there.
    public var inset = 0.0
    public var time = 0.0
    /// How far the land has risen out of the water.
    public var rise = 0.0
    /// How far the last land has turned into the new one.
    public var turn = 1.0
    public var mist = 0.0
    public var aurora = 0.0
    /// A word that just landed.
    public var beat = 0.0
    public var gloom = 0.0
    /// Where the sun stands, 0 to 1 across, and how firmly it is held.
    public var sun = 0.5
    public var grip = 0.0
    public var ripples: [Ripple] = []

    public init() {}
}

/// Turns what the page knows into what the lake does. Every change is a movement from wherever it
/// stood, so a page that is there at once and one that takes ten seconds are both watched rather
/// than switched.
public struct JournalLakeDirector: Sendable {
    private static let rippleLife = 2.6
    private static let rippleMost = 4
    /// How far before its hour the sun sets out when a page is opened, so the day runs past on the
    /// way to it.
    private static let dawn = 0.42
    /// How long a shown page keeps moving at full rate after something happened.
    private static let lively = 2.4

    private var rise = StudioSpring(from: 0, to: 0, response: 1.5, damping: 0.78)
    private var sun = StudioSpring(from: 0.5, to: 0.5, response: 0.9, damping: 0.86)
    private var weather = JournalWeather.mist
    private var mist = 1.0
    private var aurora = 0.0
    private var gloom = 0.0
    private var beat = 0.0
    private var grip = 0.0
    private var turn = 1.0
    private var held: Double?
    private var rest = 0.5
    private var hasLand = false
    private var ripples: [(x: Double, y: Double, born: Double, strength: Double)] = []
    private var clock: Double?
    private var time = 0.0
    private var stirredAt = -Double.infinity
    private var size = (width: 0.0, height: 0.0, inset: 0.0)
    /// Nothing moves: the person asked the system for less motion.
    public var isStill = false

    public init() {}

    public mutating func fit(width: Double, height: Double, inset: Double = 0, at now: Double) {
        guard size != (width, height, inset) else { return }
        size = (width, height, inset)
        stirredAt = now
    }

    /// New land to show. The first rises out of the water; one after it takes its place.
    ///
    /// - Parameter isSame: whether it is the same day with more in it, which grows where it stands.
    public mutating func show(_ lake: JournalLake, isSame: Bool, at now: Double) {
        rest = lake.rest
        if held == nil {
            sun.target = rest
            if isStill {
                sun = StudioSpring(from: rest, to: rest, response: 0.9, damping: 0.86)
            } else if !hasLand {
                sun = StudioSpring(from: max(rest - Self.dawn, 0), to: rest, response: 2.2, damping: 1)
            }
        }
        turn = hasLand && !isStill ? 0 : 1
        if !isSame, hasLand, !isStill { beat = 0 }
        hasLand = true
        stirredAt = now
    }

    public mutating func weather(_ next: JournalWeather, at now: Double) {
        if next != weather { stirredAt = now }
        weather = next
        rise.target = next == .mist ? 0.12 : next == .fog ? 0.22 : 1
        guard isStill else { return }
        rise = StudioSpring(from: rise.target, to: rise.target, response: 1.5, damping: 0.78)
        mist = Self.mist(next)
        aurora = Self.aurora(next)
        gloom = next == .fog ? 1 : 0
    }

    /// Words landed.
    public mutating func stroke(at now: Double) {
        guard !isStill else { return }
        beat = min(1, beat * 0.6 + 0.5)
    }

    /// A finger holds the sun at `x`, or lets go of it.
    public mutating func hold(_ x: Double?, at now: Double) {
        held = x
        sun.target = x ?? rest
        if x != nil {
            sun = StudioSpring(from: isStill ? sun.target : sun.value, to: sun.target, response: 0.16, damping: 0.9)
        } else {
            sun = StudioSpring(from: isStill ? sun.target : sun.value, to: sun.target, response: 0.9, damping: 0.86)
        }
        stirredAt = now
    }

    /// Something touches the water at `x`, `y`, both 0 to 1 over the picture.
    public mutating func drop(x: Double, y: Double, strength: Double = 1, at now: Double) {
        guard !isStill else { return }
        ripples.append((x, y, now, strength))
        if ripples.count > Self.rippleMost { ripples.removeFirst() }
        stirredAt = now
    }

    public mutating func frame(at now: Double) -> JournalLakeFrame {
        let step = min(max(now - (clock ?? now), 0), 0.1)
        clock = now
        if !isStill { time += step }
        rise.advance(by: step)
        sun.advance(by: step)
        mist = Self.eased(mist, Self.mist(weather), step, 0.9)
        aurora = Self.eased(aurora, Self.aurora(weather), step, weather == .aurora ? 0.8 : 1.8)
        gloom = Self.eased(gloom, weather == .fog ? 1 : 0, step, 0.7)
        grip = Self.eased(grip, held == nil ? 0 : 1, step, 0.12)
        beat = Self.eased(beat, 0, step, 0.45)
        turn = min(1, turn + step / 0.9)
        ripples.removeAll { now - $0.born > Self.rippleLife }
        var frame = JournalLakeFrame()
        frame.width = size.width
        frame.height = size.height
        frame.inset = size.inset
        frame.time = time
        frame.rise = max(rise.value, 0)
        frame.turn = turn * turn * (3 - 2 * turn)
        frame.mist = mist
        frame.aurora = aurora
        frame.beat = beat
        frame.gloom = gloom
        frame.sun = min(max(sun.value, 0), 1)
        frame.grip = grip
        frame.ripples = ripples.map { .init(x: $0.x, y: $0.y, age: now - $0.born, strength: $0.strength) }
        return frame
    }

    /// How often it is worth drawing now: a held sun follows the finger as closely as the screen
    /// can, words and mist drift, and a page being read has only its water moving.
    public func pace(at now: Double) -> ColosseumPace {
        if isStill { return now - stirredAt < 0.3 ? .steady : .still }
        if held != nil || now - stirredAt < Self.lively || turn < 1 { return .full }
        if weather == .aurora || weather == .mist || beat > 0.02 || aurora > 0.05 || !ripples.isEmpty { return .steady }
        return .calm
    }

    private static func mist(_ weather: JournalWeather) -> Double {
        switch weather {
        case .mist: 1
        case .fog: 0.85
        case .still: 0.18
        case .aurora, .clear: 0.06
        }
    }

    private static func aurora(_ weather: JournalWeather) -> Double { weather == .aurora ? 1 : 0 }

    private static func eased(_ value: Double, _ goal: Double, _ step: Double, _ over: Double) -> Double {
        value + (goal - value) * (1 - exp(-step / over))
    }
}
