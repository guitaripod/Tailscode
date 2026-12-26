import AppKit
import CodingAgentKit
import MidgarCore
import QuartzCore
import TailscodeCore

/// The order an ask arrives in, by Core's `AskCurtain`, as the phone keeps it: the card waits for
/// the words before it, then rises on a spring while the page glides down to meet it, and the
/// trackpad's needs-you is given as the card lands rather than before it.
extension TranscriptViewController {
    /// The asks to keep off the page this pass, with a wake set for when one may come.
    func holdAsks(_ state: ConversationState) -> Set<String> {
        let asks = AskCurtain.ids(
            permissions: state.pendingPermissions.map(\.id),
            questions: state.pendingQuestions.map(\.id))
        let pass = askCurtain.pass(
            asks: asks, shown: shownAsks, opened: asksOpened,
            writing: cascade.key != nil && cascade.owes, at: CACurrentMediaTime())
        if !renderedRows.isEmpty { asksOpened = true }
        askCurtainWake?.cancel()
        askCurtainWake = nil
        if let wakeAt = pass.wakeAt {
            let wake = DispatchWorkItem { [weak self] in
                guard let self, let state = self.lastState else { return }
                self.askCurtainWake = nil
                self.renderPendingCards(state)
            }
            askCurtainWake = wake
            DispatchQueue.main.asyncAfter(
                deadline: .now() + max(0, wakeAt - CACurrentMediaTime()), execute: wake)
        }
        return pass.held
    }

    /// Called on every frame of the hand and when it gives up: the moment it has nothing left to
    /// write starts the beat before the held asks come.
    func liftAskCurtainIfWritten() {
        guard askCurtain.isWaitingOnWords, !(cascade.key != nil && cascade.owes),
            let state = lastState
        else { return }
        renderPendingCards(state)
    }

    /// A pane shown a different chat, or none, starts with nothing held and nothing shown.
    func resetAskCurtain() {
        askCurtainWake?.cancel()
        askCurtainWake = nil
        askCurtain = AskCurtain()
        shownAsks = []
        asksOpened = false
        askGliding = false
    }

    /// Brings the arriving cards in from just below their place, a touch small and clear, on a
    /// spring, while a reader at the end is carried down to them on the same breath; the cues are
    /// given as the cards first reach their place. A chat being opened, or reduced motion, shows
    /// them in place and gives the cues at once.
    func dropInAsks(_ cards: [NSView], cues: [() -> Void]) {
        let falls =
            !cards.isEmpty && asksOpened && !pendingReveal
            && !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        guard falls else {
            if followsBottom { schedulePinCorrector() }
            cues.forEach { $0() }
            return
        }
        view.layoutSubtreeIfNeeded()
        if followsBottom, canvasHold == nil { glideToAsks() }
        for card in cards { fall(card) }
        DispatchQueue.main.asyncAfter(deadline: .now() + AskCurtain.landing) {
            cues.forEach { $0() }
        }
    }

    private func glideToAsks() {
        let clip = scrollView.contentView
        let target = NSPoint(x: clip.bounds.origin.x, y: visibleScrollOrigin())
        guard abs(target.y - clip.bounds.origin.y) > 0.5 else { return }
        askGliding = true
        isAutoScrolling = true
        NSAnimationContext.runAnimationGroup(
            { animation in
                animation.duration = AskCurtain.fall
                animation.timingFunction = CAMediaTimingFunction(controlPoints: 0.2, 0.9, 0.25, 1)
                clip.animator().setBoundsOrigin(target)
            },
            completionHandler: { [weak self] in
                MainThread.call {
                    guard let self else { return }
                    self.isAutoScrolling = false
                    self.askGliding = false
                    if self.followsBottom { self.pinToBottom() }
                }
            })
    }

    /// The card's own layer is moved by an animation alone, so the model the layout owns is never
    /// touched and a relayout mid-fall cannot strand the card off its place.
    private func fall(_ card: NSView) {
        card.wantsLayer = true
        guard let layer = card.layer else { return }
        let size = layer.bounds.size
        let anchor = layer.anchorPoint
        let pivotX = size.width * (0.5 - anchor.x)
        let pivotY = size.height * (0.5 - anchor.y)
        let below = layer.contentsAreFlipped() ? AskCurtain.rise : -AskCurtain.rise
        var start = CATransform3DMakeTranslation(pivotX, pivotY + below, 0)
        start = CATransform3DScale(start, AskCurtain.shrink, AskCurtain.shrink, 1)
        start = CATransform3DTranslate(start, -pivotX, -pivotY, 0)
        let spring = CASpringAnimation(perceptualDuration: AskCurtain.fall, bounce: 1 - AskCurtain.damping)
        spring.preferredFrameRateRange = MidgarFrameRate.motion.range()
        spring.keyPath = "transform"
        spring.fromValue = NSValue(caTransform3D: start)
        spring.toValue = NSValue(caTransform3D: CATransform3DIdentity)
        spring.duration = spring.settlingDuration
        let fade = CABasicAnimation(keyPath: "opacity")
        fade.preferredFrameRateRange = MidgarFrameRate.motion.range()
        fade.fromValue = 0
        fade.toValue = 1
        fade.duration = AskCurtain.fall * 0.5
        fade.timingFunction = CAMediaTimingFunction(name: .easeOut)
        layer.add(spring, forKey: "askFall")
        layer.add(fade, forKey: "askFade")
    }
}
