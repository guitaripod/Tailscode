import Foundation

/// How much a usage meter may move. A meter is a game's gauge while somebody is looking at it, a
/// quieter one on a surface the person asked to keep calm, and a still picture whenever the system
/// asks for less motion, the battery is being saved or the device is running hot.
public enum MeterLiveliness: Sendable, Equatable {
    /// Every motion: the flowing light, the glints, the embers off the head, the overload at the
    /// wall, a spring and a flash when the reading moves.
    case live
    /// Muted colours: the light still flows, slower and dimmer, a glint passes now and then, and
    /// nothing throws sparks or crackles.
    case hushed
    /// The resting picture: the state's colour, glow and marks with nothing that needs a clock. A
    /// new reading is shown at once.
    case still

    /// The liveliness a meter gets from the person's muted-colours choice and whether the device
    /// asked for stillness.
    public static func resolve(calm: Bool, holdsStill: Bool) -> MeterLiveliness {
        if holdsStill { return .still }
        return calm ? .hushed : .live
    }
}

/// How often a meter wants to be drawn. A renderer runs its clock at the fastest tempo any meter it
/// can see asks for, and stops it when every one of them is at rest.
public enum MeterTempo: Int, Sendable, Comparable {
    /// Nothing moves: the last frame drawn is the picture.
    case rest
    /// Only slow light moves: the flow, its shimmer, a breath and the tail's march, which read as
    /// smooth at half the ambient rate. A calm meter spends most of its life here.
    case drift
    /// The ambient motion: a glint sweeping, embers in the air, a spent meter crackling, all slow
    /// enough for thirty frames.
    case ambient
    /// The reading is moving: a spring or a flash that a person watches happen.
    case brisk

    public static func < (lhs: MeterTempo, rhs: MeterTempo) -> Bool { lhs.rawValue < rhs.rawValue }

    /// Whether a meter at this tempo is owed a frame on a clock tick at `time`, given when it was
    /// last drawn (nil for never, or for a picture that must be drawn again) and the rate the
    /// clock runs at. A meter as fast as the clock draws on every tick; a slower one on the first
    /// tick in each new slot of its own rate, on a grid of absolute time every meter shares, so
    /// the meters drifting on a screen change on the same tick and the screen is composed once for
    /// all of them.
    public func owesFrame(at time: TimeInterval, lastDrawn: TimeInterval?, clockRate: Int) -> Bool {
        guard let lastDrawn else { return true }
        guard self != .rest else { return false }
        guard framesPerSecond < clockRate else { return true }
        let rate = Double(framesPerSecond)
        return ActivityTuning.frameSlot(at: time, rate: rate)
            != ActivityTuning.frameSlot(at: lastDrawn, rate: rate)
    }

    /// Frames a second for the tempo, the most a clock asks of the display.
    public var framesPerSecond: Int {
        switch self {
        case .rest: return 0
        case .drift: return MeterTuning.driftRate
        case .ambient: return MeterTuning.ambientRate
        case .brisk: return MeterTuning.briskRate
        }
    }
}

/// One ember thrown off a meter's head, measured in the meter's own thickness so a 6pt bar and a
/// 10pt ring throw sparks of the same character. `back` is how far behind the head it has drifted
/// along the meter, `rise` how far it has climbed from the centre line (outward, on a ring).
public struct MeterSpark: Sendable, Equatable {
    public var back: Double
    public var rise: Double
    public var radius: Double
    public var alpha: Double

    public init(back: Double, rise: Double, radius: Double, alpha: Double) {
        self.back = back
        self.rise = rise
        self.radius = radius
        self.alpha = alpha
    }
}

