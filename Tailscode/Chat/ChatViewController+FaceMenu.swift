import CodingAgentKit
import TailscodeCore
import UIKit

extension ChatViewController {
    /// Hangs the chat's menu on the face in its header.
    func configureHeaderFace() {
        headerFaceButton.menu = { [weak self] in self?.faceMenu() }
    }

    /// Everything the chat can do, on the face of whoever is doing it: the turn, then the three
    /// things most often wanted, who answers and how hard, where to go, and the chat itself. The
    /// overflow beside it keeps its own flat list, and both are made of the same verbs.
    func faceMenu() -> UIMenu {
        endTypingForMenu()
        return UIMenu(
            title: faceMenuTitle,
            children: [
                turnRow(),
                quickRow(),
                section([modelMenu(), effortMenu(), agentMenu()]),
                section([goToMenu(), projectMenu(), chatMenu()]),
            ])
    }

    /// Who the face is and what it runs at: "Claude Code · Opus · xhigh".
    private var faceMenuTitle: String {
        let model = viewModel.displayedModel.map { ModelBadge.word(for: $0, in: availableModels) }
        return [headerCrest.name, model, viewModel.displayedEffort].compactMap { $0 }.joined(separator: " · ")
    }

    private func section(_ children: [UIMenuElement?]) -> UIMenu {
        UIMenu(options: .displayInline, children: children.compactMap { $0 })
    }

    private func verb(
        _ title: String, subtitle: String? = nil, _ symbol: String, attributes: UIMenuElement.Attributes = [],
        _ act: @escaping (ChatViewController) -> Void
    ) -> UIAction {
        UIAction(title: title, subtitle: subtitle, image: UIImage(systemName: symbol), attributes: attributes) {
            [weak self] _ in
            guard let self else { return }
            act(self)
        }
    }

    private func key(_ title: String, _ symbol: String, _ action: KeyAction) -> UIAction {
        verb(title, symbol) { _ = $0.performKeyAction(action) }
    }

    /// Stop while the agent works; once it is quiet, the nudges and another go side by side.
    private func turnRow() -> UIMenu {
        if viewModel.isBusy {
            return section([
                viewModel.canAbort
                    ? verb(String(localized: "Stop"), "stop.fill", attributes: .destructive) { $0.composerDidTapStop() }
                    : nil
            ])
        }
        let nudges = ChatNudge.offers(running: false, hasTranscript: !viewModel.state.messages.isEmpty)
            ? ChatNudge.all.map { nudge in verb(nudge.title, nudge.symbol) { $0.sendNudge(nudge) } } : []
        let row = section(nudges + [viewModel.canRegenerate ? regenerateAction() : nil])
        row.preferredElementSize = .medium
        return row
    }

    /// Find, copy and share side by side, one press from the face.
    private func quickRow() -> UIMenu {
        let answered = viewModel.state.messages.contains { $0.role == .assistant && !$0.text.isEmpty }
        let copy = verb(
            String(localized: "Copy Last Answer"), "doc.on.doc", attributes: answered ? [] : .disabled
        ) { _ = $0.performKeyAction(.copyLastAnswer) }
        let row = section([
            verb(String(localized: "Find"), "magnifyingglass") { $0.openFind() }, copy,
            verb(String(localized: "Share"), "square.and.arrow.up") { $0.shareTranscript() },
        ])
        row.preferredElementSize = .medium
        return row
    }
}

extension ChatViewController {
    /// The party's slots with the one in use ticked, then the party and the whole catalog.
    private func modelMenu() -> UIMenu? {
        guard viewModel.supportsModelSelection else { return nil }
        let slots = partyCards().filter { !$0.isHollow && !$0.isAway }.map { card in
            UIAction(title: card.title, subtitle: card.subtitle, state: card.isInUse ? .on : .off) {
                [weak self] _ in self?.takePartySlot(card.slot + 1)
            }
        }
        return UIMenu(
            title: String(localized: "Model"), image: UIImage(systemName: "cpu"),
            children: [
                section(slots),
                section([
                    verb(String(localized: "Open Party"), "square.grid.3x2") { $0.presentParty() },
                    verb(String(localized: "All models…"), "list.bullet") { $0.presentModelPicker() },
                ]),
            ])
    }

    /// The whole ladder, hottest first, each rung saying what it means and has cost here.
    private func effortMenu() -> UIMenu? {
        let options = viewModel.reasoningEffortOptions
        guard viewModel.supportsReasoningEffort, ModelEffort.isOffered(options: options) else { return nil }
        let current = viewModel.displayedEffort
        let rungs = ModelDial.rungs(options: options, model: viewModel.displayedModel?.modelID).map { rung in
            UIAction(
                title: rung.title, subtitle: rung.caption.isEmpty ? nil : rung.caption,
                state: EffortVocabulary.same(rung.level, current) ? .on : .off
            ) { [weak self] _ in self?.setEffortFromDial(rung.level) }
        }
        return UIMenu(
            title: String(localized: "Effort"), image: UIImage(systemName: "flame"), children: rungs)
    }

