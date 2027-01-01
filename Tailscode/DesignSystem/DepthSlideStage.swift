import MidgarCore
import TailscodeCore
import UIKit

/// The two screens of one `DepthSlide`, as a route hands them over with everything already where the
/// slide would leave it: the page that moves and a picture of the screen it covers.
@MainActor
struct DepthSlideScene {
    /// The page: a screen where it stands, or a picture of one that is not on screen any more.
    let page: UIView
    let isPagePicture: Bool
    /// A picture of the screen under it, bars and all.
    let ground: UIView?
    /// What the slide is laid over when the page is only a picture: the screen that is there already.
    let floor: UIView?
    /// The colour of the page's trailing edge, laid behind it in case a throw carries it past.
    let color: UIColor

    /// A page that is on screen, over a picture of what was there before it.
    static func live(_ page: UIView, over ground: UIView?, color: UIColor) -> DepthSlideScene {
        DepthSlideScene(page: page, isPagePicture: false, ground: ground, floor: nil, color: color)
    }

    /// A picture of a page that has gone, over a picture of the screen that took its place.
    static func pictured(_ page: UIView, over ground: UIView?, on floor: UIView, color: UIColor) -> DepthSlideScene {
        DepthSlideScene(page: page, isPagePicture: true, ground: ground, floor: floor, color: color)
    }
}

/// The views one `DepthSlide` is drawn with, made when it starts and taken down when it ends. At the
/// back, black; on it, a picture of the screen being covered, which falls back out of focus as the page
/// comes (smaller, drawn toward the leading edge, cut to the display's own corners, blurred and shaded);
/// over both, the page, its corners the display's too so it meets the glass as it lands, a line of light
/// along its leading edge that keeps dark on dark apart, its shadow on what it covers, and a skirt of its
/// own colour behind its trailing edge, so a throw that carries it past its place never shows what lies
/// behind it. The page is moved where it stands and never handed from one view to another, and only as it
/// is drawn: it belongs to a container of the system's that lays it out again whenever it likes, and a
/// frame set on a view that has a transform cancels the transform (`Part.isOnlyDrawn`).
///
/// Everything on it follows from one number, how far the page covers the window. A finger sets it, and
/// a spring takes every part from one value to another together on the render server, where a busy main
/// thread cannot make it stutter, and says where it stands when it is caught.
@MainActor
final class DepthSlideStage {
    private static let groundScale: CGFloat = 0.92
    private static let groundShift: CGFloat = 0.08
    private static let groundRadius: CGFloat = 36
    private static let pageRadius: CGFloat = 28
    private static let deepestShade: CGFloat = 0.34
    private static let brightestRim: CGFloat = 0.34
    private static let rimWidth: CGFloat = 56
    private static let skirt: CGFloat = 80
    private static let blur = UIBlurEffect(style: .dark)

    private let scene: DepthSlideScene
    private let page: UIView
    private let pageFrame: CGRect
    private let backdrop = UIView()
    private let ground = UIView()
    private let blurView = UIVisualEffectView(effect: nil)
    private let shade = UIView()
    private let under = UIView()
    private let shadow = UIView()
    private let skirtView = UIView()
    private let rim = UIView()
    private let forward: CGFloat
    let width: CGFloat
    var window: UIWindow? { page.window }
    private let corner: CGFloat
    private let isStill = UIAccessibility.isReduceMotionEnabled
    private let focus: UIViewPropertyAnimator
    private let saved: (radius: CGFloat, corners: CACornerMask, curve: CALayerCornerCurve, clips: Bool)

