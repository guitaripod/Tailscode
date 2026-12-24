import Foundation

/// The flames of each form. The gold forms grow by the multipliers the guidebooks give them (fifty,
/// a hundred, four hundred), spiked and jumping from drawing to drawing, and the last two forms are told
/// by the quality of their flame, soft and slow, and not by its size.
struct FireboxAura: PowerAuraDesign {
    func aura(_ now: PowerAuraInstant) -> FaceAura {
        let kindled =
            now.tier == .rest ? FaceScene.smooth((now.charge - 0.5) / 0.25) : FaceScene.smooth(now.charge / 0.15)
        return AuraFlames.make(FireboxAura.look(now.tier), now, kindled: kindled)
    }

    func light(_ tier: PowerTier) -> PowerLight {
        let look = FireboxAura.look(tier)
        return PowerLight(glow: look.glow, edge: look.edge, spark: look.spark, reach: look.reach)
    }

    func fire(_ tier: PowerTier) -> PowerFire? {
        guard tier != .rest else { return nil }
        let look = FireboxAura.look(tier)
        return PowerFire(
            outer: look.layers[0].dark, core: look.layers[2].dark, alpha: 0.62 + look.glowAlpha * 0.5,
            isSpiked: look.spiked, speed: look.rise / 3.2, reach: look.reach / 11, bolts: look.bolts)
    }

    static func look(_ tier: PowerTier) -> FlameLook {
        switch tier {
        case .rest: return plain
        case .one: return gold
        case .two: return charged
        case .three: return towering
        case .four: return crimson
        case .five: return azure
        }
    }

    /// The reach of a gold form whose power is `multiplier` times the untransformed: the flames
    /// grow with the power's order of magnitude, so four hundred times reads as the towering blaze
    /// without filling the screen.
    private static func goldReach(_ multiplier: Double) -> Double { 11 * log(multiplier) / log(400) }

    private static func goldLayers(_ more: Double) -> [FlameLook.Layer] {
        [
            FlameLook.Layer(scale: 1, dark: FaceRGB(1, 0.8, 0.16), light: FaceRGB(1, 0.62, 0), alpha: (0.48 + more, 0.23 + more)),
            FlameLook.Layer(scale: 0.62, dark: FaceRGB(1, 0.87, 0.3), light: FaceRGB(1, 0.78, 0.12), alpha: (0.3 + more, 0.18 + more)),
            FlameLook.Layer(scale: 0.24, dark: FaceRGB(1, 0.97, 0.72), light: FaceRGB(1, 0.93, 0.55), alpha: (0.22 + more, 0.39 + more)),
        ]
    }

    private static let goldEdge = FaceTint(FaceRGB(1, 0.95, 0.62), FaceRGB(0.86, 0.46, 0))

    private static let plain = FlameLook(
        reach: 5, tongues: 4, spiked: true, rise: 2.2, jitter: 0.3, lean: 1.1,
        layers: [
            FlameLook.Layer(scale: 1, dark: FaceRGB(0.8, 0.9, 1), light: FaceRGB(0.42, 0.58, 0.85), alpha: (0.06, 0.115)),
            FlameLook.Layer(scale: 0.6, dark: FaceRGB(0.92, 0.96, 1), light: FaceRGB(0.6, 0.73, 0.94), alpha: (0.05, 0.09)),
            FlameLook.Layer(scale: 0.3, dark: .white, light: FaceRGB(0.82, 0.9, 1), alpha: (0.08, 0.16)),
        ],
        glow: FaceRGB(0.8, 0.9, 1), glowAlpha: 0.12, edge: FaceTint(FaceRGB(0.92, 0.96, 1), FaceRGB(0.4, 0.55, 0.82)),
        bolts: 0, boltsAtOnce: 0, motes: .none, streaks: 3, drains: false)

    private static let gold = FlameLook(
        reach: goldReach(50), tongues: 6, spiked: true, rise: 2.6, jitter: 0.32, lean: 1.0,
        layers: goldLayers(0), glow: FaceRGB(1, 0.8, 0.25), glowAlpha: 0.34, edge: goldEdge, bolts: 0,
        boltsAtOnce: 0, motes: .none, streaks: 5, drains: false)

    private static let charged = FlameLook(
        reach: goldReach(100), tongues: 7, spiked: true, rise: 3.1, jitter: 0.4, lean: 1.05,
        layers: goldLayers(0.03), glow: FaceRGB(1, 0.82, 0.28), glowAlpha: 0.38, edge: goldEdge, bolts: 2.4,
        boltsAtOnce: 1, motes: .none, streaks: 6, drains: false)

    private static let towering = FlameLook(
        reach: goldReach(400), tongues: 9, spiked: true, rise: 3.7, jitter: 0.48, lean: 1.1,
        layers: goldLayers(0.06), glow: FaceRGB(1, 0.8, 0.25), glowAlpha: 0.44, edge: goldEdge, bolts: 5,
        boltsAtOnce: 2, motes: .none, streaks: 8, drains: true)

    private static let crimson = FlameLook(
        reach: 8, tongues: 5, spiked: false, rise: 1.25, jitter: 0.18, lean: 1.5,
        layers: [
            FlameLook.Layer(scale: 1, dark: FaceRGB(0.86, 0.06, 0.36), light: FaceRGB(0.82, 0.02, 0.3), alpha: (0.42, 0.28)),
            FlameLook.Layer(scale: 0.64, dark: FaceRGB(1, 0.28, 0.5), light: FaceRGB(0.96, 0.22, 0.45), alpha: (0.3, 0.21)),
            FlameLook.Layer(scale: 0.26, dark: FaceRGB(1, 0.72, 0.8), light: FaceRGB(1, 0.62, 0.72), alpha: (0.22, 0.32)),
        ],
        glow: FaceRGB(1, 0.3, 0.2), glowAlpha: 0.3, edge: FaceTint(FaceRGB(1, 0.58, 0.48), FaceRGB(0.72, 0.02, 0.1)),
        bolts: 0, boltsAtOnce: 0, motes: .embers, streaks: 0, drains: false)

    private static let azure = FlameLook(
        reach: 9.4, tongues: 6, spiked: false, rise: 1.55, jitter: 0.22, lean: 1.45,
        layers: [
            FlameLook.Layer(scale: 1, dark: FaceRGB(0.1, 0.52, 1), light: FaceRGB(0, 0.4, 0.95), alpha: (0.42, 0.3)),
            FlameLook.Layer(scale: 0.64, dark: FaceRGB(0.35, 0.82, 1), light: FaceRGB(0.1, 0.62, 1), alpha: (0.3, 0.23)),
            FlameLook.Layer(scale: 0.26, dark: FaceRGB(0.88, 0.98, 1), light: FaceRGB(0.55, 0.88, 1), alpha: (0.45, 0.44)),
        ],
        glow: FaceRGB(0.2, 0.6, 1), glowAlpha: 0.34, edge: FaceTint(FaceRGB(0.62, 0.92, 1), FaceRGB(0, 0.3, 0.8)),
        bolts: 0, boltsAtOnce: 0, motes: .glitter, streaks: 2, drains: false)
}
