import UIKit

/// The views one `DepthSlide` is drawn with, made when its transition starts and taken down when it
/// ends. At the back, black; on it, a picture of the screen being covered, which falls back out of
/// focus as the page comes (smaller, drawn toward the leading edge, its corners rounding like a
/// card's, blurred and shaded); over both, the live page in a carrier with its shadow on the leading
/// side and a skirt of its own colour behind its trailing edge, so a throw that carries it past its
/// place never shows what lies behind it. The carrier stands in the window before the page moves
/// into it: a page that left the window on the way would cancel the finger dragging it back.
@MainActor
final class DepthSlideStage {
    private static let groundScale: CGFloat = 0.92
    private static let groundShift: CGFloat = 0.06
    private static let groundRadius: CGFloat = 36
    private static let pageRadius: CGFloat = 28
    private static let deepestShade: CGFloat = 0.3
    private static let skirt: CGFloat = 64
    private static let blur = UIBlurEffect(style: .dark)

    private let page: UIView
    private let pageFrame: CGRect
    private let backdrop = UIView()
    private let ground = UIView()
    private let blurView = UIVisualEffectView(effect: nil)
    private let shade = UIView()
    private let carrier = UIView()
    private let shadow = UIView()
    private let skirtView = UIView()
    private let forward: CGFloat
    private let width: CGFloat
    private let saved: (radius: CGFloat, corners: CACornerMask, curve: CALayerCornerCurve, clips: Bool)

    init(
        container: UIView, page: UIView, pageFrame: CGRect, picture: UIView?, pictureFrame: CGRect,
        color: UIColor
    ) {
        self.page = page
        self.pageFrame = pageFrame
        width = container.bounds.width
        forward = container.effectiveUserInterfaceLayoutDirection == .rightToLeft ? -1 : 1
        saved = (page.layer.cornerRadius, page.layer.maskedCorners, page.layer.cornerCurve, page.clipsToBounds)
        let bounds = container.bounds
        backdrop.frame = bounds
        backdrop.backgroundColor = .black
        ground.frame = bounds
        ground.clipsToBounds = true
        ground.layer.cornerCurve = .continuous
        if let picture {
            picture.frame = pictureFrame
            ground.addSubview(picture)
        }
        for cover in [blurView, shade] as [UIView] {
            cover.frame = ground.bounds
            ground.addSubview(cover)
        }
        shade.backgroundColor = .black
        carrier.frame = bounds
        shadow.frame = pageFrame
        shadow.layer.shadowPath =
            UIBezierPath(roundedRect: shadow.bounds, cornerRadius: Self.pageRadius).cgPath
        shadow.layer.shadowColor = UIColor.black.cgColor
        shadow.layer.shadowOpacity = 0.32
        shadow.layer.shadowRadius = 26
        shadow.layer.shadowOffset = CGSize(width: -6 * forward, height: 0)
        skirtView.frame = CGRect(
            x: forward > 0 ? pageFrame.maxX - 1 : pageFrame.minX - Self.skirt + 1, y: pageFrame.minY,
            width: Self.skirt, height: pageFrame.height)
        skirtView.backgroundColor = color
        for view in [backdrop, ground, shadow, skirtView] { view.isUserInteractionEnabled = false }
        page.frame = pageFrame
        page.layer.cornerCurve = .continuous
        page.layer.maskedCorners =
            forward > 0
            ? [.layerMinXMinYCorner, .layerMinXMaxYCorner] : [.layerMaxXMinYCorner, .layerMaxXMaxYCorner]
        page.clipsToBounds = true
        container.addSubview(backdrop)
        container.addSubview(ground)
        container.addSubview(carrier)
        carrier.addSubview(shadow)
        carrier.addSubview(skirtView)
        carrier.addSubview(page)
    }

