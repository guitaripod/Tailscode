import Foundation

extension PowerStyle {
    /// Power as a fighter's: a climb through transformations on the ladder Akira Toriyama drew one
    /// on. A model asked only to answer stays untransformed and gives off plain white ki only while
    /// it works; tier one, the everyday level, is the gold form a fighter wears all day to get used
    /// to it; two is the gold run through with lightning; three is the towering blaze that takes
    /// longest to reach and drains as it burns; four crosses into god ki, a calm crimson flame that
    /// is smaller than the blaze and stronger for it; and five is god ki with the gold form's power
    /// stacked on it, the blue flame that glitters. Every shape, colour, sound and beat of it is
    /// this app's own.
    public static let superForms = PowerStyle(
        id: ID(rawValue: "super"), words: SuperWords(), aura: SuperAura(), ring: SuperRing(), pick: SuperPick(),
        keys: SuperKeys(), moment: SuperMoment(), show: SuperShow(), voice: SuperVoice(), touch: SuperTouch())
}

struct SuperWords: PowerWordsDesign {
    var name: String { Localized.text("Super") }
    var detail: String { Localized.text("Fire that climbs, lightning, and a blow you can feel") }
    var lettering: PowerLettering { .shouted }

    func title(_ tier: PowerTier) -> String? {
        switch tier {
        case .rest: return nil
        case .one: return Localized.text("Super 1")
        case .two: return Localized.text("Super 2")
        case .three: return Localized.text("Super 3")
        case .four: return Localized.text("Super God")
        case .five: return Localized.text("Super God Blue")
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
