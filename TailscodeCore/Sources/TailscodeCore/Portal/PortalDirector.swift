import Foundation

/// Turns what a client knows into what a portal does: it breathes while it waits, takes the shape of what is
/// asked for, draws the words in and springs open when a render sets out, beats with each step that is
/// painted, and breaks when the picture comes through. Every change is a movement from wherever it stood, so
/// a render that is over in a second and one that takes ten minutes are both watched rather than switched.
public struct PortalDirector: Sendable {
    /// How long after something happened it is drawn as often as the screen can.
    private static let lively = 2.4
    private static let rippleLife = 1.5
    private static let rippleMost = 4

    public private(set) var temper: PortalTemper
    private var reading = PortalReading()
    private var mood = PortalMood.of(.calling, progress: 0)
    private var progress = 0.0
    private var middleX = StudioSpring(from: 0, to: 0)
    private var middleY = StudioSpring(from: 0, to: 0)
    private var halfWidth = StudioSpring(from: 0, to: 0)
    private var halfHeight = StudioSpring(from: 0, to: 0)
    private var corner = StudioSpring(from: 0, to: 0)
    private var openness = StudioSpring(from: 0.7, to: 1, response: 0.7, damping: 0.62)
    private var isPlaced = false
    private var clock: Double?
    private var time = 0.0
    private var turn = 0.0
    private var fallen = 0.0
    private var pulse = 0.0
    private var flash = 0.0
    private var burst = 0.0
    private var inhale = 0.0
    private var ripples: [(at: ColosseumPoint, born: Double, strength: Double)] = []
    private var finger: (at: ColosseumPoint, going: ColosseumPoint)?
    /// When the last thing happened that is worth every frame the screen has.
    private var stirredAt = -Double.infinity
    private var phaseAt = -Double.infinity
    private var landedAt: Double?
    /// The picture that landed has struck already.
    private var hasBroken = false
    private var nextTemper: PortalTemper?
    private var burstsAt: Double?

    public init(seed: UInt64) { temper = PortalTemper(seed: seed) }

    /// Takes in what the client knows now.
    public mutating func read(_ next: PortalReading, at now: Double) {
        let last = reading
        reading = next
        if next.phase != last.phase { phaseAt = now }
        if next.phase != last.phase || next.frame != last.frame || next.others != last.others { stirredAt = now }
        if next.phase.isWorking, next.seed != last.seed || !last.phase.isWorking {
            summon(at: now)
        } else if next.phase == .painting, next.step > last.step, last.phase.isWorking {
            pulse = min(1, pulse * 0.4 + 0.75)
        }
        if next.phase != .holding { landedAt = nil }
        aim(at: now)
    }

    private mutating func summon(at now: Double) {
        let next = PortalTemper(seed: reading.seed, after: temper)
        guard !reading.isStill else {
            temper = next
            return
        }
        nextTemper = next
        burstsAt = now + PortalSummons.burst
        openness.target = 0.36
        progress = 0
    }

    /// The finished picture is here: it is drawn together, and then broken through.
    public mutating func land(at now: Double) {
        guard !reading.isStill else { return }
        landedAt = now
        hasBroken = false
        stirredAt = now
    }

    /// Whether a picture is on its way through now.
    public func isLanding(at now: Double) -> Bool { landedAt.map { now - $0 < PortalLanding.done } ?? false }

    /// Lets the picture stand there at once, for somebody who will not wait for the show.
    public mutating func hasten() {
        guard let landed = landedAt else { return }
        landedAt = min(landed, (clock ?? landed) - PortalLanding.done)
    }

    /// Something struck it: a finger, or the thing it is about.
    public mutating func strike(_ point: ColosseumPoint, strength: Double = 0.6, at now: Double) {
        guard !reading.isStill else { return }
        if ripples.count >= Self.rippleMost { ripples.removeFirst() }
        ripples.append((point, now, strength))
        stirredAt = now
    }

    /// A finger goes through it, or has left it.
    public mutating func touch(_ point: ColosseumPoint?, going: ColosseumPoint = ColosseumPoint(x: 0, y: 0), at now: Double) {
        guard !reading.isStill, let point else { return finger = nil }
        finger = (point, going)
        stirredAt = now
    }

