import MidgarCore
import UIKit

/// How the panel comes and goes. It has to be there at once and still be soft, and it is both by going a short way: the
/// panes stand nearly where they will rest from the first frame, a little smaller and nearer the face, and all of it
/// swells into place together. A long way in a short time is a jolt, and a slow one is a wait.
@MainActor
enum FacePanelMotion {
    /// How near its rest a pane begins, measured from the face: 1 is at rest, 0 is in the face.
    static let nearness: CGFloat = 0.8
    /// How far back towards the face it goes as it leaves.
    static let leaving: CGFloat = 0.9
    static let open: TimeInterval = 0.28
    static let bounce: CGFloat = 0.14
    static let close: TimeInterval = 0.17
    /// How much later each pane sets off than the one over it.
    static let ripple: TimeInterval = 0.007
    static let words: TimeInterval = 0.12
    /// How long the glass is there before its words are, so none is read against the page.
    static let hush: TimeInterval = 0.03
    static let farewell: TimeInterval = 0.09

    /// `rect` brought towards `point`, and made smaller by as much.
    static func near(_ rect: CGRect, to point: CGPoint, by share: CGFloat) -> CGRect {
        CGRect(
            x: point.x + (rect.minX - point.x) * share, y: point.y + (rect.minY - point.y) * share,
            width: rect.width * share, height: rect.height * share)
    }
}

extension FacePanelView {
    /// Hangs over everything in `window`, still out of sight, where it keeps its size when the window's changes, so a
    /// resize never pays for it.
    func hang(in window: UIWindow) {
        if owner?.view?.superview !== window {
            stand(away: true)
            allPanes.forEach { $0.dissolve() }
            let carrier = UIView()
            carrier.frame = window.bounds
            carrier.autoresizingMask = [.flexibleWidth, .flexibleHeight]
            carrier.isUserInteractionEnabled = false
            owner = Owner(carrier)
            carrier.addSubview(self)
            window.addSubview(carrier)
        }
        if isAway { frame = owner?.view?.bounds ?? window.bounds }
    }

    /// Out of sight it is drawn by nobody and takes no touch. It says so by its own `alpha`, never by its layer's
    /// opacity: the system makes no glass for a view it was not told is back, and the words come up on nothing.
    private func stand(away: Bool) {
        isAway = away
        alpha = away ? 0 : 1
        isUserInteractionEnabled = !away
        owner?.view?.isUserInteractionEnabled = !away
        accessibilityElementsHidden = away
        accessibilityViewIsModal = !away
    }

    /// Lets go of the window.
    func takeDown() {
        removeFromSuperview()
        owner?.view?.removeFromSuperview()
        owner = nil
        onClose = nil
        leavesForGood = false
    }

    /// Goes for good: at once when it is out of sight, and once it has sunk back when it is not.
    func leaveForGood() {
        guard !isAway else { return takeDown() }
        leavesForGood = true
        close()
    }

    /// The point everything swells out of and sinks back to: the face's own foot.
    private var root: CGPoint {
        let face = faceFrame
        return CGPoint(x: face.midX, y: face.maxY - 12)
    }

    /// Swells out of the face, or turns back from wherever it had sunk to when it was already leaving.
    func pour() {
        superview?.bringSubviewToFront(self)
        layoutIfNeeded()
        autoresizingMask = [.flexibleWidth, .flexibleHeight]
        let still = UIAccessibility.isReduceMotionEnabled
        let root = root
        if isAway {
            for pane in allPanes {
                pane.content.alpha = 0
                pane.dissolve()
                if !still { pane.stand(in: FacePanelMotion.near(pane.rest, to: root, by: FacePanelMotion.nearness)) }
            }
            mind.rise()
        }
        isLeaving = false
        leavesForGood = false
        stand(away: false)
        fade(shade, to: 1, over: 0.18)
        for (index, pane) in allPanes.enumerated() {
            let wait = still ? 0 : FacePanelMotion.ripple * Double(index)
            UIView.animate(
                springDuration: FacePanelMotion.open, bounce: still ? 0 : FacePanelMotion.bounce, delay: wait, options: [.allowUserInteraction]
            ) {
                pane.gather()
                pane.stand(in: pane.rest)
            }
            UIView.animate(withDuration: FacePanelMotion.words, delay: wait + FacePanelMotion.hush, options: [.allowUserInteraction, .curveEaseOut]) {
                pane.content.alpha = 1
            }
        }
        UIView.animate(springDuration: FacePanelMotion.open, bounce: 0, options: [.allowUserInteraction]) {
            FaceGlass.pull(self.container, by: FaceGlass.resting)
        }
        UIAccessibility.post(notification: .screenChanged, argument: turnPanes.first?.first?.content ?? mind.models)
    }

    /// Sinks back towards the face, and does `act` at once: whatever was asked for never waits for the glass, and the
    /// chat under it takes the next finger from the first frame.
    func close(then act: (@MainActor () -> Void)? = nil) {
        guard !isLeaving else { return }
        isLeaving = true
        closings += 1
        let closing = closings
        isUserInteractionEnabled = false
        owner?.view?.isUserInteractionEnabled = false
        accessibilityViewIsModal = false
        accessibilityElementsHidden = true
        onClose?()
        fade(shade, to: 0, over: FacePanelMotion.close)
        let still = UIAccessibility.isReduceMotionEnabled
        let root = root
        UIView.animate(withDuration: FacePanelMotion.farewell, delay: 0, options: [.beginFromCurrentState, .curveEaseOut]) {
            self.allPanes.forEach { $0.content.alpha = 0 }
        }
        UIView.animate(withDuration: FacePanelMotion.close, delay: 0, options: [.beginFromCurrentState, .curveEaseOut]) {
            for pane in self.allPanes {
                pane.dissolve()
                if !still { pane.stand(in: FacePanelMotion.near(pane.rest, to: root, by: FacePanelMotion.leaving)) }
            }
        } completion: { _ in
            if self.isLeaving, self.closings == closing { self.rest() }
        }
        act?()
    }

    /// Out of sight, and as it was before anything was pressed in it.
    private func rest() {
        stand(away: true)
        isLeaving = false
        autoresizingMask = []
        FaceGlass.pull(container, by: FaceGlass.travelling)
        mind.pulse.unpick()
        if leavesForGood || !ChatSpares.keeps(self) { takeDown() }
    }

    private func fade(_ layer: CALayer, to opacity: Float, over duration: TimeInterval) {
        let from = layer.presentation()?.opacity ?? layer.opacity
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        layer.opacity = opacity
        CATransaction.commit()
        let fade = CABasicAnimation(keyPath: "opacity")
        fade.fromValue = from
        fade.duration = duration
        fade.timingFunction = CAMediaTimingFunction(name: .easeOut)
        fade.preferredFrameRateRange = MidgarFrameRate.motion.range()
        layer.add(fade, forKey: "fade")
    }
}
