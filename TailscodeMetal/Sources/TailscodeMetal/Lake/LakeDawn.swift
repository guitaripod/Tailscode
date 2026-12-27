#if canImport(UIKit) || canImport(AppKit)
import CoreGraphics
import QuartzCore
import TailscodeCore

/// The sky that stands in for a lake until its first frame is drawn: the noon every lake begins
/// at, in the inks `LakeShaders` draws it with. It runs out into the page where the lake's water
/// does, so nothing on the page moves or changes its edge when the lake is there.
final class LakeDawn: CAGradientLayer {
    private static let leaving = 0.45

    override init() {
        super.init()
        locations = [0, 0.3, 0.64, 0.82, 1]
        needsDisplayOnBoundsChange = false
    }

    override init(layer: Any) { super.init(layer: layer) }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not available") }

    private func still(_ change: () -> Void) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        change()
        CATransaction.commit()
    }

    func fill(_ bounds: CGRect) {
        guard frame != bounds else { return }
        still { frame = bounds }
    }

    func wear(_ dress: LakeDress) {
        let tones = (dress.isDark ? Self.dim : Self.bright) + [dress.ground]
        still { colors = tones.map(Self.color) }
    }

    /// Fades out over the lake, and is gone.
    func leave() {
        CATransaction.begin()
        CATransaction.setCompletionBlock { [weak self] in self?.removeFromSuperlayer() }
        CATransaction.setAnimationDuration(Self.leaving)
        opacity = 0
        CATransaction.commit()
    }

    private static let dim = [
        PresenceRGB(red: 0.11, green: 0.33, blue: 0.53), PresenceRGB(red: 0.24, green: 0.46, blue: 0.62),
        PresenceRGB(red: 0.47, green: 0.67, blue: 0.77), PresenceRGB(red: 0.40, green: 0.55, blue: 0.64),
    ]
    private static let bright = [
        PresenceRGB(red: 0.36, green: 0.66, blue: 0.93), PresenceRGB(red: 0.55, green: 0.77, blue: 0.95),
        PresenceRGB(red: 0.87, green: 0.95, blue: 0.98), PresenceRGB(red: 0.85, green: 0.92, blue: 0.96),
    ]

    private static func color(_ rgb: PresenceRGB) -> CGColor {
        CGColor(srgbRed: rgb.red, green: rgb.green, blue: rgb.blue, alpha: 1)
    }
}
#endif
