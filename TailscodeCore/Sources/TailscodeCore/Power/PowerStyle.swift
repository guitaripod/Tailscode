import Foundation

/// One whole design of power: what its tiers are called and what each of them looks, sounds and
/// feels like. A style is nine modules, each answering one question about a tier in values the
/// clients already know how to draw, play and tap (`FaceAura`, `PowerRing`, `PowerMoment`,
/// `PowerShift`, `PowerBacklight`, `PowerClip`, `HapticBeat`), so no client ever names one, and each
/// module can be swapped for another's: a person may wear one style's fire and another's sound. The
/// modules speak to each other only through those same values. A sound is made from the moment it has
/// to land with and a pick from the ring it runs round, whoever designed them.
///
/// To add a style, write its modules in a folder of its own under `Styles` and list it in
/// `PowerStyle.all`. Every rule a design has to keep (`PowerStyleTests`) is then asked of it, and
/// every client offers it.
public struct PowerStyle: Sendable, Identifiable {
    public struct ID: RawRepresentable, Sendable, Hashable, Codable {
        public let rawValue: String
        public init(rawValue: String) { self.rawValue = rawValue }
    }

    public let id: ID
    let words: any PowerWordsDesign
    let aura: any PowerAuraDesign
    let ring: any PowerRingDesign
    let pick: any PowerPickDesign
    let keys: any PowerKeysDesign
    let moment: any PowerMomentDesign
    let show: any PowerShowDesign
    let voice: any PowerVoiceDesign
    let touch: any PowerTouchDesign

    /// What the style goes by in Settings, and what it is in a few words.
    public var name: String { words.name }
    public var detail: String { words.detail }

    /// What `tier` is called, or nil at rest, which has no name.
    public func title(_ tier: PowerTier) -> String? { words.title(tier) }

    /// How the names of its tiers are lettered where one is called out.
    public var lettering: PowerLettering { words.lettering }

    /// What `tier` sounds like, in a few words.
    public func sound(_ tier: PowerTier) -> String { words.sound(tier) }

    /// The light `tier` is known by, for a mark that stands for it in a control: its glow on a dark
    /// canvas, and a shade that reads as ink on a light one.
    public func tint(_ tier: PowerTier, dark: Bool) -> FaceRGB {
        let light = aura.light(tier)
        return dark ? light.glow : light.edge.light
    }
}

extension PowerStyle: Hashable {
    public static func == (lhs: PowerStyle, rhs: PowerStyle) -> Bool { lhs.id == rhs.id }
    public func hash(into hasher: inout Hasher) { hasher.combine(id) }
}

extension PowerStyle {
    /// Every style there is, in the order Settings offers them. A style is added here and nowhere
    /// else.
    public static let all: [PowerStyle] = [.superForms]

    /// The style power wears until a person picks another.
    public static let standard = all[0]

    /// The style called `id` out of `styles`, or the standard one for a name this version does not
    /// know. Whatever dresses power can be handed styles that are in no list yet, which is how one is
    /// tried before it ships.
    public static func named(_ id: ID, among styles: [PowerStyle] = all) -> PowerStyle {
        styles.first { $0.id == id } ?? standard
    }
}

/// What a style and its tiers are called, and how a name is lettered as it is called out.
protocol PowerWordsDesign: Sendable {
    var name: String { get }
    var detail: String { get }
    var lettering: PowerLettering { get }
    func title(_ tier: PowerTier) -> String?
    func sound(_ tier: PowerTier) -> String
}

/// How a style letters the name it calls out on a blow, over the size and weight every client sets
/// one at.
public struct PowerLettering: Sendable, Equatable {
    public let isItalic: Bool
    /// Whether it is cut with serifs, as into stone, rather than set in the app's own face.
    public let isSerif: Bool
    /// Room between the letters, as a share of their size.
    public let tracking: Double

    /// Heavy and leaning forward, a shout rather than a label.
    static let shouted = PowerLettering(isItalic: true, isSerif: false, tracking: -0.02)
    /// Upright and set wide, as cut into stone.
    static let carved = PowerLettering(isItalic: false, isSerif: true, tracking: 0.05)
}

/// The light an agent's face gives off.
protocol PowerAuraDesign: Sendable {
    /// The light round a face at one instant.
    func aura(_ now: PowerAuraInstant) -> FaceAura
    /// What everything struck from `tier` is lit in: the show of a transformation, the name called
    /// out, a mark in a control.
    func light(_ tier: PowerTier) -> PowerLight
    /// `tier`'s fire in the Colosseum, which the graphics card draws, or nil for none.
    func fire(_ tier: PowerTier) -> PowerFire?
}

/// One instant of the light round a face, as a design is asked to draw it.
struct PowerAuraInstant: Sendable {
    let tier: PowerTier
    /// The character it burns around, as it is posed now.
    let body: AuraBody
    let scene: FaceScene
    /// How long the light has climbed for, slower the calmer the pose.
    let rise: Double
    /// Which drawing of the animator's loop this is, a dozen a second at full pace.
    let cel: Int
    /// How far it is on its way from that drawing to the next, for a face drawn with every frame the
    /// display shows, or nil for one that holds each drawing as an animator does.
    var flow: Double?
    /// The power the pose gives off, from nothing asleep to 1 hard at work, and past it for a
    /// moment on a transformation's blow.
    let charge: Double
    /// How much of it shows while one tier gives way to another.
    let alpha: Double
    /// A climb's first white instant, and how long ago it was, for a design that throws a ring.
    let flash: Double
    let flashAge: Double?
    let dark: Bool
    /// Whether the light holds one drawing, for a picture drawn once and for reduced motion.
    let still: Bool
    /// How much further or nearer than drawn the person wants it to reach, 1 as drawn.
    let reach: Double

