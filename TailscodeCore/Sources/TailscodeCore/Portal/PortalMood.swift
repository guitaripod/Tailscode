import Foundation

/// Everything about a portal that has a strength, so one state can turn into the next all at once.
struct PortalMood: Sendable, Equatable {
    /// How fast it turns, in turns of light a second, and how fast what is inside falls away.
    var spin = 0.0
    var fall = 0.0
    /// How hard the air around it is driven round and drawn in.
    var stir = 0.0
    var draw = 0.0
    var glow = 0.0
    /// How quiet its middle is kept, for words to be read there.
    var hush = 0.0
    /// How far the sketch is dissolved in it, and how much of the sketch there is.
    var melt = 0.0
    var sketch = 0.0
    /// How plainly the edge counts the steps.
    var arc = 0.0
    /// Words falling in from the box, sparks going round, and dust that only drifts.
    var stream = 0.0
    var orbit = 0.0
    var drift = 0.0
    var ember = 0.0
    /// How much of the held picture's own colours fill the room.
    var backdrop = 0.0
    var breath = 0.0
    /// How open its inside is: the depth that is seen in it.
    var depth = 0.0

    /// Goes `share` of the way to `other`.
    mutating func approach(_ other: PortalMood, by share: Double) {
        func near(_ value: inout Double, _ goal: Double) { value += (goal - value) * share }
        near(&spin, other.spin)
        near(&fall, other.fall)
        near(&stir, other.stir)
        near(&draw, other.draw)
        near(&glow, other.glow)
        near(&hush, other.hush)
        near(&melt, other.melt)
        near(&sketch, other.sketch)
        near(&arc, other.arc)
        near(&stream, other.stream)
        near(&orbit, other.orbit)
        near(&drift, other.drift)
        near(&ember, other.ember)
        near(&backdrop, other.backdrop)
        near(&breath, other.breath)
        near(&depth, other.depth)
    }

    static func of(_ phase: PortalReading.Phase, progress: Double) -> PortalMood {
        let done = min(max(progress, 0), 1)
        switch phase {
        case .calling:
            return PortalMood(
                spin: 0.05, fall: 0.1, stir: 70, draw: 6, glow: 0.62, hush: 1, drift: 1, backdrop: 0.6, breath: 1,
                depth: 1)
        case .framed:
            return PortalMood(
                spin: 0.06, fall: 0.14, stir: 80, draw: 10, glow: 0.72, hush: 0.9, drift: 0.8, backdrop: 0.5,
                breath: 0.45, depth: 0.85)
        case .summoning:
            return PortalMood(
                spin: 0.16 + 0.26 * done, fall: 0.45 + 0.75 * done, stir: 190 + 120 * done, draw: 90 + 60 * done,
                glow: 0.95 + 0.35 * done, hush: 0.8, stream: 1, orbit: 0.35, backdrop: 0.35, breath: 0.7, depth: 1)
        case .painting:
            let left = pow(1 - done, 1.4)
            return PortalMood(
                spin: 0.05 + 0.26 * left, fall: 0.12 + 0.5 * left, stir: 90 + 150 * left, draw: 14 + 50 * left,
                glow: 0.9 + 0.2 * done, melt: left, sketch: 1, arc: 1, stream: 0.25 * left, orbit: 1, backdrop: 0.3,
                breath: 0.25, depth: 1)
        case .ripening:
            return PortalMood(
                spin: 0.3, fall: 0.1, stir: 210, draw: 46, glow: 1.25, sketch: 1, arc: 1, orbit: 1, backdrop: 0.3,
                breath: 0.5, depth: 1)
        case .holding:
            return PortalMood(stir: 10, backdrop: 1)
        case .spent:
            return PortalMood(spin: 0.01, fall: 0.02, stir: 16, glow: 0.45, hush: 1, ember: 1, backdrop: 0.25, depth: 0.7)
        case .closed:
            return PortalMood(stir: 8, glow: 0.16, hush: 1, drift: 0.3, backdrop: 0.4, depth: 0.35)
        }
    }
}
