import CodingAgentKit
import TailscodeCore
import UIKit

extension ChatViewController {
    /// Hangs the chat's panel on the face in its header.
    func configureHeaderFace() {
        headerFaceButton.onOpen = { [weak self] in self?.openFacePanel() }
        headerFaceButton.onSlide = { [weak self] touch in self?.facePanel.map { $0.slide(to: touch.location(in: $0)) } }
        headerFaceButton.onLift = { [weak self] in self?.facePanel?.lift() }
        headerFaceButton.onLose = { [weak self] in self?.facePanel?.leave() }
    }

    /// Everything the chat can do, poured out of the face of whoever is doing it. A side bar's own overflow keeps a
    /// flat list, and both are made of the same verbs.
    ///
    /// It hangs in the window and not in the navigation stack: a stack goes back on a swipe anywhere in it, and a finger
    /// sliding along the beats is one.
    func openFacePanel() {
        guard facePanel == nil, presentedViewController == nil, let host = view.window else { return }
        Theme.Haptics.land(strength: 0.45)
        endTypingForMenu()
        let panel = dressFacePanel(in: host)
        panel.onClose = { [weak self] in
            self?.headerFaceButton.panel = nil
            self?.readyFacePanel()
        }
        headerFaceButton.panel = panel
        panel.tick(turnClock)
        panel.pour()
    }

    /// The panel as this chat's own, hung in its window and still out of sight unless it is on its way out.
    private func dressFacePanel(in host: UIWindow) -> FacePanelView {
        let panel = ChatSpares.facePanel(for: headerFaceButton)
        panel.hang(in: host)
        panel.belong(to: headerFaceButton, reading: facePanelReading, verbs: facePanelVerbs)
        return panel
    }

    /// Has the panel stand ready behind the chat for a press that may come, a step to a turn of the run loop: said and
    /// laid out there, it is only shown by the press, which it would otherwise hold for four frames.
    func readyFacePanel() {
        guard !headerFaceButton.isReadying, facePanel == nil else { return }
        headerFaceButton.isReadying = true
        DispatchQueue.main.asyncAfter(deadline: .now() + .milliseconds(700)) { [weak self] in
            self?.headerFaceButton.isReadying = false
            self.map { chat in RunLoopTurn.whenStill(over: chat) { [weak chat] in chat?.standFacePanelReady() } }
        }
    }

    private func standFacePanelReady() {
        guard facePanel == nil, presentedViewController == nil, let host = view.window, headerFaceButton.window != nil,
            !headerSlide.isAway, UIApplication.shared.applicationState != .background
        else { return }
        if ChatSpares.makeFacePanel() {
            return RunLoopTurn.whenStill(over: self) { [weak self] in self?.standFacePanelReady() }
        }
        guard ChatSpares.isFacePanelIdle else { return }
        headerFaceButton.readiedWhileBusy = viewModel.isBusy
        let panel = dressFacePanel(in: host)
        RunLoopTurn.whenStill(over: self) { [weak panel] in
            if let panel, panel.isAway { panel.layoutIfNeeded() }
        }
    }

    /// What hangs from the face while it is open.
    var facePanel: FacePanelView? { headerFaceButton.panel }

    /// Leaves nothing over the screen that comes after the chat.
    func putAwayWhatHangs() {
        endTransformation()
        ChatSpares.releaseFacePanel(of: headerFaceButton)
    }

    /// Says the chat as it is now on the panel that hangs from its face, while one does. One that stands ready is told
    /// between turns and once as a turn begins, never at every token of it.
    func refreshFacePanel() {
        if let facePanel { return facePanel.show(facePanelReading) }
        if !viewModel.isBusy || headerFaceButton.readiedWhileBusy != true { readyFacePanel() }
    }

    /// How long the turn has run, once it has run long enough to say.
    var turnClock: String? {
        turnStartedAt.map { Date().timeIntervalSince($0) }.flatMap { $0 >= 3 ? Elapsed.running($0) : nil }
    }

