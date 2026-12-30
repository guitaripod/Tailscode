import TailscodeCore
import UIKit

/// The words, and the button that sends them.
extension ImageStudioViewController {
    /// A small box for the avoid list, because a phone has nowhere to keep a second field open
    /// under the composer without taking the picture's room.
    func presentAvoid() {
        let alert = UIAlertController(
            title: ImageGenWords.avoidTitle, message: ImageGenWords.avoidHint,
            preferredStyle: .alert)
        alert.addTextField { field in
            field.text = self.slot.negative
            field.placeholder = ImageGenWords.avoidPlaceholder
            field.autocapitalizationType = .none
            field.clearButtonMode = .whileEditing
        }
        alert.addAction(UIAlertAction(title: ImageGenWords.cancelTitle, style: .cancel))
        alert.addAction(
            UIAlertAction(title: ImageGenWords.applyTitle, style: .default) { [weak self] _ in
                self?.studio.setNegative(alert.textFields?.first?.text ?? "")
            })
        present(alert, animated: true)
    }

    /// With words in the box the button asks for a picture, whatever is out already: a render is stopped
    /// from under the stage it is on, so a press meant for one more can never end the one before it.
    /// With none it has nothing to send, and while a picture is on its way it says so and turns.
    func updateRenderButton() {
        let isWaiting = studio.isPainting && !hasWords
        let cost = isWaiting ? nil : studio.cost()
        renderButton.say(
            isWaiting
                ? slot.paintsInCloud ? CloudWords.paintingButton : ImageGenProgress(stage: .painting).line
                : ImageGenWords.renderTitle(mode: slot.mode),
            symbol: ImageGenEntryPoint.symbol,
            note: cost.map { StudioGoButton.Note(short: CloudWords.uses($0.uses), long: CloudWords.uses($0.uses, of: $0.left)) },
            isBusy: isWaiting || studio.isAsking, isReady: canRender)
        renderButton.isEnabled = rewriting == nil && !studio.isAsking
        renderButton.accessibilityHint = ImageGenJobWords.severalHint
    }

    /// Whether the words in the box are somebody's to send: there are some, and they are not being
    /// written over.
    var canRender: Bool { rewriting == nil && hasWords }

    var hasWords: Bool { !(promptView.text ?? "").trimmed().isEmpty }

    /// With nothing to send yet the button asks for the words rather than doing nothing.
    func renderTapped() {
        guard !hasWords, rewriting == nil else { return render(1) }
        Theme.Haptics.tap()
        promptView.becomeFirstResponder()
    }

    func render(_ count: Int) {
        let words = (promptView.text ?? "").trimmed()
        guard canRender else { return }
        view.endEditing(true)
        studio.rememberDraft(promptView.text ?? "")
        studio.submit(prompt: words, count: count)
        shelf.rack.setOpen(false)
        holdFocus()
    }

    /// The same words painted by the computer and by the cloud, one picture each.
    func renderOnBoth() {
        let words = (promptView.text ?? "").trimmed()
        guard canRender else { return }
        view.endEditing(true)
        studio.rememberDraft(promptView.text ?? "")
        studio.submitToBoth(prompt: words)
        shelf.rack.setOpen(false)
        holdFocus()
    }

    /// Has the box say what the brief does, where the brief was changed by something other than typing:
    /// it was sent and is empty, or a render was stopped and its words are back.
    func followBrief() {
        guard rewriting == nil, box.text != slot.promptDraft else { return }
        beforeEnhance = nil
        setPrompt(slot.promptDraft)
    }

    /// Whether the empty box offers the words of what is on the stage.
    var canRecallStage: Bool {
        guard !hasWords, rewriting == nil, desk.refusal == nil else { return false }
        return desk.canRecallStage(hasWords: desk.exhibit.map(studio.hasWords) ?? false)
    }

    /// Puts the words of what is on the stage back in the box, with the keyboard up to change them.
    private func recallStage() {
        switch desk.stage {
        case .failed(let job, _):
            recall(job.ask)
            promptView.becomeFirstResponder()
        case .showing(let exhibit):
            Theme.Haptics.selection()
            studio.recall(exhibit) { [weak self] in
                self?.takeWords()
                self?.promptView.becomeFirstResponder()
            }
        case .empty, .making: break
        }
    }

    /// What holding the button offers: several of the same words at once, what each would cost, and
    /// the brief written out first.
    func renderMenu() -> UIMenu {
        UIMenu(children: [
            UIDeferredMenuElement.uncached { [weak self] complete in
                complete(self?.renderRows() ?? [])
            }
        ])
    }

    private func renderRows() -> [UIMenuElement] {
        let several = ImageGenJobWords.severalCounts.map { count in
            UIAction(
                title: ImageGenJobWords.several(count), subtitle: studio.estimate(count: count),
                image: UIImage(systemName: count > 2 ? "square.grid.2x2" : "rectangle.split.2x1")
            ) { [weak self] _ in self?.render(count) }
        }
        let enhance = UIAction(
            title: ImageGenWords.enhanceTitle,
            subtitle: studio.helper.map(ImageGenWords.enhanceHint) ?? ImageGenWords.enhanceLookingHint,
            image: UIImage(systemName: "wand.and.stars")
        ) { [weak self] _ in self?.enhancePressed() }
        let both = UIAction(
            title: CloudWords.oneFromEach, subtitle: studio.bothDetail,
            image: UIImage(systemName: CloudWords.oneFromEachSymbol)
        ) { [weak self] _ in self?.renderOnBoth() }
        return [
            UIMenu(title: studio.estimateLine, options: .displayInline, children: several),
            UIMenu(options: .displayInline, children: studio.offersBoth ? [both] : []),
            UIMenu(options: .displayInline, children: [enhance]),
        ]
    }