/// Everything a renderer needs to draw one meter at one instant, beyond the reading's own marks.
/// Fractions are of the meter's length; strengths run from 0 to 1.
public struct MeterFrame: Sendable, Equatable {
    /// Where the head is drawn: the reading, sprung toward when it changes.
    public var fill: Double
    /// The stretch the last rise added, flashing white as it lands and fading back into the walk.
    public var chipFrom: Double
    public var chipTo: Double
    public var chip: Double
    /// The light flowing through the fill toward the head: its phase in band spacings and how
    /// bright it runs.
    public var flowPhase: Double
    public var flow: Double
    /// A specular glint sweeping the fill from the empty end to the head, as a fraction of the fill
    /// (from just before it to just past it), or nil between sweeps.
    public var glint: Double?
    public var glintStrength: Double
    /// How hot the head burns: its core and its flare, raised by the state and by a reading that is
    /// still moving.
    public var heat: Double
    /// The share of the halo shown this instant: a spent window breathes.
    public var breath: Double
    /// The current crackling along a spent meter, and the clock it crackles to.
    public var overload: Double
    public var crackle: Double
    /// How far the projected tail's stripes have marched toward where it lands, in stripe pitches.
    public var march: Double
    public var sparks: [MeterSpark]
    public var tempo: MeterTempo

    /// Whether the frame needs no clock: a renderer may draw it once and stop.
    public var settled: Bool { tempo == .rest }

    public init(
        fill: Double, chipFrom: Double = 0, chipTo: Double = 0, chip: Double = 0,
        flowPhase: Double = 0, flow: Double = 0, glint: Double? = nil, glintStrength: Double = 0,
        heat: Double = 0, breath: Double = 1, overload: Double = 0, crackle: Double = 0,
        march: Double = 0, sparks: [MeterSpark] = [], tempo: MeterTempo = .rest
    ) {
        self.fill = fill
        self.chipFrom = chipFrom
        self.chipTo = chipTo
        self.chip = chip
        self.flowPhase = flowPhase
        self.flow = flow
        self.glint = glint
        self.glintStrength = glintStrength
        self.heat = heat
        self.breath = breath
        self.overload = overload
        self.crackle = crackle
        self.march = march
        self.sparks = sparks
        self.tempo = tempo
    }
}

/// The numbers the meters move by, in one place so every client moves the same.
public enum MeterTuning {
    public static let ambientRate = 30
    public static let driftRate = 15
    public static let briskRate = 120
    /// The spring a changed reading travels on: a little overshoot, settled in about half a second.
    public static let springPeriod = 0.55
    public static let springDamping = 0.72
    /// How long the stretch a rise added keeps flashing.
    public static let chipLife = 1.4
    /// How long a reading that moved keeps throwing extra sparks and brisk frames.
    public static let kickLife = 0.75
    /// How long one glint takes to cross the fill.
    public static let glintSweep = 1.1
    /// The spacing of the flowing light's bands, in thicknesses.
    public static let flowSpacing = 7.5
    /// The most embers a meter has in the air at once.
    public static let maxSparks = 10
    /// The longest an ember burns.
    public static let longestEmber = 1.35
    /// When, after a glint starts its sweep, a calm meter's head puffs embers, and for how long
    /// embers are born: as the glint reaches the head.
    public static let puffStart = 0.8
    public static let puffLength = 0.6
    /// How far a head moving at full speed raises its heat.
    public static let surgeHeat = 0.45
    /// A meter closer than this to its reading, and slower than ``settleSpeed``, has arrived.
    public static let settleDistance = 0.0005
    public static let settleSpeed = 0.002
}

/// What a meter is showing, as far as its motion cares.
public struct MeterReading: Sendable, Equatable {
    public var fill: Double
    public var state: UsageBarStyle.State
    public var hasTail: Bool

    public init(fill: Double, state: UsageBarStyle.State, hasTail: Bool = false) {
        self.fill = fill
        self.state = state
        self.hasTail = hasTail
    }

    /// The head's position: a wall is the whole meter, any use at all shows as a sliver, and a
    /// reading that is not a number shows as empty.
    public var head: Double {
        guard fill.isFinite else { return 0 }
        if fill >= QuotaSurface.exhaustedFloor { return 1 }
        return fill <= 0 ? 0 : min(1, max(0.02, fill))
    }
}

