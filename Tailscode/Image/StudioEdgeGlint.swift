import MidgarCore
import UIKit

/// What says that something lies past Home's trailing edge: now and then a few small sparks come out of it and go,
/// in the Studio's own colour, for as long as nobody has swiped the Studio in from there.
///
/// It waits its turn the way the sidebar's first look does: Home at rest in front, no finger on it, nobody typing and
/// nobody reading the screen aloud. It takes no touch and says nothing to VoiceOver, and while it is not seen there is
/// no view and nothing runs. Under Reduce Motion the edge only brightens and fades.
@MainActor
final class StudioEdgeGlint {
    private weak var host: UIView?
    private let mayShow: @MainActor () -> Bool
    private var wait: Task<Void, Never>?
    private weak var shown: StudioEdgeGlintView?

    private static let foundKey = "studio.edge.found"
    /// The first try comes after the sidebar's first look would have gone back in, so a new copy sees one, then the other.
    private static let firstPause = Duration.seconds(4)
    private static let pause = Duration.seconds(1.5)
    private static let tries = 20
    private static let rest: TimeInterval = 600
    private static var lastShown: Date?

    init(host: UIView, mayShow: @escaping @MainActor () -> Bool) {
        self.host = host
        self.mayShow = mayShow
    }

    /// Somebody swiped the Studio in, so the edge has nothing left to tell.
    static func found() {
        guard !isFound else { return }
        UserDefaults.standard.set(true, forKey: foundKey)
    }

    private static var isFound: Bool { UserDefaults.standard.bool(forKey: foundKey) }

    private static var isPosed: Bool {
        #if DEBUG
            return ProcessInfo.processInfo.environment["TAILSCODE_STUDIO_GLINT"] != nil
        #else
            return false
        #endif
    }

    private static var isDue: Bool {
        if isPosed { return true }
        guard !isFound, !PhoneSidebar.isStaged else { return false }
        return lastShown.map { Date().timeIntervalSince($0) >= rest } ?? true
    }

    /// Sparkles once Home has rested in front for a moment, at most every ten minutes, and gives up for this visit
    /// after half a minute.
    func showWhenDue() {
        guard wait == nil, Self.isDue else { return }
        wait = Task { [weak self] in
            try? await Task.sleep(for: Self.firstPause)
            for _ in 0..<Self.tries {
                guard !Task.isCancelled, let self, Self.isDue else { break }
                if mayShow(), !UIAccessibility.isVoiceOverRunning {
                    show()
                    break
                }
                try? await Task.sleep(for: Self.pause)
            }
            guard !Task.isCancelled else { return }
            self?.wait = nil
        }
    }

    /// Home is being left: nothing waits and nothing is left on its edge.
    func leave() {
        wait?.cancel()
        wait = nil
        shown?.removeFromSuperview()
    }

    private func show() {
        guard let host, shown == nil else { return }
        Self.lastShown = Date()
        let view = StudioEdgeGlintView()
        host.addSubview(view)
        view.place(in: host)
        shown = view
        view.play()
        MidgarLog.info("studio edge sparkled", category: .ui)
    }
}

/// One sparkle of the edge: a low glow bulging out of it and small four-pointed sparks that catch the light one after
/// another as they drift inward. The render server plays all of it, and the view takes itself away when it is over.
@MainActor
final class StudioEdgeGlintView: UIView {
    /// Where a spark stands, as shares of the view with `inward` counted from the screen's edge, how large it is and
    /// when it lights.
    private struct Spark {
        let inward: CGFloat
        let down: CGFloat
        let size: CGFloat
        let delay: TimeInterval
    }

    private static let sparks = [
        Spark(inward: 0.16, down: 0.50, size: 13, delay: 0.25),
        Spark(inward: 0.42, down: 0.38, size: 8, delay: 0.50),
        Spark(inward: 0.12, down: 0.27, size: 7, delay: 0.72),
        Spark(inward: 0.34, down: 0.63, size: 10, delay: 0.90),
        Spark(inward: 0.60, down: 0.52, size: 6, delay: 1.10),
        Spark(inward: 0.14, down: 0.76, size: 8, delay: 1.28),
        Spark(inward: 0.26, down: 0.45, size: 6, delay: 1.48),
    ]
    private static let room = CGSize(width: 52, height: 210)
    private static let height: CGFloat = 0.44
    private static let twinkle: TimeInterval = 0.95
    private static let drift: CGFloat = 7
    private static let glowLasts: TimeInterval = 2.6
    private static let glowAlpha: CGFloat = 0.3

    private let glow = CAGradientLayer()
    private var inwardSign: CGFloat { effectiveUserInterfaceLayoutDirection == .rightToLeft ? 1 : -1 }

