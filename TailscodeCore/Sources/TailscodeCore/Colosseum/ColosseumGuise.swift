import CodingAgentKit
import Foundation

/// What a fighter looks like and why: its colour is the maker's of the model it thinks with, its
/// weapon as heavy as that model is among its maker's, and the fire round it and the studs lit on
/// its banner are the effort it runs at.
struct ColosseumGuise: Sendable, Equatable {
    typealias Light = SIMD3<Float>

    /// The maker's colour as light, for what is lit.
    var hue: Light
    /// The same colour as a screen shows it, for what is light itself.
    var glow: Light
    /// How heavy its weapon is, `0...3`.
    var heft: Float
    /// How many of the banner's five studs are lit; negative when the effort cannot be counted.
    var studs: Float
    /// Whether it runs at ultracode, whose banner is every colour.
    var power: Bool
    /// What its banner is dyed with: the maker's mark, or the character the person chose in its place.
    var mark: BrandMark?
    var crest: AgentCrest?
    var tier: PowerTier

    init(_ tile: WallTile, palette: WallPalette) {
        let emblem = WallEmblem.worn(for: tile.chip)
        crest = tile.crest
        tier = tile.crest?.tier ?? .rest
        mark = tile.crest?.dress.hero ?? emblem?.mark ?? tile.crest?.hero
        let own = emblem?.hue ?? (tile.crest?.maker ?? tile.crest?.agent)?.hex(onCanvas: "#101418", isDark: true).map(WallInk.init(hex:)) ?? palette.working
        let ink = Self.lively(own)
        glow = Light(Float(ink.red), Float(ink.green), Float(ink.blue))
        hue = ColosseumLook.linear(ink)
        heft = Float(emblem?.rank ?? 1)
        studs = emblem?.litPips.map(Float.init) ?? -1
        power = emblem?.power ?? false
    }

    /// A colour no darker than fire can be: a maker whose own ink is near black is lifted until its
    /// blows can be seen.
    private static func lively(_ ink: WallInk) -> WallInk {
        let most = max(ink.red, ink.green, ink.blue)
        guard most < 0.72 else { return ink }
        guard most > 0.2 else { return ink.lifted(0.6) }
        let gain = 0.72 / most
        return WallInk(red: ink.red * gain, green: ink.green * gain, blue: ink.blue * gain)
    }

    struct Aura: Sendable, Equatable {
        var outer: Light
        var core: Light
        var alpha: Float
        var spiked: Float
        var speed: Float
        var reach: Float
        var bolts: Double
    }

    /// The fire its effort gives off; nil for a model asked only to answer.
    var aura: Aura? {
        guard let fire = Power.current.fire(tier) else { return nil }
        func light(_ color: FaceRGB) -> Light { Light(Float(color.red), Float(color.green), Float(color.blue)) }
        return Aura(
            outer: light(fire.outer), core: light(fire.core), alpha: Float(fire.alpha), spiked: fire.isSpiked ? 1 : 0,
            speed: Float(fire.speed), reach: Float(fire.reach), bolts: fire.bolts)
    }
}
