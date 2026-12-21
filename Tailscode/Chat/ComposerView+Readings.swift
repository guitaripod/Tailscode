import TailscodeCore
import UIKit

extension ComposerView {
    /// Whether ultracode's aura is lit, which the chat's header face transforms with.
    var auraLit: Bool { aura.isActive }

    /// Lights or puts out ultracode's aura for the effort, the draft and the turn in flight, and
    /// tells the chat when it changed.
    func refreshAura() {
        let lit = Ultracode.auraActive(
            effort: ultracodeEffort, draft: textView.text ?? "", inFlightInvoked: ultracodeInFlight)
        guard lit != aura.isActive else { return }
        aura.setActive(lit)
        onAuraChange?()
    }

    /// Programmatic `text` mutations while the keyboard is up leave its
    /// autocorrect/prediction context pointing at stale content, which shows up
    /// as auto-correction silently stopping. Reloading the input views makes
    /// the keyboard re-read the traits and current text.
    func resyncKeyboard() {
        guard textView.isFirstResponder else { return }
        textView.reloadInputViews()
    }


    /// Fades in a small sparkle on the send button when refined prompts are
    /// waiting, so the hold-to-enhance gesture is discoverable.
    func setEnhanceHint(_ visible: Bool) {
        let target: CGFloat = visible ? 1 : 0
        guard enhanceBadge.alpha != target else { return }
        sendButton.accessibilityHint =
            visible ? String(localized: "Hold to enhance your prompt") : nil
        if UIAccessibility.isReduceMotionEnabled {
            enhanceBadge.transform = .identity
            enhanceBadge.alpha = target
        } else if visible {
            enhanceBadge.transform = CGAffineTransform(scaleX: 0.4, y: 0.4)
            UIView.animate(
                withDuration: 0.32, delay: 0, usingSpringWithDamping: 0.6, initialSpringVelocity: 0.5
            ) {
                self.enhanceBadge.alpha = 1
                self.enhanceBadge.transform = .identity
            }
        } else {
            UIView.animate(withDuration: 0.2) { self.enhanceBadge.alpha = 0 }
        }
    }

    /// Exactly what is in the box, indentation and trailing newlines included. A draft being kept
    /// for later is the keystrokes it was, not the message `currentText` would have sent.
    var rawText: String { textView.text ?? "" }

    /// The Send button, so the enhance bubble can grow out of and retract into it.
    var sendControlAnchor: UIView { sendButton }
}