    init?(_ scene: DepthSlideScene) {
        guard let anchor = scene.floor ?? scene.page as UIView?, let host = anchor.superview else { return nil }
        self.scene = scene
        page = scene.page
        pageFrame = anchor.frame
        width = pageFrame.width
        forward = host.effectiveUserInterfaceLayoutDirection == .rightToLeft ? -1 : 1
        corner = Self.displayCorner(around: host)
        page.alpha = 1
        saved = (page.layer.cornerRadius, page.layer.maskedCorners, page.layer.cornerCurve, page.clipsToBounds)
        let blurView = blurView
        focus = UIViewPropertyAnimator(duration: 1, curve: .linear) { blurView.effect = Self.blur }
        focus.pausesOnCompletion = true
        layGround(scene.ground)
        layPage(color: scene.color)
        if scene.isPagePicture { host.insertSubview(page, aboveSubview: anchor) }
        for view in [backdrop, ground, under] { host.insertSubview(view, belowSubview: page) }
        host.insertSubview(rim, aboveSubview: page)
        focus.pauseAnimation()
    }

    private func layGround(_ picture: UIView?) {
        backdrop.frame = pageFrame
        backdrop.backgroundColor = .black
        ground.frame = pageFrame
        ground.clipsToBounds = true
        ground.layer.cornerCurve = .continuous
        if let picture {
            picture.frame = ground.bounds
            ground.addSubview(picture)
        }
        for cover in [blurView, shade] as [UIView] {
            cover.frame = ground.bounds
            ground.addSubview(cover)
        }
        shade.backgroundColor = .black
        for view in [backdrop, ground] { view.isUserInteractionEnabled = false }
    }

    private func layPage(color: UIColor) {
        under.frame = pageFrame
        let leading: CACornerMask =
            forward > 0
            ? [.layerMinXMinYCorner, .layerMinXMaxYCorner] : [.layerMaxXMinYCorner, .layerMaxXMaxYCorner]
        let radius = max(corner, Self.pageRadius)
        shadow.frame = under.bounds
        shadow.layer.shadowPath = UIBezierPath(roundedRect: shadow.bounds, cornerRadius: radius).cgPath
        shadow.layer.shadowColor = UIColor.black.cgColor
        shadow.layer.shadowOpacity = 0.42
        shadow.layer.shadowRadius = 30
        shadow.layer.shadowOffset = CGSize(width: -8 * forward, height: 0)
        skirtView.frame = CGRect(
            x: forward > 0 ? width - 1 : 1 - Self.skirt, y: 0, width: Self.skirt,
            height: pageFrame.height)
        skirtView.backgroundColor = color
        if scene.isPagePicture { page.frame = pageFrame }
        page.layer.cornerCurve = .continuous
        page.layer.maskedCorners = leading
        page.clipsToBounds = true
        layRim(radius: radius, corners: leading)
        for view in [shadow, skirtView] { under.addSubview(view) }
        for view in [under, rim] { view.isUserInteractionEnabled = false }
    }

    /// The line of light: the page's own outline, seen only along its leading edge, where it fades as
    /// it turns the corners inward.
    private func layRim(radius: CGFloat, corners: CACornerMask) {
        rim.frame = CGRect(
            x: forward > 0 ? pageFrame.minX : pageFrame.maxX - Self.rimWidth, y: pageFrame.minY,
            width: Self.rimWidth, height: pageFrame.height)
        rim.clipsToBounds = true
        let line = UIView(
            frame: CGRect(
                x: forward > 0 ? 0 : Self.rimWidth - pageFrame.width, y: 0, width: pageFrame.width,
                height: pageFrame.height))
        line.layer.borderWidth = 1
        line.layer.borderColor = UIColor.white.cgColor
        line.layer.cornerRadius = radius
        line.layer.cornerCurve = .continuous
        line.layer.maskedCorners = corners
        rim.addSubview(line)
        let fade = CAGradientLayer()
        fade.frame = rim.bounds
        fade.colors = [UIColor.white.cgColor, UIColor.clear.cgColor]
        fade.startPoint = CGPoint(x: forward > 0 ? 0 : 1, y: 0.5)
        fade.endPoint = CGPoint(x: forward > 0 ? 1 : 0, y: 0.5)
        rim.layer.mask = fade
    }

    /// Everything as it is with the page covering `share` of the window, at once. Under Reduce Motion
    /// nothing moves or shrinks: the page fades and the screen under it only blurs and darkens.
    func place(_ share: CGFloat) {
        CATransaction.begin()
        defer { CATransaction.commit() }
        still()
        set(share)
        blur(share)
    }