    /// How often it is worth drawing now.
    public func pace(at now: Double) -> ColosseumPace {
        guard !reading.isStill else { return .still }
        if reading.phase.isWorking || burstsAt.map({ now - $0 < Self.lively }) ?? false || finger != nil || isLanding(at: now) || now - stirredAt < Self.lively {
            return .full
        }
        switch reading.phase {
        case .calling, .framed, .summoning, .painting, .ripening: return .steady
        case .holding: return now - phaseAt < 5 ? .steady : .still
        case .spent, .closed: return now - phaseAt < 6 ? .steady : .still
        }
    }

    /// Whether the opening is a circle by itself rather than the picture's own rectangle.
    private var isRound: Bool {
        switch reading.phase {
        case .calling, .summoning, .spent, .closed: return true
        case .framed, .painting, .ripening, .holding: return false
        }
    }

    /// How much of the smaller side of its room a circle takes, leaving its light somewhere to go.
    private static let share = 0.39

    /// How far a circle in `room` reaches from its middle.
    public static func radius(in room: ColosseumRect) -> Double { min(room.width, room.height) * share }

    private mutating func aim(at now: Double) {
        guard !reading.room.isEmpty || !reading.frame.isEmpty else { return }
        let isRound = isRound || reading.frame.isEmpty
        let place = isRound ? reading.room : reading.frame
        let radius = Self.radius(in: place)
        let half = isRound ? (radius, radius) : (place.width / 2, place.height / 2)
        let goals = [
            place.midX, place.midY, half.0, half.1, isRound ? radius : min(reading.corner, min(half.0, half.1)),
        ]
        guard isPlaced, !reading.isStill else {
            isPlaced = true
            middleX = StudioSpring(from: goals[0], to: goals[0])
            middleY = StudioSpring(from: goals[1], to: goals[1])
            halfWidth = StudioSpring(from: goals[2], to: goals[2])
            halfHeight = StudioSpring(from: goals[3], to: goals[3])
            corner = StudioSpring(from: goals[4], to: goals[4])
            return
        }
        middleX.target = goals[0]
        middleY.target = goals[1]
        halfWidth.target = goals[2]
        halfHeight.target = goals[3]
        corner.target = goals[4]
    }

    /// The portal at `now`, on the same clock as everything it was told.
    public mutating func frame(at now: Double) -> PortalFrame {
        let step = min(max(now - (clock ?? now), 0), 0.1)
        clock = max(now, clock ?? now)
        guard !reading.isStill else { return stillFrame() }
        time += step
        let landing = landedAt.map { now - $0 }
        settle(by: step, landing: landing)
        open(at: now, landing: landing)
        ripples.removeAll { now - $0.born > Self.rippleLife }
        return compose(step: step, now: now, landing: landing)
    }

    /// The moments that happen once: the opening springing open, and a picture breaking through.
    private mutating func open(at now: Double, landing: Double?) {
        if let at = burstsAt, now >= at {
            burstsAt = nil
            if let nextTemper { temper = nextTemper }
            nextTemper = nil
            openness.target = 1
            openness = StudioSpring(from: openness.value, to: 1, velocity: 7, response: 0.6, damping: 0.5)
            flash = max(flash, 0.7)
            burst = max(burst, 0.55)
            strike(ColosseumPoint(x: middleX.value, y: middleY.value), strength: 0.9, at: now)
        }
        if let landing, landing >= PortalLanding.impact, !hasBroken {
            hasBroken = true
            guard landing < PortalLanding.done else { return }
            flash = 1
            burst = 1
            strike(ColosseumPoint(x: middleX.value, y: middleY.value), strength: 1.4, at: now)
        }
    }