/// A usage meter's whole behaviour, toolkit-free, so the iPhone, the Mac and the Linux desktop draw
/// the same gauge: a reading is a destination and the head springs to it; the stretch a rise added
/// flashes and fades; light flows through the fill toward the head; a glint sweeps it now and then;
/// the head throws embers that drift back and climb, more of them the tighter the window; and a
/// spent meter breathes and crackles. Everything is read from absolute time, so a dropped frame
/// costs a frame and never the phase, and each meter's seed keeps a column of them from moving in
/// step.
public struct MeterMotion: Sendable {
    public private(set) var reading: MeterReading
    public let seed: UInt64
    private var shown: Double
    private var velocity: Double
    private var chipFrom: Double = 0
    private var chipTo: Double = 0
    private var chipStart: TimeInterval?
    private var kickStart: TimeInterval?
    private var lastTime: TimeInterval?

    /// - Parameters:
    ///   - id: what the meter stands for, so the same window keeps the same rhythm wherever it is
    ///     drawn.
    ///   - reading: what it shows.
    ///   - from: where the head starts: nil to start on the reading, 0 for a meter that charges up
    ///     as it first appears, or wherever a meter this one replaces had got to.
    public init(id: String, reading: MeterReading, from start: Double? = nil) {
        self.reading = reading
        seed = Self.seed(id)
        shown = start ?? reading.head
        velocity = 0
    }

    /// Where the head is drawn now.
    public var head: Double { shown }

    /// Takes a new reading. A rise flashes the stretch it added and kicks the head; a fall (a
    /// window that reset) sweeps a glint from the empty end. Either way the head springs there.
    public mutating func set(_ reading: MeterReading, at time: TimeInterval) {
        let target = reading.head
        let before = self.reading.head
        self.reading = reading
        guard abs(target - before) > 0.000_5 else { return }
        if target > shown + 0.002 {
            chipFrom = min(shown, before)
            chipTo = target
            chipStart = time
        }
        kickStart = time
    }

    /// The frame at `time`.
    public mutating func frame(at time: TimeInterval, liveliness: MeterLiveliness) -> MeterFrame {
        let step = min(max(time - (lastTime ?? time), 0), 0.25)
        lastTime = time
        let target = reading.head
        if liveliness == .still {
            shown = target
            velocity = 0
            chipStart = nil
            kickStart = nil
        } else {
            advanceSpring(by: step, toward: target)
        }

        let state = reading.state
        let live = liveliness == .live
        let moving = liveliness != .still
        let chip = chipAmount(at: time)
        let kick = kickAmount(at: time)
        if chip <= 0 { chipStart = nil }
        if let kickStart, time - kickStart > MeterTuning.kickLife + MeterTuning.longestEmber {
            self.kickStart = nil
        }
        let springing = !hasArrived(at: target)
        let surge = min(1, abs(velocity) * 1.6) * MeterTuning.surgeHeat
        let hasBody = shown > 0.000_5
        let glint = moving && hasBody ? glintPosition(at: time, live: live) : nil
        let sparks = live && hasBody ? sparks(at: time, state: state) : []
        let overload: Double = state == .wall && live ? 1 : 0
        let tempo = Self.tempo(
            brisk: springing || chip > 0 || kick > 0, stirring: moving && (hasBody || reading.hasTail),
            quick: glint != nil || !sparks.isEmpty || overload > 0
                || (live && Self.sparkRate(state) > 0))

        let phase = moving ? time : 0
        return MeterFrame(
            fill: shown,
            chipFrom: chipFrom,
            chipTo: chipTo,
            chip: chip,
            flowPhase: phase * Self.flowSpeed(state) * (live ? 1 : 0.6),
            flow: hasBody ? Self.flowStrength(state) * (live ? 1 : moving ? 0.5 : 0.6) : 0,
            glint: glint,
            glintStrength: glint == nil ? 0 : Self.glintStrength(state) * (live ? 1 : 0.55),
            heat: min(1, Self.heat(state) + surge),
            breath: breath(at: phase, state: state, moving: moving),
            overload: overload,
            crackle: phase,
            march: phase * (live ? 0.35 : moving ? 0.2 : 0),
            sparks: sparks,
            tempo: tempo)
    }

