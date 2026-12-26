import TailscodeCore
import UIKit

extension VideoForgeViewController {
    func syncPrompt() {
        let words = board.recipe.prompt
        box.hint = board.prompt
        guard !promptView.isFirstResponder, box.text != words else { return }
        beforeEnhance = nil
        setPrompt(words)
    }

    func setPrompt(_ words: String) {
        box.text = words
        updateRenderButton()
        frameWords()
    }

    func clearPrompt() {
        Theme.Haptics.tap()
        enhanceOverlay?.requestDismiss()
        beforeEnhance = nil
        setPrompt("")
        runner.describe("")
        promptView.becomeFirstResponder()
    }

    func updateEnhance() {
        box.enhance.apply(
            busy: runner.enhancing, undoing: beforeEnhance != nil, enabled: true,
            helper: runner.helper)
    }

    /// Press once to have the words written out as the caption of the clip, press again to get your
    /// own sentence back. Nothing is rendered on the person's behalf.
    func enhancePressed() {
        Theme.Haptics.tap()
        if let original = beforeEnhance {
            setPrompt(original)
            runner.describe(original)
            beforeEnhance = nil
            updateEnhance()
            return
        }
        let brief = (promptView.text ?? "").trimmed()
        guard !brief.isEmpty, !runner.enhancing else { return }
        lendPen()
        runner.enhance(brief) { [weak self] result in
            guard let self else { return }
            switch result {
            case .success(let written):
                self.beforeEnhance = brief
                self.runner.followWriter(aspect: written.1)
                self.setPrompt(written.0)
                self.takePenBack(toWrite: false)
                self.runner.describe(written.0)
                if let helper = self.runner.helper {
                    self.notice(ImageGenWords.enhancedNotice(helper))
                }
                Theme.Haptics.success()
            case .failure(let failure):
                self.takePenBack(toWrite: true)
                self.notice(self.runner.helper == nil ? ImageGenWords.enhanceMissing : failure.reason)
                Theme.Haptics.warning()
            }
            self.updateEnhance()
        }
        updateEnhance()
    }

    /// Holding the button that renders offers the words written out first — the same card the
    /// image studio and the chat's hold-Send use, answered by the helper on the machine with the
    /// card. Nothing is replaced until the card is taken, and taking it leaves the undo behind.
    @objc func renderHeld(_ gesture: UILongPressGestureRecognizer) {
        let words = (promptView.text ?? "").trimmed()
        guard gesture.state == .began, !runner.isRendering, !words.isEmpty else { return }
        Theme.Haptics.tap()
        enhancement.requestNow(for: words)
        presentEnhanceOverlay(original: words)
    }

    func presentEnhanceOverlay(original: String) {
        enhanceOverlay?.removeFromSuperview()
        let overlay = PromptEnhanceOverlay()
        overlay.delegate = self
        overlay.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(overlay)
        NSLayoutConstraint.activate([
            overlay.topAnchor.constraint(equalTo: room.clearing.topAnchor),
            overlay.leadingAnchor.constraint(equalTo: room.clearing.leadingAnchor),
            overlay.trailingAnchor.constraint(equalTo: room.clearing.trailingAnchor),
            overlay.bottomAnchor.constraint(equalTo: room.clearing.bottomAnchor),
        ])
        enhanceOverlay = overlay
        overlay.render(enhancement.status, original: original)
        view.layoutIfNeeded()
        let origin = renderButton.convert(
            CGPoint(x: renderButton.bounds.midX, y: renderButton.bounds.midY), to: overlay)
        overlay.animateIn(fromButtonCenter: origin)
    }
}

extension VideoForgeViewController: UITextViewDelegate {
    func scrollViewDidScroll(_ scrollView: UIScrollView) { box.shade() }

    func textViewDidChange(_ textView: UITextView) {
        enhanceOverlay?.requestDismiss()
        runner.describe(textView.text ?? "")
        box.wrote()
        updateRenderButton()
        frameWords()
    }
}

extension VideoForgeViewController: PromptEnhanceOverlayDelegate {
    func enhanceOverlay(_ overlay: PromptEnhanceOverlay, didChoose prompt: EnhancedPrompt) {
        let before = (promptView.text ?? "").trimmed()
        Theme.Haptics.success()
        overlay.requestDismiss()
        runner.followWriter(aspect: prompt.aspect)
        setPrompt(prompt.text)
        runner.describe(prompt.text)
        beforeEnhance = before
        if let helper = runner.helper { notice(ImageGenWords.enhancedNotice(helper)) }
        updateEnhance()
    }

    func enhanceOverlay(_ overlay: PromptEnhanceOverlay, didCopy prompt: EnhancedPrompt) {
        UIPasteboard.general.string = prompt.text
        Theme.Haptics.success()
    }

    func enhanceOverlayDidRequestRetry(_ overlay: PromptEnhanceOverlay) {
        Theme.Haptics.tap()
        enhancement.retry()
    }

    func enhanceOverlayDidDismiss(_ overlay: PromptEnhanceOverlay) {
        if enhanceOverlay === overlay { enhanceOverlay = nil }
    }
}