    /// Everything where the way starts: the page off the edge and the screen sharp for a cover, the
    /// page in place over the screen fallen back for an uncover. Under Reduce Motion nothing moves or
    /// shrinks; the page fades and the screen only blurs and darkens.
    func pose(for way: DepthSlide.Way, reduceMotion: Bool) {
        let covered = way == .uncover
        carrier.transform = covered || reduceMotion ? .identity : offEdge
        carrier.alpha = reduceMotion && !covered ? 0 : 1
        shadow.alpha = covered && !reduceMotion ? 1 : 0
        ground.transform = covered && !reduceMotion ? receded : .identity
        ground.layer.cornerRadius = covered && !reduceMotion ? Self.groundRadius : 0
        page.layer.cornerRadius = covered || reduceMotion ? 0 : Self.pageRadius
        shade.alpha = covered ? Self.deepestShade : 0
        blurView.effect = covered ? Self.blur : nil
    }

    /// The frames from where `pose` left everything to the other end, laid along whatever animation
    /// runs this: the page travels and the screen falls back over the whole way, the shadow comes in
    /// its first eighth, the screen's corners round in its first third, and the page's own corners
    /// square off only in its last fifth, where they meet the window's.
    func frames(for way: DepthSlide.Way, reduceMotion: Bool) {
        let covering = way == .cover
        UIView.animateKeyframes(withDuration: 0, delay: 0, options: [.calculationModeLinear]) { [self] in
            UIView.addKeyframe(withRelativeStartTime: 0, relativeDuration: 1) { [self] in
                if reduceMotion {
                    carrier.alpha = covering ? 1 : 0
                } else {
                    carrier.transform = covering ? .identity : offEdge
                    ground.transform = covering ? receded : .identity
                }
                shade.alpha = covering ? Self.deepestShade : 0
            }
            guard !reduceMotion else { return }
            UIView.addKeyframe(withRelativeStartTime: covering ? 0 : 0.88, relativeDuration: 0.12) { [self] in
                shadow.alpha = covering ? 1 : 0
            }
            UIView.addKeyframe(withRelativeStartTime: covering ? 0 : 0.65, relativeDuration: 0.35) { [self] in
                ground.layer.cornerRadius = covering ? Self.groundRadius : 0
            }
            UIView.addKeyframe(withRelativeStartTime: covering ? 0.8 : 0, relativeDuration: 0.2) { [self] in
                page.layer.cornerRadius = covering ? 0 : Self.pageRadius
            }
        }
    }

    /// The blur, an effect rather than a property a keyframe holds, run by the same animation.
    func focus(for way: DepthSlide.Way) {
        blurView.effect = way == .cover ? Self.blur : nil
    }

    /// Puts the page back in the container where its transition expects it, as it was before, and
    /// clears everything else away.
    func takeDown(into container: UIView) {
        page.layer.cornerRadius = saved.radius
        page.layer.maskedCorners = saved.corners
        page.layer.cornerCurve = saved.curve
        page.clipsToBounds = saved.clips
        page.frame = pageFrame
        container.addSubview(page)
        for view in [carrier, ground, backdrop] { view.removeFromSuperview() }
    }

    private var offEdge: CGAffineTransform {
        CGAffineTransform(translationX: width * forward, y: 0)
    }

    private var receded: CGAffineTransform {
        CGAffineTransform(translationX: -width * Self.groundShift * forward, y: 0)
            .scaledBy(x: Self.groundScale, y: Self.groundScale)
    }

    /// A picture of `view` as it stands. A view already on screen is copied by the render server,
    /// which costs nothing and keeps Metal text and glass as they are; a view only just put back on
    /// screen (the chat under its terminal) is copied once the screen has drawn it, and drawn from
    /// its own layers if neither can be had.
    static func picture(of view: UIView, drawnAlready: Bool) -> UIView? {
        if let copy = view.snapshotView(afterScreenUpdates: !drawnAlready) { return copy }
        return photograph(view).map { UIImageView(image: $0) }
    }

    private static func photograph(_ view: UIView) -> UIImage? {
        let bounds = view.bounds
        guard bounds.width > 0, bounds.height > 0 else { return nil }
        let format = UIGraphicsImageRendererFormat.default()
        format.scale = max(1, view.traitCollection.displayScale)
        format.opaque = false
        return UIGraphicsImageRenderer(bounds: bounds, format: format).image { context in
            AuroraInkView.lendingWords(under: view) { view.layer.render(in: context.cgContext) }
        }
    }
}
