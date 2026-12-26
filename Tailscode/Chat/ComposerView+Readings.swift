import TailscodeCore
import UIKit

extension ComposerView {
    /// Wears the power the next turn goes at, ultracode's when the effort, the draft or the turn in
    /// flight summons it. The ring alone wears it: the agent powers up when the message goes.
    func refreshAura() {
        let written = Ultracode.auraActive(effort: nil, draft: textView.text ?? "")
        let lit = written || Ultracode.auraActive(effort: ultracodeEffort, draft: "", inFlightInvoked: ultracodeInFlight)
        keys.isSummoned = written
        aura.wear(PowerTier.read(effort: ultracodeEffort, summoned: lit))
    }

    /// The box's keyboard, answering a level with the box.
    func powerKeyboard() -> PowerKeyboard {
        let keys = PowerKeyboard(of: textView)
        aura.keyboard = keys
        return keys
    }

    /// Has the keyboard and the levels on it made before the box on `screen` is tapped.
    func readyKeyboard(on screen: UIViewController) {
        KeyboardWarmth.ready(self, on: screen) { [weak self] in
            guard let self, !self.textView.isFirstResponder else { return }
            self.keys.ready()
        }
    }

    @objc func textViewShouldBeginEditing(_ textView: UITextView) -> Bool {
        #if DEBUG
            FocusBench.mark("asked")
        #endif
        keys.ready()
        #if DEBUG
            FocusBench.mark("readied")
        #endif
        return true
    }

    /// Runs `change`, a pick of the level or a word that summons ultracode, and lets the box answer
    /// it as a pick is set to be answered (`ComposerAura.shifting`).
    @discardableResult
    func reacting<Result>(to change: () -> Result) -> Result {
        aura.shifting(box: self, level: { ultracodeEffort }, change)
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
