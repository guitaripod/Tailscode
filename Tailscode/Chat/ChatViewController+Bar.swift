import CodingAgentKit
import MidgarCore
import TailscodeCore
import UIKit

/// The pills over a chat's box, which are the person's to choose: the readings that show themselves when they
/// have something to say, the buttons that do one thing, and words of their own.
extension ChatViewController {
    func configureBar() {
        arrangeBar()
        NotificationCenter.default.addObserver(
            self, selector: #selector(barChanged), name: ComposerBarStore.didChange, object: nil)
        NotificationCenter.default.addObserver(
            self, selector: #selector(barStandingChanged), name: SavedChatStore.didChange, object: nil)
    }

    @objc private func barChanged() { arrangeBar() }

    @objc private func barStandingChanged() { refreshBarVerbs() }

    /// Stands the bar as it is kept: every reading in its place whether or not it has anything to say yet, and a
    /// pill made for each of the rest.
    private func arrangeBar() {
        let readings = barReadings
        let items = ComposerBarStore.bar(on: .chat).shown(on: .chat)
        barVerbs = []
        let chips = items.map { item in
            let chip: ChatChip
            if let reading = item.button.flatMap({ readings[$0] }) {
                chip = reading
                chip.isIconOnly = item.isIcon
            } else {
                chip = .bar(item)
                chip.addAction(
                    UIAction { [weak self, weak chip] _ in chip.map { self?.press(item, on: $0) } }, for: .touchUpInside)
                barVerbs.append((item, chip))
            }
            chip.menu = BarPillMenu.menu(for: item.id, on: .chat) { [weak self] in self?.editBar() }
            return chip
        }
        factsRow.arrange(chips, tail: barEditChip)
        refreshBarVerbs()
        factsRow.refresh()
        syncFactsScrim()
    }

    private var barReadings: [BarButton: ChatChip] {
        [
            .preview: previewChip, .agents: agentsChip, .background: backgroundChip, .goal: goalChip,
            .context: contextChip, .wall: wallChip, .cache: cacheChip, .spend: spendChip, .git: gitChip,
            .chapters: chaptersChip,
        ]
    }

    /// Whether a button stands on this chat's bar, and whether a press would do anything now.
    private enum BarStand {
        case ready, dimmed, away
    }

    /// Says each button's standing again. It is asked at every token of an answer, so a bar with no buttons costs
    /// nothing and the rest write only what changed.
    func refreshBarVerbs() {
        guard !barVerbs.isEmpty else { return }
        var moved = false
        for (item, chip) in barVerbs {
            let stand = item.button.map(stand(of:)) ?? .ready
            if chip.isHidden != (stand == .away) {
                chip.isHidden = stand == .away
                moved = true
            }
            chip.isDimmed = stand == .dimmed
        }
        if let keep = barVerbs.first(where: { $0.item.button == .keep })?.chip { wearSaved(on: keep) }
        guard moved else { return }
        factsRow.refresh()
        syncFactsScrim()
    }

    private func wearSaved(on chip: ChatChip) {
        let isSaved = SavedChatStore.contains(profileID: viewModel.contextID, sessionID: viewModel.session.id)
        guard chip.isSelected != isSaved || chip.accessibilityValue == nil else { return }
        chip.isSelected = isSaved
        chip.accessibilityValue = isSaved ? Localized.text("Saved") : ""
        chip.setSymbol(isSaved ? "bookmark.fill" : "bookmark", tone: isSaved ? .live : .quiet)
    }

    private func stand(of button: BarButton) -> BarStand {
        let isSpoken = !viewModel.state.messages.isEmpty
        func offered(_ isOffered: Bool, _ canPress: Bool = true) -> BarStand {
            isOffered ? canPress ? .ready : .dimmed : .away
        }
        switch button {
        case .status, .resume: return offered(true, isSpoken && !viewModel.isBusy)
        case .again: return offered(true, viewModel.canRegenerate)
        case .photos: return offered(viewModel.canAttachImages)
        case .camera: return offered(viewModel.canAttachImages && UIImagePickerController.isSourceTypeAvailable(.camera))
        case .file: return offered(viewModel.canAttachFiles)
        case .commands: return offered(true, !viewModel.composerCommands.isEmpty)
        case .copyAnswer, .find, .share, .newest, .top, .lastPrompt: return offered(true, isSpoken)
        case .files: return offered(viewModel.supportsFileBrowsing && viewModel.backend is any FileBrowsingBackend)
        case .terminal: return offered(offersTerminal)
        case .compact: return offered(viewModel.supportsCompaction, isSpoken)
        case .setGoal: return offered(viewModel.supportsGoals)
        case .call: return offered(callController.isOffered)
        case .fork: return offered(viewModel.canFork, isSpoken)
        case .handOff: return offered(viewModel.supportsDelegate)
        case .askLater: return offered(asksLater)
        case .pullRequest: return offered(PullRequestFace(viewModel.sessionSnapshot)?.link != nil)
        default: return .ready
        }
    }

    private func press(_ item: BarItem, on chip: ChatChip) {
        guard !chip.isDimmed else { return }
        MidgarLog.info("bar: \(item.button?.rawValue ?? "words") pressed in session=\(viewModel.session.id)", category: .ui)
        guard let button = item.button else {
            return item.sends ? say(item.title) : write(item.title)
        }
        switch button {
        case .status: sendNudge(.status)
        case .resume: sendNudge(.resume)
        case .again:
            Theme.Haptics.tap()
            viewModel.regenerate()
        case .photos: presentPhotoPicker()
        case .camera: presentCamera()
        case .file: presentDocumentPicker()
        case .paste: pasteFromBar()
        case .commands: presentCommandCatalog()
        case .copyAnswer: _ = performKeyAction(.copyLastAnswer)
        case .find: openFind()
        case .share: shareTranscript()
        case .files: presentFileBrowser()
        case .terminal: presentTerminal()
        case .compact: presentCompactPreflight()
        case .setGoal: viewModel.goal?.isActive == true ? presentGoalDetail() : presentGoalComposer()
        case .call: callController.press()
        case .keep: toggleSaved()
        case .archive: toggleArchivedFromHere()
        case .fork: forkConversation()
        case .newChat: startNextChatHere()
        case .handOff: handOff(goal: "")
        case .askLater: askLater(text: composer.currentText, sessionID: nil)
        case .pullRequest:
            guard let link = PullRequestFace(viewModel.sessionSnapshot)?.link else { return }
            Theme.Haptics.tap()
            WebLink.open(link, from: self)
        case .newest: jumpToNewest()
        case .top: _ = performKeyAction(.scrollTop)
        case .lastPrompt: _ = performKeyAction(.previousPrompt)
        case .colosseum: AgentsPresenter.present(from: self, out: chip)
        default: break
        }
    }

    /// The person's own words, sent as they would be from the box, a command as the command it is. What is in the
    /// box, and anything clipped to it, stays there.
    private func say(_ words: String) {
        let kept = composer.currentText
        defer { if !kept.isEmpty, composer.currentText != kept { composer.setDraft(kept, focus: false) } }
        switch SlashDispatch.decide(
            text: words, commands: viewModel.composerCommands, supportsCompaction: viewModel.supportsCompaction,
            resolvesFromPromptText: viewModel.resolvesCommandsFromPromptText, supportsDesign: viewModel.supportsDesign,
            supportsDelegate: viewModel.supportsDelegate)
        {
        case .compactPreflight(let instruction): presentCompactPreflight(instruction: instruction)
        case .designPreflight(let request): presentDesignPreflight(request: request)
        case .delegatePreflight(let goal): handOff(goal: goal)
        case .run(let command, let arguments): runServerCommand(command, arguments: arguments)
        case .plainText:
            Theme.Haptics.send()
            userScrolledUp = false
            animateNextRender = true
            viewModel.send(words, model: nil, effort: nil, attachments: [])
        }
    }

    /// Puts words in the box where the caret is, to be read and finished before they leave.
    private func write(_ words: String) {
        Theme.Haptics.tap()
        composer.insertText(words)
        composer.focus()
    }

    /// What the clipboard holds: pictures and files beside the box, words in it.
    private func pasteFromBar() {
        let pasteboard = UIPasteboard.general
        if canAttachAnything, PhoneClipboard.holdsThings(pasteboard) { return pasteThingsFromClipboard() }
        guard pasteboard.hasStrings, let words = pasteboard.string, !words.isEmpty else {
            Theme.Haptics.warning()
            presentToast(String(localized: "The clipboard holds nothing to send."))
            return
        }
        if PasteFold.folds(words) { return composerDidPasteLargeText(words) }
        write(words)
    }

    func editBar() { BarEditorViewController.present(.chat, from: self) }

    /// Counts a short message for the editor to offer as a pill. The demo world's are nobody's habit.
    func noteOftenSaid(_ words: String) {
        guard !ConnectionController.shared.isDemoMode else { return }
        OftenSaid.note(words)
    }
}
