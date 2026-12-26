import MidgarCore
import TailscodeCore
import TailscodeMetal
import UIKit

/// How far the show on a stage is: which render is being watched and since when, and the picture that is
/// coming through right now.
struct StudioStageShow {
    /// A picture is on its way through the opening, which draws it until it stands.
    var isLanding = false
    /// Told apart from a show that was cut short.
    private(set) var turn = 0
    private var began = 0.0
    /// How far a finger has gone through the light since it was last felt.
    var stirred: CGFloat = 0
    private var stepped = 0.0

    /// About how long a machine takes to begin, for a wait that nobody can count.
    private static let patience = 9.0

    mutating func begin() { began = CACurrentMediaTime() }

    mutating func next() -> Int {
        turn += 1
        return turn
    }

    /// Whether this step is felt, which it is not right after another.
    mutating func isFelt() -> Bool {
        let now = CACurrentMediaTime()
        guard now - stepped >= PortalTouch.stepGap else { return false }
        stepped = now
        return true
    }

    /// How far to draw it. A render nobody can count yet gathers itself, quickly at first and never quite done.
    func progress(of state: StudioStageState) -> Double {
        let counted = state.progress ?? 0
        guard state.face == .waiting, state.isWorking else { return counted }
        return max(counted, 1 - exp(-(CACurrentMediaTime() - began) / Self.patience))
    }
}

/// What is seen and felt of a render: setting out, each step, and the picture breaking through.
extension StudioStageView {
    private static let swallowed = 0.34
    private static let revealing = 0.12

    /// Goes from what stood there to what stands there now.
    func take(_ next: StudioStageState, after previous: StudioStageState) {
        let isSeen = window != nil && !isCovered
        let isStill = UIAccessibility.isReduceMotionEnabled
        feel(next, after: previous, isSeen: isSeen)
        if let portal, !Self.isSame(next.sketch, previous.sketch), next.sketch != nil || !show.isLanding,
            !(next.face == .finished && next.arrival != nil)
        {
            portal.sketch(next.sketch?.cgImage)
        }
        if let portal, isSeen, !isStill, next.face == .finished, next.arrival != nil, previous.isWorking,
            let picture = (next.picture ?? previous.sketch)?.cgImage
        {
            return breakThrough(picture, of: next, from: previous.render, in: portal)
        }
        if show.isLanding {
            if next.face == .finished, next.subject == previous.subject { return hold(next.picture) }
            cutShort()
        }
        let picture = portal == nil && next.isWorking ? next.sketch ?? next.picture : standing(in: next)
        let isShown = picture != nil || (next.overlayVisible && next.face == .finished)
        let leaves = !content.isHidden && (!isShown || next.subject != previous.subject)
        let moves = isSeen && carrier.alpha == 1 && content.bounds.width > 0
        let left = leaves && moves ? likeness(of: previous) : nil
        content.isHidden = !isShown
        hold(picture)
        guard moves else { return }
        if let left { isShown || isStill ? fade(left) : swallow(left) }
        if isShown, leaves || previous.isWorking || isStill && next.arrival != nil { appear() }
    }

    /// What the stage itself shows of a state. What a render has so far is the opening's to show.
    private func standing(in state: StudioStageState) -> UIImage? {
        switch state.face {
        case .finished, .failed, .stopped: return state.picture
        case .empty, .waiting, .painting: return nil
        }
    }

    private func feel(_ next: StudioStageState, after previous: StudioStageState, isSeen: Bool) {
        let isSame = next.render == previous.render && previous.isWorking
        if next.isWorking, !isSame {
            show.begin()
            guard isSeen, let render = next.render else { return }
            HapticEngine.shared.play(
                PortalTouch.summons(PortalTemper(seed: PortalTemper.seed(of: render))), as: .send,
                landing: PortalSummons.burst)
        } else if next.isWorking, next.step > previous.step, isSeen, show.isFelt() {
            HapticEngine.shared.play(PortalTouch.step(next.progress ?? 0), as: .step)
        } else if previous.isWorking, next.face == .failed, isSeen {
            HapticEngine.shared.play(PortalTouch.failure, as: .error)
        }
    }

    private func breakThrough(
        _ picture: CGImage, of next: StudioStageState, from render: String?, in portal: PortalView
    ) {
        let temper = PortalTemper(seed: render.map(PortalTemper.seed) ?? 0)
        hold(next.picture)
        content.isHidden = true
        show.isLanding = true
        hush(true)
        let turn = show.next()
        portal.land(picture) { [weak self] in
            guard let self, self.show.turn == turn else { return }
            HapticEngine.shared.play(PortalTouch.landing(temper), as: .received, landing: PortalLanding.impact)
            DispatchQueue.main.asyncAfter(deadline: .now() + PortalLanding.done) { [weak self] in
                guard let self, self.show.turn == turn else { return }
                self.reveal()
            }
        }
    }