    private var facePanelReading: FacePanelReading {
        let messages = viewModel.state.messages
        var reading = FacePanelReading()
        reading.turn = FacePanelReading.turn(
            isBusy: viewModel.isBusy, canStop: viewModel.canAbort, hasWork: viewModel.stoppableWork != nil,
            nudges: ChatNudge.offers(running: viewModel.isBusy, hasTranscript: !messages.isEmpty) ? ChatNudge.all.map(\.id) : [],
            canRegenerate: viewModel.canRegenerate)
        reading.hasAnswer = messages.contains { $0.role == .assistant && !$0.text.isEmpty }
        reading.mind.agent = headerCrest.name
        if viewModel.supportsModelSelection || viewModel.supportsReasoningEffort {
            reading.mind.model = modelBar.content.model
            reading.mind.details = [modelBar.content.window.map(ModelBarView.holds), modelBar.content.server].compactMap { $0 }
        }
        reading.mind.hasParty = viewModel.supportsModelSelection && !partySlots.isEmpty
        let work = lastWork
        reading.mind.pulse = work.flatMap { TurnPulse.read($0.turn, line: $0.line(), kept: ChatSpares.shownPulse(on: headerFaceButton)) }
        reading.mind.face = work?.face
        reading.mind.gauges = facePanelGauges
        reading.facts = facePanelFacts
        return reading
    }

    private var spendBadge: String? { spendReading.value.flatMap { $0.isEmpty ? nil : $0.badge } }

    /// What the chat has filled, what it has not committed and what its plan has spent, or its price where no plan is
    /// measured.
    private var facePanelGauges: [FacePanelReading.Gauge] {
        let window = PlanWindow.tightest(
            of: rangeQuotas, model: viewModel.displayedModel?.modelID, selection: viewModel.displayedModel)
        let plan = window.map(FacePanelReading.Gauge.plan)
            ?? spendBadge.map { FacePanelReading.Gauge(.spend, name: String(localized: "What it cost"), figure: [.init(text: $0)]) }
        return [contextFill.map(FacePanelReading.Gauge.context), git.flatMap(FacePanelReading.Gauge.changes), plan].compactMap { $0 }
    }

    /// The newest turn that did any work, from the brains the transcript drew, or read here where it draws rows.
    private var lastWork: NeuralBrainModel? {
        if let id = brain.store.latestTurnID, let model = brain.store.model(for: id), !model.steps.isEmpty { return model }
        let state = viewModel.state
        let asked = state.messages.lastIndex { $0.role == .user } ?? 0
        return NeuralTurns.partition(messages: Array(state.messages[asked...]), running: state.status == .running)
            .last { !$0.steps.isEmpty }.map { NeuralBrainModel(turn: $0) }
    }

    /// Brings the turn into view with the step's card open in its brain, or the step's own row where the chat draws rows.
    private func goTo(_ beat: TurnPulse.Beat?) {
        guard let turn = lastWork?.turn.id, let beat = beat ?? lastWork.flatMap({ TurnPulse.read($0.turn, line: $0.line()) })?.beats.last
        else { return }
        Theme.Haptics.tap()
        let card = NeuralOpenPolicy.rowID(turnID: turn)
        guard brain.isActive, dataSource.snapshot().indexOfItem(card) != nil else {
            return revealInTranscript(id: beat.id, messageID: beat.messageID)
        }
        brain.store.mutate(turn) { if $0.pinnedStep != beat.id { $0.togglePin(beat.id) } }
        if brain.store.isOpen(turn) { render(lastRenderedState ?? viewModel.state) } else { toggleBrain(turn) }
        userScrolledUp = true
        scrollTo(id: card)
    }

    /// One live fact for each place: the folder, who is out or what is pursued, where the last prompt was, and what the
    /// chat has cost.
    private var facePanelFacts: [FacePanelReading.Place: String] {
        var facts: [FacePanelReading.Place: String] = [:]
        facts[.project] = viewModel.sessionSnapshot.directory.map { ($0 as NSString).lastPathComponent }
        let live = viewModel.liveSubagentCount
        if live > 0 {
            facts[.agent] = String(localized: "\(live) agents working")
        } else if let goal = viewModel.goal, goal.isActive {
            facts[.agent] = goal.condition
        } else if !viewModel.composerCommands.isEmpty {
            facts[.agent] = String(localized: "Commands (\(viewModel.composerCommands.count))")
        }
        facts[.goTo] = ChapterReading.fact(chapters: chapterSource.count, compactions: compactionCount)
            ?? viewModel.state.messages.last { $0.role == .user && !$0.text.isEmpty }.map { String($0.text.prefix(60)) }
        facts[.chat] = facePanelGauges.contains { $0.kind == .spend } ? contextFill?.badge : spendBadge ?? contextFill?.badge
        return facts
    }

