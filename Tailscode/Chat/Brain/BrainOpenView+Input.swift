import TailscodeCore
import UIKit

extension BrainOpenView {
    /// Three rotors walk the head's steps: the notes the agent said, the errors it hit (fixed and
    /// failed), and every step, each landing on the step's own node and selecting it.
    func installRotors() {
        func rotor(_ name: String, _ keep: @escaping (NeuralStepList.Row) -> Bool) -> UIAccessibilityCustomRotor {
            UIAccessibilityCustomRotor(name: name) { [weak self] predicate in
                guard let self, let model = self.browseModel else { return nil }
                let rows = model.stepList.visibleRows.filter(keep)
                guard !rows.isEmpty else { return nil }
                let current = self.stage.stepID(of: predicate.currentItem.targetElement)
                    ?? model.pinnedStep
                let at = current.flatMap { id in model.stepList.row(id: id)?.index } ?? -1
                let forward = predicate.searchDirection == .next
                let next = forward
                    ? rows.first { $0.index > at } ?? rows.first
                    : rows.last { $0.index < at } ?? rows.last
                guard let next, let element = self.stage.element(forStep: next.id) else { return nil }
                self.browse(.click(next.id, double: false))
                return UIAccessibilityCustomRotorItemResult(targetElement: element, targetRange: nil)
            }
        }
        accessibilityCustomRotors = [
            rotor(Localized.text("Said")) { $0.isSaid },
            rotor(Localized.text("Errors")) { $0.verdict.isError },
            rotor(Localized.text("Steps")) { _ in true },
        ]
    }

    /// A hardware key as the reducer reads it.
    static func map(_ key: UIKey) -> (key: NeuralBrowse.Key, modifiers: NeuralBrowse.Modifiers)? {
        var modifiers: NeuralBrowse.Modifiers = []
        if key.modifierFlags.contains(.control) { modifiers.insert(.control) }
        if key.modifierFlags.contains(.alternate) { modifiers.insert(.alt) }
        if key.modifierFlags.contains(.command) { modifiers.insert(.command) }
        switch key.keyCode {
        case .keyboardUpArrow: return (.up, modifiers)
        case .keyboardDownArrow: return (.down, modifiers)
        case .keyboardLeftArrow: return (.left, modifiers)
        case .keyboardRightArrow: return (.right, modifiers)
        case .keyboardPageUp: return (.pageUp, modifiers)
        case .keyboardPageDown: return (.pageDown, modifiers)
        case .keyboardHome: return (.home, modifiers)
        case .keyboardEnd: return (.end, modifiers)
        case .keyboardReturnOrEnter, .keypadEnter: return (.enter, modifiers)
        case .keyboardSpacebar: return (.space, modifiers)
        case .keyboardEscape: return (.escape, modifiers)
        case .keyboardTab: return (.tab, modifiers)
        default:
            guard let character = key.characters.first, key.characters.count == 1 else { return nil }
            return (.character(character), modifiers)
        }
    }

    /// What a turn's page opens on: the turn in short, at a stage when one was pressed, or the
    /// turn step by step, at a step when one was.
    enum PageStart {
        case short(stage: Int?)
        case steps(focus: String?)
    }

    /// Opens the turn's page over the transcript. The phone's open Ironwit holds no scroller of its
    /// own: this is where a turn is read.
    func presentReader(_ start: PageStart) {
        guard metrics.isPhone, reader == nil, let controller = nearestViewController(),
            controller.presentedViewController == nil
        else { return }
        account.scope = nil
        store?.mutate(turnID) { _ = $0.openWhole() }
        let sheet = BrainReaderViewController(account: account)
        sheet.bar.host = self
        sheet.chips.onZone = { [weak self] zone, solo in self?.browse(.zoneChip(zone, solo: solo)) }
        sheet.chips.onFailed = { [weak self] in self?.browse(.failedToggle) }
        sheet.onLayout = { [weak self] _ in self?.configureReader() }
        sheet.onDismiss = { [weak self] in self?.readerDismissed() }
        sheet.onFolds = { [weak self] in
            guard let self else { return }
            self.setAllLines(open: !self.hasOpenLines)
        }
        sheet.onMode = { [weak self] in self?.readerTurned() }
        sheet.onWrite = { [weak self] in self?.actions?.write() }
        wire(sheet.brief)
        reader = sheet
        account.onFolds = { [weak self] in
            guard let self else { return }
            self.reader?.showFolds(anyOpen: self.hasOpenLines)
        }
        switch start {
        case .short(let stage): sheet.startStage = stage
        case .steps(let focus): sheet.start(atStep: focus)
        }
        refreshAll(fromBrowse: true)
        controller.present(sheet, animated: true)
    }

