import Foundation

/// Each transformation told the way it goes on screen: a charge of about a second the agent's face
/// swells and shakes through, the blow it bursts apart and back out of, and a long blaze after it
/// while the new form settles in. The first lands as a burst of gold sparks, the second the same
/// blow with lightning crackling off it, the third after a long gathering while the ground shakes,
/// the fourth form as crimson light slamming round to the top of the world in a quarter of a second,
/// and the blue one the sharpest of all, light racing all the way round and glittering as it goes.
/// Every form from the third up lands as a blow the whole window takes.
struct FireboxMoment: PowerMomentDesign {
    /// How long before the blow the character is crushed in on itself, which the show draws and the
    /// voice draws its breath through.
    static let crush = 0.12

    func moment(_ tier: PowerTier) -> PowerMoment? {
        switch tier {
        case .rest:
            return nil
        case .one:
            return PowerMoment(tier: tier, impact: 0.85, duration: 2.2)
        case .two:
            return PowerMoment(tier: tier, impact: 0.9, duration: 2.3)
        case .three:
            return PowerMoment(
                tier: tier, impact: 1.1, duration: 2.5,
                quake: PowerMoment.Quake(amplitude: 2.5, duration: 1.1, shakes: 18),
                jolt: PowerMoment.Jolt(amplitude: 2, duration: 0.18, shakes: 2.5))
        case .four:
            return PowerMoment(
                tier: tier, impact: 0.95, duration: 2.4,
                edge: PowerMoment.EdgeRun(
                    run: 0.24, reach: 0.5, tail: 0.26, metal: FireboxRing.crimson, hot: FaceRGB(1, 0.94, 0.9),
                    glow: FaceRGB(0.95, 0.1, 0.35), ring: 0.4, glitters: false, line: 3, glowLine: 12),
                jolt: PowerMoment.Jolt(amplitude: 3, duration: 0.2, shakes: 2.5))
        case .five:
            return PowerMoment(
                tier: tier, impact: 1.0, duration: 2.5,
                edge: PowerMoment.EdgeRun(
                    run: 0.3, reach: 1, tail: 0.22, metal: FireboxRing.azure, hot: FaceRGB(1, 1, 1),
                    glow: FaceRGB(0.2, 0.6, 1), ring: 0.35, glitters: true, line: 3, glowLine: 12),
                jolt: PowerMoment.Jolt(amplitude: 3.5, duration: 0.18, shakes: 3))
        }
    }
}
