import TailscodeCore
import UIKit

extension UITraitCollection {
    /// What the theme in force draws besides its colours. Nothing under "System" and nothing for
    /// a theme that is only a palette, which is nearly all of them.
    var scenery: Scenery? { palette?.scenery }
}

/// The sky behind a conversation: the canvas, and on it the stars and the ground of the theme the
/// window is wearing.
///
/// It is the transcript's own ground rather than a picture over it, so it sits under the list,
/// is opaque, holds perfectly still and is drawn once for a size. Under a theme with no scenery
/// it is hidden and the list keeps the ground it always had. The cards over it are windows onto
/// `frost`, the same sky as glass shows it.
@MainActor
final class SkyView: UIView {
    /// The sky blurred and toned, or nil while it is being made, wherever there is no sky and for
    /// someone who asked for less transparency. A window that changes size keeps the last one,
    /// stretched, until its own is ready.
    private(set) var frost: CGImage? {
        didSet { if frost !== oldValue { onFrost?() } }
    }
    /// Told when `frost` is another picture. A sky nobody listens to has none made.
    var onFrost: (() -> Void)? {
        didSet { frostIfNeeded() }
    }
    private var frosted: SkyFrost.Subject?
    private var isFrosting = false

    override init(frame: CGRect) {
        super.init(frame: frame)
        isUserInteractionEnabled = false
        isOpaque = true
        contentMode = .redraw
        registerForTraitChanges([UITraitUserInterfaceStyle.self, ThemeIdentityTrait.self]) {
            (view: SkyView, _) in view.refresh()
        }
        NotificationCenter.default.addObserver(
            self, selector: #selector(refresh),
            name: UIAccessibility.reduceTransparencyStatusDidChangeNotification, object: nil)
        refresh()
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    @objc private func refresh() {
        isHidden = traitCollection.scenery == nil
        setNeedsDisplay()
        frostIfNeeded()
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        frostIfNeeded()
    }

    /// Has the sky's picture made whenever the sky is another one.
    private func frostIfNeeded() {
        guard onFrost != nil, let palette = traitCollection.palette, let scenery = palette.scenery,
            !UIAccessibility.isReduceTransparencyEnabled
        else {
            frosted = nil
            frost = nil
            return
        }
        guard bounds.width >= 1, bounds.height >= 1 else { return }
        let subject = SkyFrost.Subject(
            themeID: traitCollection.themeID, isDark: traitCollection.userInterfaceStyle == .dark,
            width: Int(bounds.width.rounded()), height: Int(bounds.height.rounded()))
        guard subject != frosted else { return }
        if subject.themeID != frosted?.themeID || subject.isDark != frosted?.isDark { frost = nil }
        frosted = subject
        if let kept = SkyFrost.kept(subject) {
            frost = kept
        } else {
            make(subject, scenery: scenery, canvas: palette.canvas)
        }
    }

    /// One picture is made at a time, so a window being dragged to a new size asks for the size it
    /// has when the last picture is done and not for every size on the way.
    private func make(_ subject: SkyFrost.Subject, scenery: Scenery, canvas: String) {
        guard !isFrosting else { return }
        isFrosting = true
        Task { [weak self] in
            let made = await SkyFrost.picture(of: subject, scenery: scenery, canvas: canvas)
            guard let self else { return }
            self.isFrosting = false
            if self.frosted == subject {
                self.frost = made
            } else {
                self.frosted = nil
                self.frostIfNeeded()
            }
        }
    }

    override func draw(_ rect: CGRect) {
        guard let palette = traitCollection.palette, let scenery = palette.scenery,
            let context = UIGraphicsGetCurrentContext()
        else { return }
        SceneryPainter.drawSky(scenery, canvas: palette.canvas, in: context, sky: bounds)
    }
}

/// What stands on the horizon of a theme whose sky has one (Far Reach's sun and moon by day, Cloud
/// Nine's moon by night and its rainbow by day), standing on the lower edge of whatever holds
/// this view. In a chat that is the conversation's own title in the bar: the bar is glass and
/// takes no paint, but a title is content, and a body beside it is never behind a card that
/// scrolls past.
@MainActor
final class HorizonSunsView: UIView {
    override init(frame: CGRect) {
        super.init(frame: frame)
        isUserInteractionEnabled = false
        isOpaque = false
        backgroundColor = .clear
        contentMode = .redraw
        isAccessibilityElement = false
        registerForTraitChanges([UITraitUserInterfaceStyle.self, ThemeIdentityTrait.self]) {
            (view: HorizonSunsView, _) in view.refresh()
        }
        refresh()
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    private var bodies: [HorizonBody] { traitCollection.scenery?.horizon ?? [] }

    private func refresh() {
        isHidden = bodies.isEmpty
        invalidateIntrinsicContentSize()
        setNeedsDisplay()
    }

    /// As wide as the bodies with their light and as tall as the highest light stands above the
    /// horizon, so nothing is cut by the view that draws it.
    override var intrinsicContentSize: CGSize {
        let bodies = bodies
        guard !bodies.isEmpty else { return .zero }
        let room = SceneryPainter.span(of: bodies)
        let height = HorizonBody.height(of: bodies)
        return CGSize(width: room.upperBound - room.lowerBound, height: CGFloat(height.rounded(.up)))
    }

    override func draw(_ rect: CGRect) {
        let bodies = bodies
        guard !bodies.isEmpty, let context = UIGraphicsGetCurrentContext() else { return }
        let room = SceneryPainter.span(of: bodies)
        SceneryPainter.drawHorizon(
            bodies, in: context, horizon: bounds.maxY, leading: bounds.minX - room.lowerBound,
            width: bounds.width)
    }
}

/// The place a theme is, on its card in the picker: a few of its stars and what stands on its
/// horizon, on a line that clears the card's row of signals, in the face the card is showing.
@MainActor
final class SkyCardView: UIView {
    /// The card's inset and its row of signals, which the horizon stands above.
    private static let footing: CGFloat = 34