    /// The tempo a frame asks for: brisk while the reading moves, thirty frames while anything
    /// quick is on it (a glint, embers, the crackle, or a window hot enough to throw embers all
    /// the time), the drift while only slow light moves, and rest when nothing does.
    private static func tempo(brisk: Bool, stirring: Bool, quick: Bool) -> MeterTempo {
        if brisk { return .brisk }
        guard stirring else { return .rest }
        return quick ? .ambient : .drift
    }

    private func hasArrived(at target: Double) -> Bool {
        abs(shown - target) < MeterTuning.settleDistance
            && abs(velocity) < MeterTuning.settleSpeed
    }

    /// A damped spring, stepped in slices short enough to stay stable at any frame rate.
    private mutating func advanceSpring(by step: TimeInterval, toward target: Double) {
        guard !hasArrived(at: target) else {
            shown = target
            velocity = 0
            return
        }
        let omega = 2 * Double.pi / MeterTuning.springPeriod
        let damping = MeterTuning.springDamping
        var remaining = step
        while remaining > 0 {
            let slice = min(remaining, 1.0 / 240)
            let pull = -omega * omega * (shown - target) - 2 * damping * omega * velocity
            velocity += pull * slice
            shown += velocity * slice
            remaining -= slice
        }
        shown = min(max(shown, 0), 1.04)
        if hasArrived(at: target) {
            shown = target
            velocity = 0
        }
    }

    private func chipAmount(at time: TimeInterval) -> Double {
        guard let chipStart else { return 0 }
        let age = (time - chipStart) / MeterTuning.chipLife
        guard age >= 0, age < 1 else { return 0 }
        let fade = 1 - age
        return fade * fade
    }

    private func kickAmount(at time: TimeInterval) -> Double {
        guard let kickStart else { return 0 }
        let age = (time - kickStart) / MeterTuning.kickLife
        guard age >= 0, age < 1 else { return 0 }
        return 1 - age
    }

    /// Where the glint is along the fill: a sweep every few seconds, sooner the tighter the window,
    /// offset by the meter's seed; a reading that just moved sweeps at once.
    private func glintPosition(at time: TimeInterval, live: Bool) -> Double? {
        let sweep = MeterTuning.glintSweep
        if let kickStart, time - kickStart < sweep {
            return Self.glintSpan((time - kickStart) / sweep)
        }
        let period = Self.glintPeriod(reading.state) * (live ? 1 : 2.2)
        let offset = Self.unit(seed, 0x9e37) * period
        let into = (time + offset).truncatingRemainder(dividingBy: period)
        guard into >= 0, into < sweep else { return nil }
        return Self.glintSpan(into / sweep)
    }

    /// A sweep enters before the empty end and leaves past the head, so it never pops in or out.
    private static func glintSpan(_ progress: Double) -> Double {
        -0.2 + 1.4 * progress
    }

    private func breath(at time: TimeInterval, state: UsageBarStyle.State, moving: Bool) -> Double {
        guard moving else { return 1 }
        let wave = sin(2 * .pi * time / 2.8)
        switch state {
        case .wall: return 0.675 + 0.325 * wave
        case .critical: return 0.88 + 0.12 * sin(2 * .pi * time / 1.6)
        default: return 1
        }
    }

