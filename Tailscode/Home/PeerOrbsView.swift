import TailscodeCore
import UIKit

/// A peer's orb, or the orbs a foot stands for one over the next. The balls are pictures, painted
/// once for each star, state and size and kept, so a line that scrolls in sets an image; what moves
/// is the flame behind a single one, by the render server (`setActivityMotion`), and it holds still
/// under Reduce Motion.
@MainActor
final class PeerOrbsView: UIView {
    private struct Shown: Equatable {
        let orbs: [PeerOrb]
        let side: CGFloat
    }

    private let flame = UIImageView()
    private let balls = UIImageView()
    private var shown = Shown(orbs: [], side: 0)

    /// How much of a ball the next one leaves in sight.
    private static let step: CGFloat = 0.68
    private static let flameReach: CGFloat = 2.1
    private static let most = 7

    private static let kept: NSCache<NSString, UIImage> = {
        let cache = NSCache<NSString, UIImage>()
        cache.countLimit = 96
        return cache
    }()

    override init(frame: CGRect) {
        super.init(frame: frame)
        isUserInteractionEnabled = false
        isAccessibilityElement = false
        [flame, balls].forEach {
            $0.contentMode = .center
            addSubview($0)
        }
        registerForTraitChanges([
            UITraitUserInterfaceStyle.self, UITraitAccessibilityContrast.self, UITraitDisplayScale.self,
            ThemeIdentityTrait.self,
        ]) { (view: PeerOrbsView, _) in view.paint() }
        NotificationCenter.default.addObserver(
            self, selector: #selector(burn), name: UIAccessibility.reduceMotionStatusDidChangeNotification, object: nil)
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    /// How wide `count` balls of `side` stand.
    static func width(of count: Int, side: CGFloat) -> CGFloat {
        side + CGFloat(max(0, min(count, most) - 1)) * (side * step).rounded()
    }

    func show(_ orbs: [PeerOrb], side: CGFloat) {
        let next = Shown(orbs: Array(orbs.prefix(Self.most)), side: side)
        guard next != shown else { return }
        shown = next
        paint()
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        balls.frame = bounds
        flame.center = CGPoint(x: bounds.midX, y: bounds.midY)
        flame.bounds.size = CGSize(width: shown.side * Self.flameReach, height: shown.side * Self.flameReach)
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        if window != nil { burn() }
    }

    private func paint() {
        guard let first = shown.orbs.first else {
            balls.image = nil
            flame.image = nil
            return
        }
        balls.image = Self.picture(of: shown.orbs, side: shown.side, traits: traitCollection)
        let burns = shown.orbs.count == 1 && first.standing.motion.isAnimated
        flame.image = burns ? Self.flame(first.standing.tone, side: shown.side, traits: traitCollection) : nil
        setNeedsLayout()
        burn()
    }

    @objc private func burn() {
        let motion = flame.image == nil ? .still : shown.orbs.first?.standing.motion ?? .still
        flame.layer.setActivityMotion(motion.honoring(reduceMotion: UIAccessibility.isReduceMotionEnabled))
    }

    private static func picture(of orbs: [PeerOrb], side: CGFloat, traits: UITraitCollection) -> UIImage {
        let marks = orbs.map { "\($0.star).\($0.standing.rawValue)" }.joined(separator: "-")
        return keep("balls \(marks)", side: side, traits: traits) { stone, tone in
            let advance = (side * step).rounded()
            let size = CGSize(width: width(of: orbs.count, side: side), height: side)
            return image(size, traits: traits) { context in
                for (index, orb) in orbs.enumerated() {
                    let box = CGRect(x: CGFloat(index) * advance, y: 0, width: side, height: side)
                    if index > 0 {
                        context.setBlendMode(.clear)
                        context.fillEllipse(in: box.insetBy(dx: -1, dy: -1))
                        context.setBlendMode(.normal)
                    }
                    let ball = image(CGSize(width: side, height: side), traits: traits) {
                        PeerOrbArt.paint(
                            orb, in: CGRect(x: 0, y: 0, width: side, height: side),
                            ink: PeerOrbArt.Ink(tone: tone(orb.standing.tone), stone: stone), on: $0)
                    }
                    ball.draw(in: box)
                }
            }
        }
    }

    private static func flame(_ tone: ActivityTone, side: CGFloat, traits: UITraitCollection) -> UIImage {
        keep("flame \(tone.rawValue)", side: side, traits: traits) { _, ink in
            let reach = side * flameReach
            return image(CGSize(width: reach, height: reach), traits: traits) {
                let ball = CGRect(x: (reach - side) / 2, y: (reach - side) / 2, width: side, height: side)
                PeerOrbArt.paintFlame(round: ball, tone: ink(tone), on: $0)
            }
        }
    }

    private static func keep(
        _ name: String, side: CGFloat, traits: UITraitCollection,
        paint: (_ stone: CGColor, _ tone: (ActivityTone) -> CGColor) -> UIImage
    ) -> UIImage {
        let look = "\(traits.themeID) \(traits.userInterfaceStyle.rawValue) \(traits.accessibilityContrast.rawValue)"
        let key = "\(name) \(side) \(traits.displayScale) \(look)" as NSString
        if let image = kept.object(forKey: key) { return image }
        let image = paint(
            Theme.Color.secondaryLabel.resolvedColor(with: traits).opaqueStone(traits)
        ) {
            $0.color.resolvedColor(with: traits).cgColor
        }
        kept.setObject(image, forKey: key)
        return image
    }

    private static func image(
        _ size: CGSize, traits: UITraitCollection, draw: (CGContext) -> Void
    ) -> UIImage {
        let format = UIGraphicsImageRendererFormat()
        format.scale = max(1, traits.displayScale)
        format.opaque = false
        return UIGraphicsImageRenderer(size: size, format: format).image { draw($0.cgContext) }
    }
}

extension UIColor {
    /// The colour stone is cut from: this ink over the surface a row stands on, with nothing
    /// showing through it.
    fileprivate func opaqueStone(_ traits: UITraitCollection) -> CGColor {
        let alpha = cgColor.alpha
        let surface = Theme.Color.groupedSurface.resolvedColor(with: traits)
        return surface.mixed(with: withAlphaComponent(1), fraction: alpha * 0.8).cgColor
    }
}
