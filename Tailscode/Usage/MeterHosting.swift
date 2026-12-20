import TailscodeCore
import TailscodeMetal
import UIKit

/// A platform colour resolved for a set of traits, as the meter shader takes it: its sRGB channels
/// and its alpha apart.
struct MeterInk {
    let rgb: PresenceRGB
    let alpha: Double

    init(_ color: UIColor, _ traits: UITraitCollection) {
        var red: CGFloat = 0
        var green: CGFloat = 0
        var blue: CGFloat = 0
        var alpha: CGFloat = 0
        color.resolvedColor(with: traits).getRed(&red, green: &green, blue: &blue, alpha: &alpha)
        rgb = PresenceRGB(
            red: Double(min(max(red, 0), 1)), green: Double(min(max(green, 0), 1)),
            blue: Double(min(max(blue, 0), 1)))
        self.alpha = Double(alpha)
    }
}

extension UIView {
    /// Whether a meter in this view can be seen: in a window, every ancestor shown, and some of it
    /// inside the window's bounds. A view scrolled out of its list is only away, and the stage
    /// looks again a couple of times a second so its motion resumes when it scrolls back.
    var meterVisibility: MeterVisibility {
        guard let window, !window.isHidden else { return .hidden }
        var view: UIView? = self
        while let current = view {
            if current.isHidden || current.alpha < 0.01 { return .away }
            view = current.superview
        }
        let frame = convert(bounds, to: window).insetBy(dx: -10, dy: -10)
        return window.bounds.intersects(frame) ? .seen : .away
    }

    /// The pixels a point takes on the screen this view is on.
    var meterScale: CGFloat {
        window?.windowScene?.screen.scale ?? traitCollection.displayScale
    }
}