    /// Takes everything from `share` to `target` on one spring that starts at `start`, a multiple of the
    /// distance left per second, and is over after `seconds`.
    func settle(
        from share: CGFloat, to target: CGFloat, start: Double, spring: DepthSlideMotion.Spring, seconds: TimeInterval
    ) {
        let parts = parts
        CATransaction.begin()
        defer { CATransaction.commit() }
        set(target)
        for part in parts {
            let (from, to) = (part.value(share), part.value(target))
            guard !from.isEqual(to) else { continue }
            let motion = CASpringAnimation(keyPath: part.key)
            motion.mass = 1
            motion.stiffness = spring.stiffness
            motion.damping = spring.friction
            motion.initialVelocity = start
            motion.fromValue = from
            motion.toValue = to
            motion.duration = seconds
            motion.fillMode = .forwards
            motion.isRemovedOnCompletion = false
            motion.preferredFrameRateRange = MidgarFrameRate.motion.range()
            part.layer.add(motion, forKey: Self.key + part.key)
        }
        focus.isReversed = target < share
        focus.continueAnimation(
            withTimingParameters: UICubicTimingParameters(animationCurve: .easeOut), durationFactor: max(seconds, 0.05))
    }

    /// How much of the window the page covers as it is drawn right now.
    var share: CGFloat {
        guard let drawn = page.layer.presentation() else { return isStill ? page.alpha : 0 }
        if isStill { return CGFloat(drawn.opacity) }
        return min(max(1 - drawn.affineTransform().tx * forward / max(width, 1), 0), 1)
    }

    /// A slide whose screens were closed in the middle of it (a chat replaced by the one a notification
    /// opens) leaves the real screen standing and nothing over it. UIKit ends the app for an animator let
    /// go of while it is under way.
    isolated deinit {
        if focus.state != .inactive { takeDown(onPage: !scene.isPagePicture) }
    }

    /// Leaves the page as it was before and clears everything else away. A screen that has only just
    /// been put back is covered by its own picture for the moment it takes to be drawn, and the picture
    /// melts into it, since it may be older than what the screen says by now.
    func takeDown(onPage: Bool) {
        still()
        focus.stopAnimation(true)
        page.layer.cornerRadius = saved.radius
        page.layer.maskedCorners = saved.corners
        page.layer.cornerCurve = saved.curve
        page.clipsToBounds = saved.clips
        page.alpha = 1
        for view in [under, rim, blurView, shade, backdrop] { view.removeFromSuperview() }
        let last = onPage ? page : ground
        if scene.isPagePicture, !onPage { page.removeFromSuperview() }
        guard scene.isPagePicture || !onPage, last.superview != nil else { return ground.removeFromSuperview() }
        if onPage { ground.removeFromSuperview() }
        last.layer.transform = CATransform3DIdentity
        last.superview?.bringSubviewToFront(last)
        Task {
            try? await Task.sleep(for: Self.linger)
            Self.melt(last)
        }
    }

    /// Fades a picture off the screen it stands for, and takes it away.
    private static func melt(_ picture: UIView) {
        let fade = CABasicAnimation(keyPath: "opacity")
        fade.fromValue = 1
        fade.toValue = 0
        fade.duration = melting
        fade.preferredFrameRateRange = MidgarFrameRate.motion.range(on: picture)
        picture.isUserInteractionEnabled = false
        CATransaction.begin()
        CATransaction.setCompletionBlock { MainActor.assumeIsolated { picture.removeFromSuperview() } }
        picture.layer.opacity = 0
        picture.layer.add(fade, forKey: "melt")
        CATransaction.commit()
    }

    private static let linger = Duration.milliseconds(50)
    private static let melting: TimeInterval = 0.16
    private static let key = "slide."

    /// One property of one layer and what it is at any share.
    private struct Part {
        let layer: CALayer
        let key: String
        /// Whether only what is on screen has the value, held there by an animation, while the layer itself
        /// stays as its owner laid it out.
        var isOnlyDrawn = false
        let value: (CGFloat) -> NSObject