    /// Empties the box and leaves the keyboard up, so the next brief starts at once.
    func clearPrompt() {
        Theme.Haptics.tap()
        let wasWriting = rewriting != nil
        rewriting = nil
        beforeEnhance = nil
        setPrompt("")
        studio.rememberDraft("")
        if wasWriting { studio.dismissRewrite() }
        updateChips()
        updateChrome()
        updateEnhance()
        promptView.becomeFirstResponder()
    }

    /// Puts words in the box that nobody typed there.
    func setPrompt(_ words: String) {
        box.text = words
        updateRenderButton()
        frameWords()
    }

    /// Has an empty stage go over from its starters to the frame, or back, once the box has words or has none.
    func frameWords() {
        guard hasWords != framedWords, case .empty = desk.stage else { return }
        renderStage()
    }
}

/// The brief written out by the helper, in the box where the words are.
extension ImageStudioViewController {
    func updateEnhance() {
        box.enhance.apply(
            busy: studio.enhancing, undoing: beforeEnhance != nil, enabled: hasWords || rewriting != nil,
            helper: studio.helper, stops: rewriting != nil,
            isWanted: ImageGenBrief.isThin(promptView.text ?? ""), recalling: canRecallStage)
    }

    /// Press once to have the brief written out, and again, while it is being written or after, to
    /// have your own sentence back.
    func enhancePressed() {
        if canRecallStage { return recallStage() }
        Theme.Haptics.tap()
        if rewriting != nil { return giveBackTyped() }
        if let original = beforeEnhance {
            beforeEnhance = nil
            setPrompt(original)
            studio.rememberDraft(original)
            updateEnhance()
            updateChips()
            return
        }
        let brief = promptView.text ?? ""
        guard !studio.enhancing else { return }
        guard !brief.trimmed().isEmpty else {
            promptView.becomeFirstResponder()
            return
        }
        rewriting = brief
        lendPen()
        studio.enhance(brief)
        updateEnhance()
        updateRenderButton()
    }

    /// Follows the paragraph as it is written: it grows in the box itself, over words that are kept
    /// until it is done, and takes their place only when it is whole.
    func followRewrite() {
        guard let typed = rewriting else { return updateEnhance() }
        guard let draft = studio.draft else {
            if !studio.enhancing { settleRewrite(on: typed) }
            return updateEnhance()
        }
        if draft.isWriting {
            guard !draft.written.isEmpty, draft.written != promptView.text else { return }
            setPrompt(draft.written)
            box.showEnd()
            return updateEnhance()
        }
        guard draft.isUsable else {
            settleRewrite(on: typed)
            studio.dismissRewrite()
            if case .failed(let reason) = draft.phase { notice(reason) }
            Theme.Haptics.warning()
            return
        }
        settleRewrite(on: draft.written)
        beforeEnhance = typed
        studio.rememberDraft(draft.written)
        studio.followWriter(aspect: draft.aspect)
        studio.dismissRewrite()
        notice(ImageGenWords.enhancedNotice(draft.helper))
        Theme.Haptics.success()
        updateEnhance()
        updateChips()
    }

    /// Takes the pen back from the helper and leaves these words in the box.
    private func settleRewrite(on words: String) {
        let isTyped = words == rewriting
        rewriting = nil
        setPrompt(words)
        takePenBack(toWrite: isTyped)
    }

    /// Ends a rewrite nobody is waiting for any more, with the typed sentence where it was.
    func giveBackTyped() {
        guard let typed = rewriting else { return }
        settleRewrite(on: typed)
        studio.dismissRewrite()
        updateEnhance()
    }
}

extension ImageStudioViewController: UITextViewDelegate {
    /// While the helper is writing, the box is its own: a key pressed then would land in the middle of
    /// a paragraph that is about to be replaced by the next word of it.
    func textView(
        _ textView: UITextView, shouldChangeTextIn range: NSRange, replacementText text: String
    ) -> Bool { rewriting == nil }

    /// Nor does a press on it bring the keyboard up under the helper.
    func textViewShouldBeginEditing(_ textView: UITextView) -> Bool { rewriting == nil }

    func scrollViewDidScroll(_ scrollView: UIScrollView) { box.shade() }

    func textViewDidChange(_ textView: UITextView) {
        if (textView.text ?? "").isEmpty { beforeEnhance = nil }
        studio.rememberDraft(textView.text ?? "")
        box.wrote()
        updateRenderButton()
        frameWords()
        updateEnhance()
        updateChrome()
        updateChips()
    }
}

/// What the next render starts from: the slot beside the words, wearing the last picture handed in.
extension ImageStudioViewController {
    func configureStartFrom() {
        startFrom.menu = UIMenu(children: [
            UIDeferredMenuElement.uncached { [weak self] complete in
                guard let self else { return complete([]) }
                complete(self.intake.rows(holding: self.slot.references))
            }
        ])
        frames.onReady = { [weak self] in self?.updateStartFrom() }
    }

    func updateStartFrom() {
        let last = slot.references.last
        let count = slot.references.count
        startFrom.wear(
            last.flatMap { frames.picture(of: $0, in: library) },
            symbol: last == nil ? StudioStartSlot.empty : "photo", holding: count)
        if count > 1 { intake.warm(slot.references) }
        startFrom.accessibilityLabel = last.map(ImageGenWords.referenceHint) ?? ImageGenWords.attachTitle
        startFrom.accessibilityValue = count > 1 ? ImageGenWords.attachedCount(count) : nil
        startFrom.accessibilityHint = count == 0 ? ImageGenWords.attachHint : ImageGenWords.attachMoreHint
    }
}
