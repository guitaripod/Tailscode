import Foundation

/// What a picked form does to the box. Climbing, streaks of the new form's metal leave the middle of
/// the box's bottom edge both ways and slam together at the top. Flare and Blaze crack under the finger
/// the instant they are picked and the streaks race out of the blow; Inferno gathers for half a
/// second, the ground shaking, and then lands; the last two forms race round the window's edge as they
/// race round the box, the last lapping both and coming home glittering. From Inferno up the whole
/// window takes the blow. Falling, the old form's light leaves the top and drains down both sides
/// into the bottom while the box lets its breath out. A step that keeps the form nudges the box.
struct FireboxPick: PowerPickDesign {
    func shift(_ pick: PowerPick) -> PowerShift? {
        if pick.to > pick.from { return climb(pick) }
        if pick.to < pick.from { return fall(pick) }
        guard pick.moved else { return nil }
        return PowerShift(
            way: .across, tier: pick.to, run: nil, origin: 0,
            swell: PowerShift.Swell(peak: pick.to == .rest ? 1.008 : 1.012, duration: 0.24), swellAt: 0, bursts: false)
    }

    private func climb(_ pick: PowerPick) -> PowerShift? {
        guard let ring = pick.ring(pick.to) else { return nil }
        let landing = pick.moment?.edge
        let strikesAtOnce = pick.to < .three
        let laps = pick.to == .five
        let seconds = landing?.run ?? (strikesAtOnce ? 0.3 : 0.55)
        let run = PowerMoment.EdgeRun(
            run: seconds, reach: laps ? 1 : 0.5, tail: 0.3, metal: ring.metal,
            hot: landing?.hot ?? ring.bolt, glow: landing?.glow ?? ring.boltGlow, ring: 0.3,
            glitters: laps, line: 2.5, glowLine: 9)
        return PowerShift(
            way: .up, tier: pick.to, run: run, origin: 0,
            swell: PowerShift.Swell(peak: 1.016 + 0.005 * Double(pick.to.rawValue), duration: 0.38),
            swellAt: strikesAtOnce ? 0 : seconds,
            quake: pick.moment?.quake.map {
                PowerMoment.Quake(amplitude: $0.amplitude, duration: seconds, shakes: 9)
            },
            bursts: true, edge: landing, jolt: pick.moment?.jolt, strikes: true)
    }

    private func fall(_ pick: PowerPick) -> PowerShift {
        let run = pick.ring(pick.from).map { ring in
            PowerMoment.EdgeRun(
                run: 0.4, reach: 0.5, tail: 0.42, metal: ring.metal, hot: ring.bolt, glow: ring.boltGlow, ring: 0,
                glitters: false, line: 2, glowLine: 7)
        }
        return PowerShift(
            way: .down, tier: pick.to, run: run, origin: 0.5, swell: PowerShift.Swell(peak: 0.988, duration: 0.36),
            swellAt: 0, bursts: false, strikes: true)
    }
}