    private var facePanelVerbs: FacePanelView.Verbs {
        FacePanelView.Verbs(
            turn: { [weak self] verb in self?.take(verb) },
            step: { [weak self] beat in self?.goTo(beat) },
            gauge: { [weak self] kind in
                switch kind {
                case .context, .plan: self?.presentRange()
                case .changes: self?.presentGit()
                case .spend: self?.presentSpend()
                }
            },
            find: { [weak self] in self?.openFind() },
            copy: { [weak self] in _ = self?.performKeyAction(.copyLastAnswer) },
            share: { [weak self] in self?.shareTranscript() },
            models: { [weak self] in self?.modelMenu() ?? [] },
            catalog: { [weak self] in self?.presentModelPicker() },
            place: { [weak self] place in
                guard let self else { return [] }
                switch place {
                case .project: return projectMenu()
                case .agent: return agentMenu()
                case .goTo: return goToMenu()
                case .chat: return chatMenu()
                }
            })
    }

    private func take(_ verb: FacePanelReading.Turn) {
        switch verb {
        case .stop: composerDidTapStop()
        case .stopWork: stopBackgroundWork()
        case .nudge(let id): ChatNudge.all.first { $0.id == id }.map(sendNudge)
        case .regenerate:
            Theme.Haptics.tap()
            viewModel.regenerate()
        }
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
}

extension ChatViewController {
    private var partySlots: [PartyCard] { partyCards().filter { !$0.isHollow && !$0.isAway } }

    /// The party's slots with the one in use ticked, then the whole catalog. A slot leaves the panel open, because
    /// what it changes is read off the card; the catalog is a page of its own.
    private func modelMenu() -> [UIMenuElement] {
        guard viewModel.supportsModelSelection else { return [] }
        let slots = partySlots.map { card in
            UIAction(title: card.title, subtitle: card.subtitle, state: card.isInUse ? .on : .off) {
                [weak self] _ in self?.takePartySlot(card.slot + 1)
            }
        }
        let all = verb(String(localized: "All models…"), "list.bullet") { $0.presentModelPicker() }
        return [section(slots), section([all.telling { [weak self] in self?.facePanel?.close() }])]
    }

    private func goalAction() -> UIAction? {
        guard viewModel.supportsGoals else { return nil }
        if let goal = viewModel.goal, goal.isActive {
            return verb(String(localized: "Goal"), subtitle: goal.condition, "target") { $0.presentGoalDetail() }
        }
        return verb(String(localized: "Set a goal"), "target") { $0.presentGoalComposer() }
    }

    /// Chapters and prompts by name, then the steps between them.
    private func goToMenu() -> [UIMenuElement] {
        [
            section([jumpMenuElement()]),
            section([
                key(String(localized: "Previous Prompt"), "chevron.up", .previousPrompt),
                key(String(localized: "Next Prompt"), "chevron.down", .nextPrompt),
            ]),
            section([
                key(String(localized: "Top of the conversation"), "arrow.up.to.line", .scrollTop),
                verb(String(localized: "Jump to the newest"), "arrow.down.to.line") { $0.jumpToNewest() },
            ]),
        ]
    }

    /// The folder the chat works in: another chat there, its pull request, its changes, its files
    /// and its shell.
    private func projectMenu() -> [UIMenuElement] {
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
        return children.compactMap { $0 }
    }

    /// What the agent can be told and who else could be working: its commands and its goal, the
    /// agents it sent out, the Colosseum, a master or a cheaper model to hand the work to, and
    /// how its power shows.
    private func agentMenu() -> [UIMenuElement] {
        [
            section([commandsMenuElement(), goalAction(), barIsNarrow ? callController.menuAction() : nil]),
            section([
                subagentsMenuElement(),
                verb(String(localized: "Open the Colosseum"), AgentsPresenter.symbol) {
                    AgentsPresenter.present(from: $0, out: $0.headerFaceButton)
                },
            ]),
            masterMenuElement(),
            section([
                viewModel.supportsDelegate ? handOffAction() : nil,
                verb(PowerBoard.Words.title, "flame") { $0.presentPowerLevels() },
            ]),
        ]
    }

    /// The chat as a thing kept, named, measured and ended.
    private func chatMenu() -> [UIMenuElement] {
        let measured = contextFill != nil
        let spent = spendReading.value.map { !$0.isEmpty } ?? false
        return [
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
            section([BarPillMenu.editAction { [weak self] in self?.editBar() }]),
        ]
    }

    private func newChatAction() -> UIAction {
        verb(
            String(localized: "New chat in same project"), "square.and.pencil"
        ) { $0.startNextChatHere() }
    }

    private func presentPowerLevels() {
        let page = PowerLevelsViewController()
        page.navigationItem.rightBarButtonItem = UIBarButtonItem(
            systemItem: .done, primaryAction: UIAction { [weak page] _ in page?.dismiss(animated: true) })
        present(UINavigationController(rootViewController: page), animated: true)
    }
}