    private func wire(_ brief: BriefView) {
        brief.onStep = { [weak self] id in self?.reader?.showStep(id) }
        brief.onAsk = { [weak self] in
            guard let self, let reader = self.reader else { return }
            let id = self.turnID
            let actions = self.actions
            reader.dismiss(animated: true) { actions?.goToAsk(id) }
        }
        brief.onAnswer = { [weak self] in
            guard let self, let reader = self.reader else { return }
            let id = self.turnID
            let actions = self.actions
            reader.dismiss(animated: true) { actions?.goToAnswer(id) }
        }
        brief.onCopy = { [weak self] words in self?.copy(words) }
        brief.onReply = { [weak self] words in self?.actions?.quote(words) }
    }

    /// The page went from the turn in short to its steps or back: the steps are drawn by the
    /// chat's own cells, made the first time they are asked for.
    private func readerTurned() {
        guard let reader else { return }
        if reader.showsSteps {
            if account.feed == nil { account.feed = actions?.feed(turnID) }
            configureReader()
        }
        refreshAll(fromBrowse: true)
    }

    /// Brings the page to the turn as it stands: its head, and whichever side of it is showing.
    func refreshReader(model: NeuralBrainModel) {
        guard let reader, let store else { return }
        let list = model.stepList
        let answer = store.answerText(for: turnID)
        let account = model.account(
            answer: answer.isEmpty ? nil : answer, prompt: store.promptText(for: turnID))
        let vitals = account.vitals(now: env.now, lastActivity: env.lastActivity)
        reader.showHead(account.header, vitals: vitals)
        if reader.showsSteps {
            reader.chips.configure(list: list, showsFailed: true)
            reader.bar.configure(list: list, searchOpen: model.browseState.searchOpen)
            return
        }
        reader.brief.show(
            BriefView.Content(
                account: account, vitals: vitals, pane: gistPane, brief: brief(of: model),
                ask: account.askItem.flatMap { model.step(id: $0.stepID) }))
    }

    /// The turn's brief, read again only when the turn or its telling has moved: the page's clock
    /// asks once a second, and a long turn is a walk over every step.
    private func brief(of model: NeuralBrainModel) -> NeuralBrief {
        let stamp = BriefStamp(
            revision: model.revision, steps: model.steps.count, status: model.steps.last?.status,
            outcome: model.turn.outcome, pane: gistPane)
        if let held = heldBrief, held.stamp == stamp { return held.brief }
        let made = NeuralBrief.make(model: model, pane: gistPane)
        heldBrief = (stamp, made)
        return made
    }

    /// The account is set for the sheet's own width, which is its page rather than the row's.
    private func configureReader() {
        guard let store, let reader, reader.showsSteps, reader.viewIfLoaded.map({ $0.bounds.width > 0 }) == true
        else { return }
        let sheetMetrics = NeuralStageMetrics.make(
            width: min(Double(reader.view.bounds.width), NeuralStageMetrics.splitBreakpoint - 1),
            density: metrics.density, input: .touch)
        account.configure(metrics: sheetMetrics)
        lastFilterKey = ""
        account.refresh(prompt: store.promptText(for: turnID), answer: store.answerText(for: turnID))
    }

    private func readerDismissed() {
        reader = nil
        leftReader()
        refreshAll(fromBrowse: true)
    }

    /// The page has gone: the account is put away and the card's list goes back to its start.
    private func leftReader() {
        madeAccount?.scope = nil
        madeAccount?.feed = nil
        madeAccount?.onFolds = nil
        madeAccount?.pageBar = nil
        madeAccount?.showsHeader = true
        heldBrief = nil
        madeAccount?.removeFromSuperview()
        store?.mutate(turnID) { $0.closeWhole() }
    }

    /// The sheet goes with the row that opened it: a turn closed, a cell reused.
    func dismissReader() {
        guard let reader else { return }
        self.reader = nil
        reader.dismiss(animated: false)
        leftReader()
    }

    func showLegend() {
        guard legend == nil, let controller = nearestViewController() else { return }
        let page = BrainLegendViewController()
        page.onDismiss = { [weak self] in
            self?.legend = nil
            self?.store?.mutate(self?.turnID ?? "") { $0.setBrowseLegend(false) }
        }
        page.modalPresentationStyle = .popover
        if let popover = page.popoverPresentationController {
            popover.sourceView = self
            popover.sourceRect = CGRect(x: bounds.midX, y: bounds.midY, width: 1, height: 1)
            popover.permittedArrowDirections = []
            popover.delegate = page
        }
        legend = page
        controller.present(page, animated: true)
    }

    func hideLegend() {
        legend?.dismiss(animated: true)
        legend = nil
    }

    private func nearestViewController() -> UIViewController? {
        var responder: UIResponder? = self
        while let next = responder?.next {
            if let controller = next as? UIViewController { return controller }
            responder = next
        }
        return nil
    }
}
