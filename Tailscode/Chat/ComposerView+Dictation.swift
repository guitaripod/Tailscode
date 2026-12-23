import TailscodeCore
import UIKit

extension ComposerView: DictationComposerHost {
    var dictationTextView: UITextView { textView }
    var dictationPlaceholder: UIView { placeholder }
    var dictationBox: UIView { bar }
    var dictationSendControl: UIView { sendButton }

    var dictationPresenter: UIViewController? {
        var responder: UIResponder? = self
        while let current = responder {
            if let controller = current as? UIViewController { return controller }
            responder = current.next
        }
        return nil
    }

    func dictationDidWrite() {
        textViewDidChange(textView)
        paintInk(force: true)
    }

    func dictationSend() { sendTapped() }

    func dictationSetListening(_ listening: Bool) {
        refreshPlaceholder()
        UIView.animate(withDuration: 0.2) { self.auraHost.alpha = listening ? 0 : 1 }
        refreshDoors()
        if !listening { paintInk(force: true) }
    }

    func dictationHeldWordsChanged() { updateSendButton() }

    func dictationShowStatus(_ status: DictationHintView, shown: Bool, sharesLine: Bool) {
        guard shown || status.superview === self else { return }
        if status.superview !== self {
            addSubview(status)
            NSLayoutConstraint.activate([
                status.leadingAnchor.constraint(equalTo: bar.leadingAnchor, constant: Theme.Spacing.l),
                status.centerYAnchor.constraint(equalTo: sendButton.centerYAnchor),
                status.trailingAnchor.constraint(
                    lessThanOrEqualTo: dictation.button.leadingAnchor, constant: -Theme.Spacing.s),
            ])
        }
        let holdsRow = shown && !sharesLine
        guard shown != statusShown || holdsRow != statusHoldsRow else { return }
        if shown, !statusShown { UIView.performWithoutAnimation { layoutIfNeeded() } }
        statusShown = shown
        statusHoldsRow = holdsRow
        attachButton.isUserInteractionEnabled = !shown
        DictationSeat.move {
            self.refreshDoors()
            self.updateHeight()
            self.superview?.layoutIfNeeded()
        }
        DictationSeat.trade(shown ? attachButton : status, for: shown ? status : attachButton)
    }
}