    var scenery: Scenery? {
        didSet {
            isHidden = scenery == nil
            setNeedsDisplay()
        }
    }

    override init(frame: CGRect) {
        super.init(frame: frame)
        isUserInteractionEnabled = false
        isOpaque = false
        backgroundColor = .clear
        contentMode = .redraw
        isAccessibilityElement = false
        isHidden = true
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    override func draw(_ rect: CGRect) {
        guard let scenery, let context = UIGraphicsGetCurrentContext() else { return }
        SceneryPainter.drawCard(scenery, in: context, rect: bounds, footing: Self.footing)
    }
}

/// A conversation in miniature in the theme it is given, whatever the app is wearing.
@MainActor
final class ThemePreviewView: UIView {
    var palette: Palette? {
        didSet { if palette != oldValue { setNeedsDisplay() } }
    }

    override init(frame: CGRect) {
        super.init(frame: frame)
        isUserInteractionEnabled = false
        contentMode = .redraw
        isAccessibilityElement = false
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    override func draw(_ rect: CGRect) {
        guard let palette, let context = UIGraphicsGetCurrentContext() else { return }
        ThemePreviewPainter.draw(palette, in: context, rect: bounds)
    }
}

/// The edge of the box being typed in, which strikes across from the leading side when the
/// keyboard arrives and withdraws when it leaves. It is the one motion scenery has, it is a
/// transition and never a loop, and it stands aside for a line that means something: a hot
/// effort level already owns that edge, and when it is lit this one is not drawn.
@MainActor
final class StrikeLine {
    let layer = CAGradientLayer()
    private var struck = false

    init() {
        layer.startPoint = CGPoint(x: 0, y: 0.5)
        layer.endPoint = CGPoint(x: 1, y: 0.5)
        layer.anchorPoint = CGPoint(x: 0, y: 0.5)
        layer.shadowOffset = .zero
        layer.transform = CATransform3DMakeScale(0.0001, 1, 1)
        layer.isHidden = true
    }

    /// Dresses the line for the theme in force, or hides it under one with no scenery.
    func wear(_ traits: UITraitCollection) {
        guard let scenery = traits.scenery else {
            layer.isHidden = true
            return
        }
        let accent = Theme.Color.accent.resolvedColor(with: traits)
        let lit = scenery.bladeGlow > 0
        let core = lit ? accent.liftedTowardWhite(0.55) : accent
        layer.colors = [core.cgColor, accent.cgColor]
        layer.shadowColor = accent.cgColor
        layer.shadowRadius = CGFloat(scenery.bladeGlow) * 0.7
        layer.shadowOpacity = lit ? 0.9 : 0
        layer.isHidden = false
    }

    func place(_ frame: CGRect) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        layer.bounds = CGRect(origin: .zero, size: frame.size)
        layer.position = CGPoint(x: frame.minX, y: frame.midY)
        CATransaction.commit()
    }

    func set(struck: Bool, animated: Bool) {
        guard struck != self.struck else { return }
        self.struck = struck
        CATransaction.begin()
        CATransaction.setAnimationDuration(animated ? 0.42 : 0)
        CATransaction.setAnimationTimingFunction(
            CAMediaTimingFunction(controlPoints: 0.2, 0.9, 0.2, 1))
        CATransaction.setDisableActions(!animated)
        layer.transform = CATransform3DMakeScale(struck ? 1 : 0.0001, 1, 1)
        CATransaction.commit()
    }
}

extension UIColor {
    /// This colour walked toward white, for the core of a bar that is lit.
    func liftedTowardWhite(_ amount: CGFloat) -> UIColor {
        var red: CGFloat = 0
        var green: CGFloat = 0
        var blue: CGFloat = 0
        var alpha: CGFloat = 0
        getRed(&red, green: &green, blue: &blue, alpha: &alpha)
        return UIColor(
            red: red + (1 - red) * amount, green: green + (1 - green) * amount,
            blue: blue + (1 - blue) * amount, alpha: alpha)
    }
}
