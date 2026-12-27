import UIKit

/// The panes the face's panel is made of: Liquid Glass that runs together as it leaves the face and parts as it lands,
/// and the plain material before iOS 26.
@MainActor
enum FaceGlass {
    /// How a pane is rounded.
    enum Shape {
        case capsule
        case card(CGFloat)
    }

    /// How far apart two panes still pull at each other while they travel, and once they rest: at rest no further than
    /// the gap between them, or they would never part.
    static let travelling: CGFloat = 34
    static let resting: CGFloat = 6

    /// The red of a stop, deep enough that white words on it are read over a light page and a dark one.
    static let halt = UIColor(red: 0.84, green: 0.13, blue: 0.19, alpha: 0.9)
    /// The words that stand second on glass: quieter than the first, and still read at arm's length.
    static let quiet = UIColor.label.withAlphaComponent(0.66)

    /// As much of a colour as tells whose card it is and leaves it glass.
    static func breath(of color: UIColor) -> UIColor {
        UIColor { traits in
            color.resolvedColor(with: traits).withAlphaComponent(traits.userInterfaceStyle == .dark ? 0.16 : 0.09)
        }
    }

    static func pane(_ shape: Shape, tint: UIColor? = nil, interactive: Bool) -> UIVisualEffectView {
        let pane = Theme.Glass.view(interactive: interactive, tint: tint)
        pane.translatesAutoresizingMaskIntoConstraints = true
        if #available(iOS 26.0, *) {
            switch shape {
            case .capsule: pane.cornerConfiguration = .capsule()
            case .card(let radius): pane.cornerConfiguration = .uniformCorners(radius: .fixed(radius))
            }
        } else {
            pane.clipsToBounds = true
            pane.layer.cornerCurve = .continuous
            pane.contentView.backgroundColor = tint
            if case .card(let radius) = shape { pane.layer.cornerRadius = radius }
        }
        return pane
    }

    /// Rounds a capsule for its height where the system does not do it.
    static func round(_ pane: UIVisualEffectView, _ shape: Shape, height: CGFloat) {
        guard #unavailable(iOS 26.0), case .capsule = shape else { return }
        pane.layer.cornerRadius = height / 2
    }

    static func container() -> UIVisualEffectView {
        let container = UIVisualEffectView()
        pull(container, by: travelling)
        return container
    }

    static func pull(_ container: UIVisualEffectView, by spacing: CGFloat) {
        guard #available(iOS 26.0, *) else { return }
        let effect = UIGlassContainerEffect()
        effect.spacing = spacing
        container.effect = effect
    }
}