    /// How long one drawing of the light holds before the next at full pace, as an animator's loop
    /// on twos holds each cel: a dozen drawings a second hard at work, fewer the calmer the pose.
    static let cel = 1.0 / 12
}

/// A colour on a dark canvas and the one that stands for it on a light one.
struct FaceTint: Sendable {
    let dark: FaceRGB
    let light: FaceRGB

    init(_ dark: FaceRGB, _ light: FaceRGB) {
        self.dark = dark
        self.light = light
    }

    func on(dark: Bool) -> FaceRGB { dark ? self.dark : light }
}

/// What a tier is lit in.
struct PowerLight: Sendable {
    /// The light it throws.
    let glow: FaceRGB
    /// The sharp line round it, which is also the ink its name is called out in on a light canvas.
    let edge: FaceTint
    /// What flies off it.
    let spark: FaceTint
    /// How far its light reaches at full power, in units of the face's 24-unit box.
    let reach: Double
}

/// A tier's fire in the Colosseum: its two colours and how it burns.
struct PowerFire: Sendable, Equatable {
    var outer: FaceRGB
    var core: FaceRGB
    var alpha: Double
    /// Whether its tongues are spiked rather than soft.
    var isSpiked: Bool
    /// How fast it climbs and how far it reaches, 1 a blaze.
    var speed: Double
    var reach: Double
    /// Bolts of lightning a second.
    var bolts: Double
}

/// The light round a prompt box at each tier.
protocol PowerRingDesign: Sendable {
    func ring(_ tier: PowerTier) -> PowerRing?
}

/// When everything in a transformation happens, and what it does to the box and the window.
protocol PowerMomentDesign: Sendable {
    func moment(_ tier: PowerTier) -> PowerMoment?
}

/// What picking a level sets off in the prompt box.
protocol PowerPickDesign: Sendable {
    func shift(_ pick: PowerPick) -> PowerShift?
}

/// A level being picked, with what the box and the window wear at the tiers it moves between.
struct PowerPick: Sendable {
    let from: PowerTier
    let to: PowerTier
    /// Whether the level changed at all, which it may within one tier.
    let moved: Bool
    /// The ring at either tier, whoever designed it.
    let ring: @Sendable (PowerTier) -> PowerRing?
    /// The transformation the picked tier stands for, whose edge and jolt the window takes now.
    let moment: PowerMoment?
}

/// The light a level burns with on the keyboard it was chosen on.
protocol PowerKeysDesign: Sendable {
    func backlight(_ tier: PowerTier) -> PowerBacklight?
}

/// What an agent's face goes through while it transforms, lifted out where it can be seen.
protocol PowerShowDesign: Sendable {
    /// What the show does to the character, its middle at `x`.
    func hero(_ now: PowerShowInstant, x: Double) -> FaceAffine
    /// The light the character's whole silhouette is lit with; `dimmed` asks for no flashing.
    func flash(_ now: PowerShowInstant, dark: Bool, dimmed: Bool) -> FaceFlash?
    /// The power the face's own light burns at, from what its pose gives off.
    func power(_ charge: Double, _ now: PowerShowInstant) -> Double
    /// How much faster than its pose's pace that light climbs.
    func heat(_ now: PowerShowInstant) -> Double
    /// Whether what flies round a face in its pose is hidden for now.
    func hidesSparks(_ now: PowerShowInstant) -> Bool
    /// The light the show throws round the character, inside `FaceEvolution.reach` of the box's
    /// middle.
    func burst(_ now: PowerShowInstant, body: AuraBody, seed: UInt64, dark: Bool) -> FaceAura
    /// How the tier's name stands as it is called out, `since` seconds after the blow.
    func shout(since: Double) -> (alpha: Double, scale: Double)
}

/// One instant of a transformation, told from the moment it began.
struct PowerShowInstant: Sendable {
    let from: PowerTier
    let to: PowerTier
    let move: PowerMoment
    /// Seconds since it began.
    let time: Double
    /// Seconds since the blow, negative before it.
    let since: Double
    /// What the tier it climbs to is lit in, where the face stands.
    let light: PowerLight

    var hasLanded: Bool { since >= 0 }
    /// How far the power has gathered, 0 when it began to 1 on the blow.
    var gathered: Double { min(1, max(0, time / move.impact)) }
}

/// What a transformation sounds like, made on the device from its own timeline.
protocol PowerVoiceDesign: Sendable {
    func clip(_ move: PowerMoment, sampleRate: Int) -> PowerClip
}

/// What the hand feels.
protocol PowerTouchDesign: Sendable {
    /// A transformation into `tier` whose blow lands `impact` seconds in.
    func landing(_ tier: PowerTier, at impact: Double) -> [HapticBeat]
    /// A level picked.
    func picked(_ shift: PowerShift) -> [HapticBeat]
}