    /// The picture stands where the opening drew it last, and the opening lets go of it.
    private func reveal() {
        show.isLanding = false
        content.isHidden = false
        content.layer.opacity = 0
        content.layer.glide("opacity", to: Float(1), in: Self.revealing)
        sinkLight()
        hush(false)
        onRevealed?()
        let turn = show.turn
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.revealing + 0.05) { [weak self] in
            guard let self, self.show.turn == turn else { return }
            self.portal?.handOver()
        }
    }

    /// Ends the show where it was going, for a finger that will not wait or a stage that is wanted for more.
    func cutShort() {
        guard show.isLanding else { return }
        _ = show.next()
        reveal()
    }

    private func appear() {
        content.layer.opacity = 0
        content.layer.glide("opacity", to: Float(1), in: 0.18)
    }

    /// What stood on the stage, to be seen leaving it.
    private func likeness(of previous: StudioStageState) -> UIView? {
        guard let picture = previous.picture ?? previous.sketch else { return nil }
        let left = UIImageView(image: picture)
        left.contentMode = .scaleAspectFill
        left.clipsToBounds = true
        left.layer.cornerCurve = .continuous
        left.layer.cornerRadius = content.layer.cornerRadius
        left.frame = content.frame
        left.isAccessibilityElement = false
        carrier.insertSubview(left, belowSubview: content)
        return left
    }

    private func fade(_ left: UIView) {
        left.layer.glide("opacity", to: Float(0), in: 0.2)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) { left.removeFromSuperview() }
    }

    /// The opening takes in what stood there: it turns, shrinks and is gone just as the new render sets out.
    private func swallow(_ left: UIView) {
        layoutIfNeeded()
        let goal = openingCentre
        let away = CATransform3DMakeTranslation(goal.x - left.center.x, goal.y - left.center.y, 0)
        let turned = CATransform3DRotate(away, state.others % 2 == 0 ? 0.7 : -0.7, 0, 0, 1)
        left.layer.glide(
            "transform", to: NSValue(caTransform3D: CATransform3DScale(turned, 0.02, 0.02, 1)), in: Self.swallowed,
            curve: .easeIn)
        left.layer.glide("cornerRadius", to: left.bounds.width / 2, in: Self.swallowed * 0.6)
        left.layer.glide("opacity", to: Float(0.2), in: Self.swallowed, curve: .easeIn)
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.swallowed) { left.removeFromSuperview() }
    }
}

/// The colours a stage is lit in.
struct StudioStageLight {
    var source: CGImage?
    var colors: [PresenceRGB] = []
    var isReading = false
}

extension StudioStageView {
    /// The picture the room takes its colours from: the one coming, the one standing there, or the newest.
    private var lamp: CGImage? {
        (state.isWorking ? state.sketch?.cgImage : nil) ?? state.picture?.cgImage ?? state.light
    }

    /// Lights the room in the colours of what is on the stage. One picture is read at a time, and what came
    /// meanwhile is read after it.
    func shine() {
        guard let portal, !light.isReading else { return }
        let source = lamp
        guard source !== light.source else { return }
        light.source = source
        guard let source else {
            light.colors = []
            portal.behind(nil)
            return dress()
        }
        light.isReading = true
        Task { [weak self] in
            let read = await Task.detached(priority: .userInitiated) { StudioLight.of(source) }.value
            guard let self else { return }
            self.light.isReading = false
            self.light.colors = read.colors
            self.portal?.behind(read.glow)
            self.dress()
            self.shine()
        }
    }

    /// Hands the opening the theme's colours, and with a picture on it or coming the picture's own. An opening
    /// that only waits is the theme's: each time another turn of it.
    func dress() {
        guard let portal else { return }
        let ground = MeterInk(Theme.Color.background, traitCollection).rgb
        let isPictures = state.sketch != nil || state.face == .finished
        portal.dress = PortalDress(
            accent: MeterInk(Theme.Color.accent, traitCollection).rgb, ground: ground,
            ember: MeterInk(Theme.Color.danger, traitCollection).rgb,
            isDark: ground.red * 0.21 + ground.green * 0.72 + ground.blue * 0.07 < 0.4,
            picture: isPictures ? light.colors : [])
    }
}