    init() {
        super.init(frame: .zero)
        isUserInteractionEnabled = false
        accessibilityElementsHidden = true
        clipsToBounds = true
        glow.type = .radial
        glow.opacity = 0
        layer.addSublayer(glow)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    /// Stands at the trailing edge of `host`, a little above its middle, where a thumb comes in.
    func place(in host: UIView) {
        let isMirrored = host.effectiveUserInterfaceLayoutDirection == .rightToLeft
        frame = CGRect(
            x: isMirrored ? 0 : host.bounds.width - Self.room.width,
            y: host.bounds.height * Self.height - Self.room.height / 2,
            width: Self.room.width, height: Self.room.height)
        autoresizingMask = [
            isMirrored ? .flexibleRightMargin : .flexibleLeftMargin, .flexibleTopMargin, .flexibleBottomMargin,
        ]
    }

    func play() {
        let tint = SidebarOutline.tint(of: .studio).resolvedColor(with: traitCollection)
        light(in: tint)
        let isStill = UIAccessibility.isReduceMotionEnabled
        if !isStill { Self.sparks.forEach { add($0, tint: tint) } }
        let last = isStill ? 0 : Self.sparks.map(\.delay).max() ?? 0
        let lasts = max(Self.glowLasts, last + Self.twinkle)
        Task { [weak self] in
            try? await Task.sleep(for: .seconds(lasts + 0.1))
            self?.removeFromSuperview()
        }
    }

    /// The glow comes up out of the edge and goes back into it.
    private func light(in tint: UIColor) {
        let edge: CGFloat = inwardSign < 0 ? 1 : 0
        glow.frame = bounds
        glow.colors = [
            tint.withAlphaComponent(Self.glowAlpha).cgColor, tint.withAlphaComponent(Self.glowAlpha * 0.3).cgColor,
            tint.withAlphaComponent(0).cgColor,
        ]
        glow.locations = [0, 0.45, 1]
        glow.startPoint = CGPoint(x: edge, y: 0.5)
        glow.endPoint = CGPoint(x: edge + inwardSign * 0.85, y: 1)
        let breath = CAKeyframeAnimation(keyPath: "opacity")
        breath.values = [0, 1, 0.75, 0]
        breath.keyTimes = [0, 0.35, 0.6, 1]
        breath.timingFunctions = Array(repeating: CAMediaTimingFunction(name: .easeInEaseOut), count: 3)
        breath.duration = Self.glowLasts
        breath.preferredFrameRateRange = MidgarFrameRate.ambient.range(on: self)
        glow.add(breath, forKey: "breath")
    }

    private func add(_ spark: Spark, tint: UIColor) {
        let star = CAShapeLayer()
        star.bounds = CGRect(x: 0, y: 0, width: spark.size, height: spark.size)
        star.path = Self.star(in: star.bounds)
        star.fillColor = Self.lifted(tint, in: traitCollection).cgColor
        star.shadowColor = tint.cgColor
        star.shadowOpacity = 0.9
        star.shadowRadius = spark.size / 3
        star.shadowOffset = .zero
        star.opacity = 0
        let inward = bounds.width * spark.inward
        star.position = CGPoint(x: inwardSign < 0 ? bounds.width - inward : inward, y: bounds.height * spark.down)
        layer.addSublayer(star)
        star.add(twinkle(of: star, after: spark.delay), forKey: "twinkle")
    }

    /// Up quickly, down slowly, turning a little and drifting inward as it goes.
    private func twinkle(of star: CALayer, after delay: TimeInterval) -> CAAnimationGroup {
        let fade = CAKeyframeAnimation(keyPath: "opacity")
        fade.values = [0, 0.95, 0]
        let scale = CAKeyframeAnimation(keyPath: "transform.scale")
        scale.values = [0.2, 1, 0.35]
        for pulse in [fade, scale] { pulse.keyTimes = [0, 0.35, 1] }
        let turn = CABasicAnimation(keyPath: "transform.rotation.z")
        turn.fromValue = -CGFloat.pi / 10
        turn.toValue = CGFloat.pi / 10
        let drift = CABasicAnimation(keyPath: "position.x")
        drift.byValue = inwardSign * Self.drift
        let all = CAAnimationGroup()
        all.animations = [fade, scale, turn, drift]
        all.beginTime = layer.convertTime(CACurrentMediaTime(), from: nil) + delay
        all.duration = Self.twinkle
        all.timingFunction = CAMediaTimingFunction(name: .easeOut)
        all.preferredFrameRateRange = MidgarFrameRate.drift.range(on: self)
        return all
    }

    /// The Studio's colour nearer white on a dark screen, and as it is on a light one, where white would not be seen.
    private static func lifted(_ tint: UIColor, in traits: UITraitCollection) -> UIColor {
        guard traits.userInterfaceStyle == .dark else { return tint }
        var (red, green, blue, alpha) = (CGFloat.zero, CGFloat.zero, CGFloat.zero, CGFloat.zero)
        guard tint.getRed(&red, green: &green, blue: &blue, alpha: &alpha) else { return tint }
        let lift = { (part: CGFloat) in part + (1 - part) * 0.55 }
        return UIColor(red: lift(red), green: lift(green), blue: lift(blue), alpha: 1)
    }

    /// A four-pointed star whose sides curve in to its middle.
    private static func star(in box: CGRect) -> CGPath {
        let middle = CGPoint(x: box.midX, y: box.midY)
        let waist: CGFloat = 0.28
        let points = [
            CGPoint(x: box.midX, y: box.minY), CGPoint(x: box.maxX, y: box.midY),
            CGPoint(x: box.midX, y: box.maxY), CGPoint(x: box.minX, y: box.midY),
        ]
        let path = CGMutablePath()
        path.move(to: points[0])
        for index in points.indices {
            let next = points[(index + 1) % points.count]
            let from = points[index]
            let control = CGPoint(
                x: middle.x + ((from.x + next.x) / 2 - middle.x) * waist,
                y: middle.y + ((from.y + next.y) / 2 - middle.y) * waist)
            path.addQuadCurve(to: next, control: control)
        }
        path.closeSubpath()
        return path
    }
}