        @MainActor func put(_ share: CGFloat) {
            guard isOnlyDrawn else { return layer.setValue(value(share), forKeyPath: key) }
            let held = CABasicAnimation(keyPath: key)
            held.fromValue = value(share)
            held.toValue = held.fromValue
            held.duration = 1
            held.fillMode = .both
            held.isRemovedOnCompletion = false
            held.preferredFrameRateRange = MidgarFrameRate.motion.range()
            layer.add(held, forKey: DepthSlideStage.key + key)
        }
    }

    private var parts: [Part] {
        let shades = Part(layer: shade.layer, key: "opacity") { NSNumber(value: Double(Self.deepestShade * $0)) }
        guard !isStill else {
            return [shades, Part(layer: page.layer, key: "opacity") { NSNumber(value: Double($0)) }]
        }
        let (width, forward, corner) = (width, forward, corner)
        let moving = [page, under, rim].map { view in
            Part(layer: view.layer, key: "transform", isOnlyDrawn: view === page) {
                NSValue(caTransform3D: CATransform3DMakeTranslation(width * forward * (1 - $0), 0, 0))
            }
        }
        return moving + [
            shades,
            Part(layer: page.layer, key: "cornerRadius") {
                NSNumber(value: Double(corner > 0 ? corner : Self.pageRadius * min(1, (1 - $0) / 0.2)))
            },
            Part(layer: ground.layer, key: "transform") {
                let size = 1 - (1 - Self.groundScale) * $0
                let away = CATransform3DMakeTranslation(-width * Self.groundShift * forward * $0, 0, 0)
                return NSValue(caTransform3D: CATransform3DScale(away, size, size, 1))
            },
            Part(layer: ground.layer, key: "cornerRadius") {
                NSNumber(value: Double(corner > 0 ? corner : Self.groundRadius * min(1, $0 / 0.35)))
            },
            Part(layer: shadow.layer, key: "opacity") { NSNumber(value: Double(min(1, $0 / 0.12))) },
            Part(layer: rim.layer, key: "opacity") {
                NSNumber(value: Double(Self.brightestRim * min(1, (1 - $0) / 0.1)))
            },
        ]
    }

    private func set(_ share: CGFloat) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        for part in parts { part.put(share) }
        if isStill { for view in [under, rim] { view.alpha = 0 } }
        CATransaction.commit()
    }

    private func still() {
        for part in parts { part.layer.removeAnimation(forKey: Self.key + part.key) }
    }

    /// The blur, an effect rather than a number a layer holds, scrubbed by an animator of its own.
    private func blur(_ share: CGFloat) {
        if focus.isRunning { focus.pauseAnimation() }
        if focus.isReversed { focus.isReversed = false }
        focus.fractionComplete = share
    }

    /// The corners of the display itself where the window fills one that has them, so a page and the
    /// screen under it are cut as the glass is and neither has to round or square off on its way; nothing
    /// for a window that is only part of a screen, or a display with square ones.
    private static func displayCorner(around view: UIView) -> CGFloat {
        guard let window = view.window, window.traitCollection.userInterfaceIdiom == .phone,
            let screen = window.windowScene?.screen, window.bounds.size == screen.bounds.size
        else { return 0 }
        let notch = max(window.safeAreaInsets.top, window.safeAreaInsets.left, window.safeAreaInsets.right)
        switch notch {
        case ..<40: return 0
        case ..<47: return 39
        case ..<50: return 47
        case ..<60: return 55
        default: return 62
        }
    }

    /// A picture of `view` as it stands. A view already on screen is copied by the render server,
    /// which costs nothing and keeps Metal text and glass as they are; a view only just put back on
    /// screen (the chat under its terminal) is copied once the screen has drawn it.
    static func picture(of view: UIView, drawnAlready: Bool) -> UIView? {
        view.snapshotView(afterScreenUpdates: !drawnAlready)
    }
}
