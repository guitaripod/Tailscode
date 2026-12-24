import Foundation

/// The keyboard over each form's fire. The gold forms light more of it the higher they climb, and from
/// the second one lightning runs out under the keys on the blow; the crimson form is a slow, deep swell
/// that reaches less far than the blaze below it, and the blue one lights the whole keyboard and leaves
/// it glittering as it goes.
struct FireboxKeys: PowerKeysDesign {
    func backlight(_ tier: PowerTier) -> PowerBacklight? {
        let gold = FaceRGB(1, 0.76, 0.16), lightning = FaceRGB(0.94, 0.98, 1), lightningGlow = FaceRGB(0.45, 0.72, 1)
        switch tier {
        case .rest:
            return nil
        case .one:
            return PowerBacklight(
                glow: gold, metal: FireboxRing.gold, strength: 0.62, reach: 0.46,
                wave: PowerBacklight.Wave(
                    run: 0.6, depth: 0.4, light: 0.75, spark: FaceRGB(1, 0.98, 0.86), sparkGlow: gold,
                    sparks: KeySpark.glitter(6, run: 0.6)))
        case .two:
            return PowerBacklight(
                glow: gold, metal: FireboxRing.gold, strength: 0.72, reach: 0.58,
                wave: PowerBacklight.Wave(
                    run: 0.56, depth: 0.38, light: 0.85, spark: lightning, sparkGlow: lightningGlow,
                    sparks: KeySpark.lightning(3, length: 0.75)))
        case .three:
            return PowerBacklight(
                glow: gold, metal: FireboxRing.gold, strength: 0.92, reach: 0.9,
                wave: PowerBacklight.Wave(
                    run: 0.52, depth: 0.42, light: 1, rings: [0, 0.1], spark: lightning, sparkGlow: lightningGlow,
                    sparks: KeySpark.lightning(5, length: 1)))
        case .four:
            return PowerBacklight(
                glow: FaceRGB(1, 0.14, 0.3), metal: FireboxRing.crimson, strength: 0.86, reach: 0.72,
                wave: PowerBacklight.Wave(
                    run: 0.74, depth: 0.55, light: 0.85, spark: FaceRGB(1, 0.92, 0.92), sparkGlow: FaceRGB(1, 0.2, 0.4)))
        case .five:
            return PowerBacklight(
                glow: FaceRGB(0.16, 0.52, 1), metal: FireboxRing.azure, strength: 1, reach: 1,
                wave: PowerBacklight.Wave(
                    run: 0.46, depth: 0.32, light: 1, rings: [0, 0.12], sparkGlow: FaceRGB(0.3, 0.7, 1),
                    sparks: KeySpark.glitter(14, run: 0.46)))
        }
    }
}
