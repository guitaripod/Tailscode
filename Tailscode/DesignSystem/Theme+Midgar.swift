import MidgarUI
import TailscodeCore
import UIKit

extension Theme {
    /// The look Midgar's components take from Tailscode: the chosen theme's accent in both of its faces, read with the
    /// theme's own trait, since a colour resolved without it is the System theme's.
    @MainActor
    static var midgar: MidgarTheme {
        func face(_ style: UIUserInterfaceStyle) -> MidgarColor {
            MidgarColor(
                Color.accent.resolvedColor(
                    with: UITraitCollection { traits in
                        traits.userInterfaceStyle = style
                        traits[ThemeIdentityTrait.self] = ThemeSelection.themeID
                    }))
        }
        return MidgarTheme(accent: MidgarColor(light: face(.light).light, dark: face(.dark).dark))
    }
}
