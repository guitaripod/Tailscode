import Foundation

/// What an area wears: a style, and how strongly it shows there. Everything a face draws of its power
/// goes through one, so a face that keeps what it has drawn keeps it for as long as its wear is the
/// same.
public struct PowerWear: Sendable, Hashable {
    public let style: PowerStyle
    /// How strongly it shows, 1 as drawn and none at all when the area is off.
    public let strength: Double

    public var isOn: Bool { strength > 0 }

    /// The wear in a word, for a cache whose keys are text.
    public var stamp: String { isOn ? "\(style.id.rawValue)@\(strength)" : "bare" }

    /// How far flames may reach whatever a person asks, in a face's units: past it they would leave
    /// the room every client gives them.
    static let flames = 12.5

    /// How much further or nearer than drawn `tier`'s light reaches here.
    func reach(_ tier: PowerTier) -> Double {
        guard strength != 1 else { return 1 }
        let own = style.aura.light(tier).reach
        return min(PowerStrength.reach(strength), max(1, PowerWear.flames / max(own, 1e-6)))
    }

    /// The light round a face at one instant.
    func aura(_ now: PowerAuraInstant) -> FaceAura { style.aura.aura(now).turned(to: strength) }

    /// The instant of a transformation `evolution` is in at `time`, lit as this wear lights the tier
    /// it climbs to.
    func instant(_ evolution: FaceEvolution, at time: Double) -> PowerShowInstant {
        let light = style.aura.light(evolution.to), reach = reach(evolution.to)
        return evolution.instant(
            at: time, light: PowerLight(glow: light.glow, edge: light.edge, spark: light.spark, reach: light.reach * reach))
    }

    func hero(_ now: PowerShowInstant, x: Double) -> FaceAffine { style.show.hero(now, x: x).turned(to: strength) }

    func flash(_ now: PowerShowInstant, dark: Bool, dimmed: Bool = FaceFlashes.dimmed) -> FaceFlash? {
        guard var flash = style.show.flash(now, dark: dark, dimmed: dimmed) else { return nil }
        if strength != 1 { flash.alpha = PowerStrength.light(flash.alpha, strength) }
        return flash
    }

    func burst(_ now: PowerShowInstant, body: AuraBody, seed: UInt64, dark: Bool) -> FaceAura {
        style.show.burst(now, body: body, seed: seed, dark: dark).turned(to: strength)
    }
}
