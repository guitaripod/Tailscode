import TailscodeCore
import UIKit

/// The type the party is set in: its own sizes, scaled with the reader's setting as far as a tile
/// has room for.
enum PartyType {
    static func font(_ size: CGFloat, _ weight: UIFont.Weight, mono: Bool = false) -> UIFont {
        let base =
            mono
            ? UIFont.monospacedSystemFont(ofSize: size, weight: weight)
            : UIFont.systemFont(ofSize: size, weight: weight)
        return UIFontMetrics(forTextStyle: .body).scaledFont(for: base, maximumPointSize: size * 1.6)
    }
}

/// The lift a pointer gives a tile it rests on, on an iPad with a trackpad or a mouse.
@MainActor
final class PartyPointer: NSObject, UIPointerInteractionDelegate {
    func pointerInteraction(
        _ interaction: UIPointerInteraction, styleFor region: UIPointerRegion
    ) -> UIPointerStyle? {
        guard let view = interaction.view else { return nil }
        let target = (view as? PartyTileView)?.previewTarget ?? UITargetedPreview(view: view)
        return UIPointerStyle(effect: .lift(target))
    }
}
