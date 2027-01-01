import Foundation

extension ImageGenEntryPoint {
    /// What the way in is called while its light is on, for a screen reader and a tooltip: how much
    /// is on its way, or how what was on its way ended. Nil when there is nothing to add.
    public static func spoken(_ light: ForgeLight, out: Int) -> String? {
        switch light {
        case .dark: return nil
        case .landed: return Localized.text("Image: a picture is ready")
        case .failed: return Localized.text("Image: the last render failed")
        case .waking, .waiting, .rendering, .saving:
            return Localized.text("Image: %@", ImageGenJobWords.out(out))
        }
    }
}
