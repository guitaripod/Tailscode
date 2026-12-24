import Foundation

extension PowerStyle {
    /// Power as fire. A model asked only to answer gives off plain white heat, and only while it
    /// works; tier one, the everyday level, is a gold flame kept up all day; two is the gold run
    /// through with lightning; three is the towering blaze that takes longest to reach and drains as
    /// it burns; four burns down to a calm crimson that is smaller than the blaze and hotter for it;
    /// and five burns blue, the hottest a flame gets, and glitters. Every shape, colour, sound and
    /// beat of it is this app's own.
    public static let firebox = PowerStyle(
        id: ID(rawValue: "super"), words: FireboxWords(), aura: FireboxAura(), ring: FireboxRing(), pick: FireboxPick(),
        keys: FireboxKeys(), moment: FireboxMoment(), show: FireboxShow(), voice: FireboxVoice(), touch: FireboxTouch())
}

struct FireboxWords: PowerWordsDesign {
    var name: String { Localized.text("Firebox") }
    var detail: String { Localized.text("Fire that climbs, lightning, and a blow you can feel") }
    var lettering: PowerLettering { .shouted }

    func title(_ tier: PowerTier) -> String? {
        switch tier {
        case .rest: return nil
        case .one: return Localized.text("Flare")
        case .two: return Localized.text("Blaze")
        case .three: return Localized.text("Inferno")
        case .four: return Localized.text("Redline")
        case .five: return Localized.text("Bluefire")
        }
    }

    func sound(_ tier: PowerTier) -> String {
        switch tier {
        case .rest: return ""
        case .one: return Localized.text("A hum that climbs, gold sparks, a boom")
        case .two: return Localized.text("Lightning crackling into the blow")
        case .three: return Localized.text("The ground rumbling, the deepest boom")
        case .four: return Localized.text("A dark choir, metal slamming round")
        case .five: return Localized.text("Glass ringing, glitter all the way round")
        }
    }
}
