import Foundation

/// The metal round the prompt box in each form's colours: gold for the first three, with lightning
/// crackling along it at the second and third, then the last two forms' own.
struct FireboxRing: PowerRingDesign {
    func ring(_ tier: PowerTier) -> PowerRing? {
        let spark = FaceRGB(1, 0.98, 0.86), sparkGlow = FaceRGB(1, 0.76, 0.16)
        let lightning = FaceRGB(0.94, 0.98, 1), lightningGlow = FaceRGB(0.45, 0.72, 1)
        switch tier {
        case .rest:
            return nil
        case .one:
            return PowerRing(
                metal: FireboxRing.gold, strength: 0.55, turn: 9, breath: 2.3, floor: 0.6, bolt: spark, boltGlow: sparkGlow,
                burst: RingMark.burst(8))
        case .two:
            return PowerRing(
                metal: FireboxRing.gold, strength: 0.65, turn: 7, breath: 1.9, floor: 0.6, bolt: lightning,
                boltGlow: lightningGlow, crackling: RingMark.crackling(rate: 1.3, over: 5.3), burst: RingMark.burst(11))
        case .three:
            return PowerRing(
                metal: FireboxRing.gold, strength: 0.75, turn: 5.5, breath: 1.5, floor: 0.55, bolt: lightning,
                boltGlow: lightningGlow, crackling: RingMark.crackling(rate: 2.6, over: 5.3, leap: 1.3),
                burst: RingMark.burst(14))
        case .four:
            return PowerRing(
                metal: FireboxRing.crimson, strength: 0.6, turn: 11, breath: 3.1, floor: 0.62, bolt: FaceRGB(1, 0.92, 0.92),
                boltGlow: FaceRGB(1, 0.2, 0.4), burst: RingMark.burst(12))
        case .five:
            return PowerRing(
                metal: FireboxRing.azure, strength: 0.85, turn: Ultracode.auraTurnSeconds,
                breath: Ultracode.auraBreathSeconds, floor: Ultracode.auraBreathFloor, bolt: FaceRGB(1, 1, 1),
                boltGlow: FaceRGB(0.3, 0.7, 1), burst: RingMark.burst(16))
        }
    }

    static let gold = [
        FaceRGB(0.72, 0.45, 0.02), FaceRGB(1, 0.86, 0.3), FaceRGB(1, 0.98, 0.78), FaceRGB(0.95, 0.68, 0.06),
        FaceRGB(0.62, 0.38, 0.02), FaceRGB(1, 0.9, 0.45), FaceRGB(0.72, 0.45, 0.02),
    ]

    static let crimson = [
        FaceRGB(0.55, 0.02, 0.16), FaceRGB(1, 0.55, 0.62), FaceRGB(0.78, 0.05, 0.26), FaceRGB(1, 0.86, 0.6),
        FaceRGB(0.6, 0.03, 0.2), FaceRGB(1, 0.4, 0.5), FaceRGB(0.55, 0.02, 0.16),
    ]

    static let azure = [
        FaceRGB(0.02, 0.22, 0.62), FaceRGB(0.7, 0.92, 1), FaceRGB(0.05, 0.42, 0.95), FaceRGB(1, 1, 1),
        FaceRGB(0.03, 0.3, 0.78), FaceRGB(0.45, 0.82, 1), FaceRGB(0.02, 0.22, 0.62),
    ]
}