    private func goalAction() -> UIAction? {
        guard viewModel.supportsGoals else { return nil }
        if let goal = viewModel.goal, goal.isActive {
            return verb(String(localized: "Goal"), subtitle: goal.condition, "target") { $0.presentGoalDetail() }
        }
        return verb(String(localized: "Set a goal"), "target") { $0.presentGoalComposer() }
    }

    /// Chapters and prompts by name, then the steps between them.
    private func goToMenu() -> UIMenu {
        UIMenu(
            title: String(localized: "Go to"), image: UIImage(systemName: "arrow.up.and.down.text.horizontal"),
            children: [
                section([jumpMenuElement()]),
                section([
                    key(String(localized: "Previous Prompt"), "chevron.up", .previousPrompt),
                    key(String(localized: "Next Prompt"), "chevron.down", .nextPrompt),
                ]),
                section([
                    key(String(localized: "Top of the conversation"), "arrow.up.to.line", .scrollTop),
                    verb(String(localized: "Jump to the newest"), "arrow.down.to.line") { $0.jumpToNewest() },
                ]),
            ])
    }

    /// The folder the chat works in: another chat there, its pull request, its changes, its files
    /// and its shell.
    private func projectMenu() -> UIMenu {
        let session = viewModel.sessionSnapshot
        let directory = session.directory
        let children: [UIMenuElement?] = [
            section([newChatAction()]),
            UIAction.openPullRequest(of: session, from: self),
            git?.isRepository == true
                ? verb(
                    String(localized: "Repository"), subtitle: git?.badgeParts.map(\.text).joined(separator: " "),
                    "arrow.trianglehead.branch") { $0.presentGit() } : nil,
            viewModel.supportsFileBrowsing && viewModel.backend is any FileBrowsingBackend
                ? verb(String(localized: "Browse files"), "folder") { $0.presentFileBrowser() } : nil,
            offersTerminal ? terminalAction() : nil,
            viewModel.previewTarget == nil
                ? nil : verb(String(localized: "Preview"), "iphone") { $0.presentPreview() },
            directory.map { path in
                verb(String(localized: "Copy project path"), subtitle: path, "doc.on.doc") {
                    UIPasteboard.general.string = path
                    Theme.Haptics.success()
                    $0.presentToast(String(localized: "Copied"))
                }
            },
        ]
        return UIMenu(
            title: String(localized: "This project"), image: UIImage(systemName: "folder"),
            children: children.compactMap { $0 })
    }

    /// What the agent can be told and who else could be working: its commands and its goal, the
    /// agents it sent out, the Colosseum, a master or a cheaper model to hand the work to, and the
    /// sounds a power-up makes.
    private func agentMenu() -> UIMenu {
        UIMenu(
            title: String(localized: "Agent"), image: UIImage(systemName: "person.3"),
            children: [
                section([commandsMenuElement(), goalAction()]),
                section([
                    subagentsMenuElement(),
                    verb(String(localized: "Open the Colosseum"), AgentsPresenter.symbol) {
                        AgentsPresenter.present(from: $0, out: $0.headerFaceButton)
                    },
                ]),
                masterMenuElement(),
                section([
                    viewModel.supportsDelegate ? handOffAction() : nil,
                    verb(AuraSoundWords.title, "speaker.wave.2") { $0.presentPowerUpSounds() },
                ]),
            ])
    }

    /// The chat as a thing kept, named, measured and ended.
    private func chatMenu() -> UIMenu {
        let measured = contextFill != nil
        let spent = spendReading.value.map { !$0.isEmpty } ?? false
        return UIMenu(
            title: String(localized: "This chat"), image: UIImage(systemName: "bubble.left.and.text.bubble.right"),
            children: [
                section([viewModel.canRename ? renameAction() : nil, saveMenuElement(), marksMenuElement()]),
                section([
                    measured
                        ? verb(String(localized: "Context"), subtitle: contextFill?.badge, "gauge.with.dots.needle.50percent") {
                            $0.presentRange()
                        } : nil,
                    spent
                        ? verb(String(localized: "What it cost"), subtitle: spendReading.value?.badge, "creditcard") {
                            $0.presentSpend()
                        } : nil,
                    usageMenuElement(),
                ]),
                section([
                    verb(String(localized: "Copy transcript"), "doc.on.clipboard") { $0.copyTranscript() },
                    SessionCopy.sessionID(viewModel.session.id),
                ]),
                section([
                    viewModel.canFork ? forkAction() : nil, viewModel.supportsCompaction ? compactAction() : nil,
                    viewModel.canClear ? clearAction() : nil,
                ]),
            ])
    }

    private func newChatAction() -> UIAction {
        verb(
            String(localized: "New chat in same project"), "square.and.pencil"
        ) { $0.startNextChatHere() }
    }

    private func presentPowerUpSounds() {
        let sounds = SoundsViewController()
        sounds.navigationItem.rightBarButtonItem = UIBarButtonItem(
            systemItem: .done, primaryAction: UIAction { [weak sounds] _ in sounds?.dismiss(animated: true) })
        present(UINavigationController(rootViewController: sounds), animated: true)
    }
}