    /// The embers in the air at `time`. Each slot lives through cycles of its own length; whether
    /// it is lit in a cycle, where it is born and how it drifts are drawn from the meter's seed,
    /// the slot and the cycle, so the sparks never repeat in step and need no state to remember.
    /// Whether a cycle is lit is settled by the moment it is born, so an ember once lit burns out
    /// rather than vanishing when a kick fades. A hot window throws them all the time; a calm one
    /// in a puff as each glint reaches the head, and any window more after its reading moves. A
    /// spent meter throws them from anywhere along its length; any other from its head.
    private func sparks(at time: TimeInterval, state: UsageBarStyle.State) -> [MeterSpark] {
        let steady = Self.sparkRate(state)
        let puff = Self.puffRate(state)
        guard steady > 0 || puff > 0 || kickStart != nil else { return [] }
        var lit: [MeterSpark] = []
        for slot in 0..<MeterTuning.maxSparks {
            let slotSeed = seed &+ UInt64(slot) &* 0x9e37_79b9_7f4a_7c15
            let life = 0.75 + (MeterTuning.longestEmber - 0.75) * Self.unit(slotSeed, 1)
            let offset = Self.unit(slotSeed, 2) * life
            let cycleTime = (time + offset) / life
            let cycle = floor(cycleTime)
            let age = cycleTime - cycle
            let birth = cycle * life - offset
            let puffed = puff > 0 && puffs(at: birth, state: state) ? puff : 0
            let rate = steady + puffed + kickAmount(at: birth)
            let cycleSeed = slotSeed &+ UInt64(bitPattern: Int64(cycle)) &* 0xbf58_476d_1ce4_e5b9
            guard Self.unit(cycleSeed, 3) < min(1, rate) else { continue }
            let drift = 0.6 + 1.6 * Self.unit(cycleSeed, 4)
            let climb = 0.7 + 1.1 * Self.unit(cycleSeed, 5)
            let born = state == .wall ? 4 + 40 * Self.unit(cycleSeed, 6) : 0.15 * Self.unit(cycleSeed, 6)
            let side = Self.unit(cycleSeed, 7) < 0.78 ? 1.0 : -0.7
            let ease = 1 - (1 - age) * (1 - age)
            lit.append(
                MeterSpark(
                    back: born + drift * ease,
                    rise: side * (0.1 + climb * ease),
                    radius: (0.1 + 0.1 * Self.unit(cycleSeed, 8)) * (1 - 0.45 * age),
                    alpha: sin(Double.pi * age) * (0.55 + 0.4 * Self.unit(cycleSeed, 9))))
        }
        return lit
    }

    /// Whether an ember born at `time` is born in a puff: the stretch after each glint starts its
    /// sweep when the glint reaches the head.
    private func puffs(at time: TimeInterval, state: UsageBarStyle.State) -> Bool {
        let period = Self.glintPeriod(state)
        let offset = Self.unit(seed, 0x9e37) * period
        var into = (time + offset).truncatingRemainder(dividingBy: period)
        if into < 0 { into += period }
        return into >= MeterTuning.puffStart && into < MeterTuning.puffStart + MeterTuning.puffLength
    }

    private static func flowSpeed(_ state: UsageBarStyle.State) -> Double {
        switch state {
        case .calm: return 0.12
        case .building: return 0.16
        case .tight: return 0.22
        case .critical: return 0.32
        case .wall: return 0.45
        }
    }

    private static func flowStrength(_ state: UsageBarStyle.State) -> Double {
        switch state {
        case .calm: return 0.5
        case .building: return 0.58
        case .tight: return 0.68
        case .critical: return 0.8
        case .wall: return 0.9
        }
    }

    private static func glintPeriod(_ state: UsageBarStyle.State) -> Double {
        switch state {
        case .calm: return 9
        case .building: return 8
        case .tight: return 6
        case .critical: return 4.5
        case .wall: return 3.5
        }
    }