    private mutating func settle(by step: Double, landing: Double?) {
        let gathers = landing.map { $0 < PortalLanding.impact } ?? false
        let goal = gathers ? PortalMood.of(.ripening, progress: 1) : PortalMood.of(reading.phase, progress: reading.progress)
        let hold = landing.map { $0 < PortalLanding.revealed } ?? false
        mood.approach(goal, by: 1 - exp(-step / (hold && !gathers ? 0.5 : 0.28)))
        let goalProgress = reading.phase == .holding || reading.phase == .ripening ? 1 : reading.progress
        progress += (goalProgress - progress) * (1 - exp(-step / 0.16))
        if !gathers {
            middleX.advance(by: step)
            middleY.advance(by: step)
            halfWidth.advance(by: step)
            halfHeight.advance(by: step)
            corner.advance(by: step)
        }
        openness.advance(by: step)
        inhale += ((gathers || burstsAt != nil ? 1 : 0) - inhale) * (1 - exp(-step / (gathers || burstsAt != nil ? 0.05 : 0.12)))
        turn += (mood.spin + pulse * 0.12) * temper.spin * step
        fallen += (mood.fall + pulse * 0.5) * step
        pulse *= exp(-step * 4.2)
        flash *= exp(-step * 3.6)
        burst *= exp(-step * 7)
    }

    /// A breath that draws in quicker than it lets go, as a sleeper's does.
    static func breath(_ time: Double) -> Double {
        let beat = (time / 5.4).truncatingRemainder(dividingBy: 1)
        return beat < 0.42 ? sin(beat / 0.42 * .pi - .pi / 2) : sin((1 - (beat - 0.42) / 0.58) * .pi - .pi / 2)
    }

    private func compose(step: Double, now: Double, landing: Double?) -> PortalFrame {
        var frame = PortalFrame()
        frame.time = time
        frame.step = step
        frame.width = reading.width
        frame.height = reading.height
        var scale = max(openness.value, 0.02) * (1 + 0.035 * mood.breath * Self.breath(time) + 0.012 * pulse)
        if let landing, landing < PortalLanding.impact {
            let share = landing / PortalLanding.impact
            scale *= 1 - 0.05 * share * share
        }
        if reading.phase == .holding, landing.map({ $0 >= PortalLanding.revealed }) ?? true { scale = 1 }
        let half = (max(halfWidth.value, 0) * scale, max(halfHeight.value, 0) * scale)
        frame.box = ColosseumRect(
            x: middleX.value - half.0, y: middleY.value - half.1, width: half.0 * 2, height: half.1 * 2)
        frame.corner = min(max(corner.value, 0) * scale, min(half.0, half.1))
        frame.well = reading.well
        frame.temper = temper
        frame.turn = turn
        frame.fallen = fallen
        frame.stir = mood.stir * temper.spin
        frame.draw = mood.draw
        frame.glow = mood.glow
        frame.hush = mood.hush
        frame.melt = mood.melt
        frame.sketch = mood.sketch
        frame.arc = mood.arc
        frame.progress = progress
        frame.stream = mood.stream
        frame.orbit = mood.orbit
        frame.drift = mood.drift
        frame.ember = mood.ember
        frame.backdrop = mood.backdrop
        frame.depth = mood.depth
        frame.pulse = pulse
        frame.flash = flash
        frame.burst = burst
        frame.inhale = inhale
        frame.reveal = revealed(landing)
        frame.beads = reading.phase == .summoning || reading.phase == .painting ? min(max(reading.others, 0), 7) : 0
        frame.ripples = ripples.map {
            PortalRipple(x: $0.at.x, y: $0.at.y, age: now - $0.born, strength: $0.strength)
        }
        frame.finger = finger
        return frame
    }

    /// How much of the picture has come through: nothing until it breaks through, fast at first and then the
    /// last corners at leisure.
    private func revealed(_ landing: Double?) -> Double {
        guard let landing else { return reading.phase == .holding ? 1 : 0 }
        let share = (landing - PortalLanding.impact) / (PortalLanding.revealed - PortalLanding.impact)
        guard share > 0 else { return 0 }
        guard share < 1 else { return 1 }
        return 1 - pow(1 - share, 2.2)
    }

    /// The state it is in, shown and not acted out.
    private mutating func stillFrame() -> PortalFrame {
        mood = PortalMood.of(reading.phase, progress: reading.progress)
        mood.breath = 0
        mood.melt = 0
        progress = reading.phase == .holding || reading.phase == .ripening ? 1 : reading.progress
        openness = StudioSpring(from: 1, to: 1, response: 0.55, damping: 0.62)
        pulse = 0
        flash = 0
        burst = 0
        inhale = 0
        ripples = []
        finger = nil
        burstsAt = nil
        nextTemper = nil
        landedAt = nil
        time = temper.place
        return compose(step: 0, now: clock ?? 0, landing: nil)
    }
}
