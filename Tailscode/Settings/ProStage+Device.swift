import CodingAgentKit
import CodingAgentKitApple
import MidgarStage
import TailscodeCore
import UIKit

extension ProStage.Inks {
    /// The theme's colours as `traits` resolve them: the theme picked in Settings, in the sheet's own light or dark.
    @MainActor
    init(_ traits: UITraitCollection) {
        self.init(
            accent: MidgarHeroColor(Theme.Color.accent, in: traits),
            info: MidgarHeroColor(Theme.Color.info, in: traits),
            special: MidgarHeroColor(Theme.Color.special, in: traits),
            surface: MidgarHeroColor(Theme.Color.groupedSurface, in: traits),
            label: MidgarHeroColor(Theme.Color.label, in: traits))
    }
}

extension ProStage.Machine {
    /// The servers saved on this iPhone or iPad, the demo world's left out: each the agent it runs and the name the
    /// machine goes by, which for a MagicDNS name is its first label.
    @MainActor
    static func saved(in traits: UITraitCollection) -> [ProStage.Machine] {
        ConnectionController.shared.savedProfiles
            .filter { !$0.id.hasPrefix(DemoWorld.profilePrefix) }
            .map { profile in
                ProStage.Machine(
                    id: profile.id, name: ForgeEndpoint(host: profile.name).shortName,
                    symbol: profile.backend.symbolName,
                    tint: MidgarHeroColor(profile.backend.brandColor, in: traits))
            }
    }
}

extension MidgarHeroColor {
    /// `color` as `traits` resolve it, kept inside sRGB.
    init(_ color: UIColor, in traits: UITraitCollection) {
        var red: CGFloat = 0
        var green: CGFloat = 0
        var blue: CGFloat = 0
        color.resolvedColor(with: traits).getRed(&red, green: &green, blue: &blue, alpha: nil)
        self.init(red: min(max(red, 0), 1), green: min(max(green, 0), 1), blue: min(max(blue, 0), 1))
    }
}