    private static func glintStrength(_ state: UsageBarStyle.State) -> Double {
        switch state {
        case .calm: return 0.38
        case .building: return 0.42
        case .tight: return 0.48
        case .critical: return 0.55
        case .wall: return 0.6
        }
    }

    private static func heat(_ state: UsageBarStyle.State) -> Double {
        switch state {
        case .calm: return 0.25
        case .building: return 0.4
        case .tight: return 0.6
        case .critical: return 0.82
        case .wall: return 1
        }
    }

    /// The share of ember slots lit all the time: only a window running hot throws them steadily.
    private static func sparkRate(_ state: UsageBarStyle.State) -> Double {
        switch state {
        case .calm, .building: return 0
        case .tight: return 0.45
        case .critical: return 0.75
        case .wall: return 0.9
        }
    }

    /// The share of ember slots lit in a puff, for a window calm enough to throw them only then.
    private static func puffRate(_ state: UsageBarStyle.State) -> Double {
        switch state {
        case .calm: return 0.65
        case .building: return 0.8
        case .tight, .critical, .wall: return 0
        }
    }

    /// A stable seed for a meter's name: FNV-1a, the same on every machine and every launch.
    static func seed(_ id: String) -> UInt64 {
        var hash: UInt64 = 0xcbf2_9ce4_8422_2325
        for byte in id.utf8 {
            hash ^= UInt64(byte)
            hash = hash &* 0x0000_0100_0000_01b3
        }
        return hash
    }

    /// A number in [0, 1) drawn from a seed and a salt, by SplitMix64.
    static func unit(_ seed: UInt64, _ salt: UInt64) -> Double {
        var mixed = seed &+ salt &* 0x9e37_79b9_7f4a_7c15
        mixed = (mixed ^ (mixed >> 30)) &* 0xbf58_476d_1ce4_e5b9
        mixed = (mixed ^ (mixed >> 27)) &* 0x94d0_49bb_1331_11eb
        mixed ^= mixed >> 31
        return Double(mixed >> 11) / Double(1 << 53)
    }
}

/// How a meter is cut into cells, like a game's health bar: ten cells on a long bar, five on a short
/// one, twenty round a ring big enough to read them, and none where the notches would be noise.
public enum MeterCells {
    public static func bar(length: Double, thickness: Double) -> Int {
        guard thickness >= 4 else { return 0 }
        if length >= 150 { return 10 }
        if length >= 64 { return 5 }
        return 0
    }

    public static func ring(diameter: Double, thickness: Double) -> Int {
        guard thickness >= 6, diameter >= 64 else { return 0 }
        return 20
    }
}

/// Where a meter's head was last seen, by what it stands for, so a meter rebuilt for the same window
/// (a card redrawn on a refresh, a row scrolled back into view) picks up from there and shows the
/// rise since, while one never seen before charges up from empty the first time it appears. In
/// memory only and bounded: the least recently seen go first.
public final class MeterMemory: @unchecked Sendable {
    public static let shared = MeterMemory()
    public static let capacity = 256

    private let lock = NSLock()
    private var heads: [String: (head: Double, touched: UInt64)] = [:]
    private var clock: UInt64 = 0

    public init() {}

    /// Where a meter for `id` starts: where the last one was, or empty for a meter never seen.
    public func start(for id: String) -> Double {
        lock.lock()
        defer { lock.unlock() }
        clock &+= 1
        guard let known = heads[id] else { return 0 }
        heads[id] = (known.head, clock)
        return known.head
    }

    public func remember(_ head: Double, for id: String) {
        lock.lock()
        defer { lock.unlock() }
        clock &+= 1
        heads[id] = (head, clock)
        guard heads.count > Self.capacity else { return }
        let overflow = heads.count - Self.capacity
        let oldest = heads.sorted { $0.value.touched < $1.value.touched }.prefix(overflow)
        for (key, _) in oldest { heads[key] = nil }
    }

    public var count: Int {
        lock.lock()
        defer { lock.unlock() }
        return heads.count
    }
}
