import TailscodeCore
import CodingAgentKit
import UIKit

extension ChatViewController {
    func configureFAB() {
        fab.configuration = fabConfiguration(reading: JumpReading.read(
            rowsNow: 0, rowsAtDeparture: nil, needsYou: false))
        fab.accessibilityLabel = JumpReading.read(
            rowsNow: 0, rowsAtDeparture: nil, needsYou: false).spoken
        fab.translatesAutoresizingMaskIntoConstraints = false
        setFABPresence(false)
        fab.addTarget(self, action: #selector(fabTapped), for: .touchUpInside)
        view.addSubview(fab)
        let sides = (
            leading: fab.leadingAnchor.constraint(
                equalTo: view.safeAreaLayoutGuide.leadingAnchor, constant: Theme.Spacing.l),
            trailing: fab.trailingAnchor.constraint(
                equalTo: view.safeAreaLayoutGuide.trailingAnchor, constant: -Theme.Spacing.l))
        fabSideConstraints = sides
        NotificationCenter.default.addObserver(
            self, selector: #selector(handReachDidChange), name: HandReach.didChange, object: nil)
        NSLayoutConstraint.activate([
            sides.trailing,
            fab.bottomAnchor.constraint(
                equalTo: composerAccessories.topAnchor, constant: -Self.fabClearance),
            fab.widthAnchor.constraint(greaterThanOrEqualToConstant: 44),
            fab.heightAnchor.constraint(greaterThanOrEqualToConstant: 44),
        ])
    }

    /// The jump control waits on the side of the window a thumb reaches. A window sharing a screen
    /// held sideways meets the glass on one side only, and when that is the side the conversation
    /// starts on the control crosses to it; everywhere else it keeps the trailing corner.
    func placeFABForHands() {
        guard let sides = fabSideConstraints, view.window != nil else { return }
        let leading = HandReach.primarySide(for: view) == .leading
        guard sides.leading.isActive != leading else { return }
        NSLayoutConstraint.deactivate([leading ? sides.trailing : sides.leading])
        NSLayoutConstraint.activate([leading ? sides.leading : sides.trailing])
    }

    @objc private func handReachDidChange() {
        view.setNeedsLayout()
        collectionView.visibleCells.forEach { $0.setNeedsLayout() }
    }

    /// How far the jump control stands above the facts row, or the composer when the row has
    /// nothing to say, so it never covers a chip.
    private static let fabClearance: CGFloat = 10

    /// Whether the jump control is up. It is never hidden and its view's alpha never reaches zero:
    /// it is a glass button, and either change makes UIKit walk the glass's whole subtree to tell it
    /// it went out of sight, about twenty milliseconds on the main thread each time the reader
    /// crossed the bottom of the page. It fades by its layer and stops taking touches instead.
    private func setFABPresence(_ shown: Bool) {
        fabShown = shown
        fab.isUserInteractionEnabled = shown
        fab.accessibilityElementsHidden = !shown
        if !shown, fab.layer.opacity != 0, fab.layer.animationKeys() == nil { fab.layer.opacity = 0 }
    }

    private func fabConfiguration(reading: JumpReading) -> UIButton.Configuration {
        var config = Theme.Glass.buttonConfiguration()
        config.cornerStyle = .capsule
        let glyph = UIImage(
            systemName: "chevron.down",
            withConfiguration: UIImage.SymbolConfiguration(pointSize: 14, weight: .bold))
        config.image = reading.tone == .quiet
            ? glyph : glyph?.withTintColor(reading.tone.color, renderingMode: .alwaysOriginal)
        config.baseForegroundColor = Theme.Color.label
        if let label = reading.label {
            var title = AttributedString(label)
            title.font = Theme.Ramp.font(ChatChrome.chipRole)
            config.attributedTitle = title
            config.imagePadding = CGFloat(ChatChrome.chip(on: .touch).iconGap)
            config.contentInsets = NSDirectionalEdgeInsets(
                top: 0, leading: Theme.Spacing.m, bottom: 0, trailing: Theme.Spacing.m)
        }
        return config
    }

    /// What the jump control says: a bare arrow when the reader is simply up the page, and a
    /// capsule with words when something waits at the end or rows arrived while they were away.
    private func refreshJumpReading() {
        let reading = JumpReading.read(
            rowsNow: orderedIDs.count, rowsAtDeparture: rowsAtDeparture,
            needsYou: pendingPermission != nil || pendingQuestion != nil)
        guard reading != shownJump else { return }
        shownJump = reading
        fab.configuration = fabConfiguration(reading: reading)
        fab.accessibilityLabel = reading.spoken
    }

    /// The header holds the conversation's name for the whole of a turn, with the one status line
    /// under it: what is happening is a second line, never a replacement for the name.
    func configureNavTitleView() {
        navTitleLabel.font = UIFontMetrics(forTextStyle: .headline).scaledFont(
            for: .systemFont(ofSize: 17, weight: .semibold))
        navTitleLabel.adjustsFontForContentSizeCategory = true
        navTitleLabel.textColor = Theme.Color.label
        navTitleLabel.textAlignment = .center
        navTitleLabel.lineBreakMode = .byTruncatingTail
        navTitleLabel.text = title
        navTitleLabel.isAccessibilityElement = false
        navStatusLabel.font = Theme.Ramp.font(.panelDetail)
        navStatusLabel.adjustsFontForContentSizeCategory = true
        navStatusLabel.textColor = Theme.Color.secondaryLabel
        navStatusLabel.lineBreakMode = .byTruncatingTail
        navStatusRow.addArrangedSubview(navBadge)
        navStatusRow.addArrangedSubview(navStatusLabel)
        navStatusRow.axis = .horizontal
        navStatusRow.spacing = Theme.Spacing.xs
        navStatusRow.alignment = .center
        navStatusRow.isHidden = true
        navTitleStack.addArrangedSubview(navTitleLabel)
        navTitleStack.addArrangedSubview(navStatusRow)
        navTitleStack.axis = .vertical
        navTitleStack.alignment = .center
        navTitleStack.spacing = 0
        navTitleStack.isAccessibilityElement = true
        navTitleStack.accessibilityTraits = .header
        navTitleRow.addArrangedSubview(navTitleStack)
        for row in [navTitleRow, floatingTitle] {
            row.axis = .horizontal
            row.alignment = .center
            row.spacing = Theme.Spacing.s
        }
        let leastTitle = navTitleStack.widthAnchor.constraint(greaterThanOrEqualToConstant: 72)
        leastTitle.priority = UILayoutPriority(770)
        leastTitle.isActive = true
        configureHeaderFace()
        installHorizonSuns()
        placeTitle(spoken: UIAccessibility.isVoiceOverRunning || UIAccessibility.isSwitchControlRunning)
        refreshNavAccessibility()
    }

    /// The suns stand behind the middle of the title, on the bar's lower edge: half a bar below
    /// the title's own middle, wherever the title's height puts its foot. A phone's bar has no
    /// stretch of its own to give them, its two ends being buttons, and the title's ink reads
    /// on a sun as it reads on the sand.
    private func installHorizonSuns() {
        horizonSuns.translatesAutoresizingMaskIntoConstraints = false
        navTitleStack.insertSubview(horizonSuns, at: 0)
        NSLayoutConstraint.activate([
            horizonSuns.centerXAnchor.constraint(equalTo: navTitleStack.centerXAnchor),
            horizonSuns.bottomAnchor.constraint(equalTo: navTitleStack.centerYAnchor, constant: 22),
        ])
    }

    /// The header's face acts out what the status line says: the turn's work while it runs, a
    /// celebration or a wince as it ends, and a doze once the chat has nothing to say.
    func wearHeaderFace(_ facts: StatusFacts) {
        headerFaceState.read(facts, now: Date())
        showHeaderFace()
    }

    /// The header's face in the aura of the chat's effort, ultracode's the moment the draft
    /// summons it.
    func showHeaderFace() {
        let crest = headerCrest
        headerFaceButton.accessibilityLabel = crest.name
        headerFace.show(
            crest, icon: headerFaceState.icon, settled: headerFaceState.settled, seed: viewModel.session.id,
            finishedAt: headerFaceState.finishedAt)
    }

    /// Who the header's face is: the chat's agent, thinking with the model it answers with now, in
    /// the aura of the effort its last message went out at.
    var headerCrest: AgentCrest {
        let model = viewModel.displayedModel
        return AgentCrest.read(
            viewModel.sessionSnapshot, agent: viewModel.backend.agentType, model: model?.modelID,
            providerID: model?.providerID, effort: viewModel.sentEffort)
    }

    func refreshNavAccessibility() {
        navTitleStack.accessibilityLabel = navTitleLabel.text
        navTitleStack.accessibilityValue = navStatusRow.isHidden ? nil : navStatusLabel.text
    }
}

extension ChatViewController {
    @objc private func fabTapped() { jumpToNewest() }

    func jumpToNewest() {
        bringReadingHome(felt: false)
        userScrolledUp = false
        scrollToBottom(animated: true)
        Theme.Haptics.tap()
    }

    func syncFAB() {
        let show = !isNearBottom() && orderedIDs.count > 1
        if show {
            if rowsAtDeparture == nil { rowsAtDeparture = orderedIDs.count }
        } else {
            rowsAtDeparture = nil
        }
        refreshJumpReading()
        guard fabShown != show else { return }
        setFABPresence(show)
        guard !UIAccessibility.isReduceMotionEnabled else {
            fab.layer.opacity = show ? 1 : 0
            fab.transform = fabTransform(scale: 1)
            return
        }
        if show {
            fab.layer.opacity = 0
            fab.transform = fabTransform(scale: 0.6)
            UIView.animate(
                withDuration: 0.3, delay: 0, usingSpringWithDamping: 0.7, initialSpringVelocity: 0.5
            ) {
                self.fab.layer.opacity = 1
                self.fab.transform = self.fabTransform(scale: 1)
            }
        } else {
            UIView.animate(withDuration: 0.15) {
                self.fab.layer.opacity = 0
                self.fab.transform = self.fabTransform(scale: 0.6)
            }
        }
    }
}

extension ChatViewController {
    /// The nav status states the same facts as the desktop status bands — phase, running tool,
    /// clock — derived through the shared `StatusFacts` rather than a private phase guess. The
    /// richer iOS wording for the busy line still comes from `liveLine`, but the phase and
    /// color are the facts'.
    /// - Parameter messagesMoved: whether the transcript itself changed. When it did not — a
    ///   redraw of what this device is holding — the two readings that walk every message in the
    ///   conversation would return exactly what they returned last time, at the same cost.
    /// The status line of a lead whose own turn is over while its peers go on: "Opus · 3 peers
    /// working", or "2 peers wait for you" in the warning tone.
    private var peerHeader: (words: String, waits: Bool)? {
        let runs = viewModel.trackedSubagents.compactMap(\.peer)
        guard let words = PeerReading.header(lead: leadWord, runs: runs) else { return nil }
        return (words, runs.contains { $0.state == .waitsForPerson })
    }

    func updateNavStatus(
        for state: ConversationState, messagesMoved: Bool = true, facts given: StatusFacts? = nil
    ) {
        turnStartedAt = StatusFacts.turnStart(in: state)
        if messagesMoved, given == nil { refreshTranscriptFill(state) }
        let facts = given ?? makeFacts(state)
        wearHeaderFace(facts)
        refreshFacePanel()
        refreshBarVerbs()
        updateContextChip(range: facts.range)
        updateRangeChips(facts.range)
        rangeSheet?.refresh()
        updateSpendChip()
        updateChaptersChip()
        updateBackgroundChip(for: facts)
        refreshAgentsChip()
        var text: String?
        var color = Theme.Color.secondaryLabel
        switch facts.phase {
        case .idle, .offline, .connecting:
            text = nil
        case .working:
            text = ChatViewModel.liveLine(for: state)
        case .background(let tasks):
            text = ActivityKind.inBackground(tasks: tasks).title
        case .stalled(let tasks):
            text = ActivityKind.stalled(tasks: tasks).title
        case .compacting:
            text = String(localized: "Compacting…")
        case .awaitingApproval:
            text = ChatViewModel.liveLine(for: state)
            color = Theme.Color.warning
        case .awaitingAnswer:
            text = String(localized: "Waiting for your answer")
            color = Theme.Color.warning
        case .reconnecting:
            text = String(localized: "Reconnecting…")
            color = Theme.Color.warning
        case .failed:
            text = nil
        }
        if let phase = text, facts.queued > 0 {
            text = phase + " · " + ActivityKind.queued(facts.queued).bandWord
        }
        if text == nil, let peers = peerHeader {
            text = peers.words
            if peers.waits { color = Theme.Color.warning }
        }
        guard let text else {
            navBadge.activity = nil
            navStatusRow.isHidden = true
            navStatusLabel.text = nil
            refreshNavAccessibility()
            turnStartedAt = nil
            elapsedTicker?.cancel()
            elapsedTicker = nil
            lastStatusPhaseText = ""
            return
        }
        if viewModel.isBusy, elapsedTicker == nil {
            elapsedTicker = Task { [weak self] in
                while !Task.isCancelled {
                    try? await Task.sleep(for: .seconds(1))
                    guard let self else { return }
                    if !self.isCovered { self.renderNavStatus() }
                }
            }
        }
        navStatusRow.isHidden = false
        navBadge.activity = facts.activity
        if lastStatusPhaseText != text {
            lastStatusPhaseText = text
            UIView.transition(
                with: navStatusLabel, duration: 0.2, options: .transitionCrossDissolve
            ) {
                self.navStatusLabel.textColor = color
                self.renderNavStatus()
            }
        } else {
            navStatusLabel.textColor = color
            renderNavStatus()
        }
    }

    /// The transcript's own size and what it has cost, read again because the messages moved.
    func refreshTranscriptFill(_ state: ConversationState) {
        countedMessages = state.messages.count
        transcriptFill = ContextFill.read(
            messages: state.messages, sessionModel: viewModel.session.model,
            sessionProvider: viewModel.session.modelProviderID, catalog: availableModels)
        spendReading.note(messages: state.messages, for: viewModel.session.id)
        refreshDeviceNotice()
    }
}

extension ChatViewController {
    private func renderNavStatus() {
        refreshBrainCells()
        facePanel?.tick(turnClock)
        guard !lastStatusPhaseText.isEmpty else { return }
        guard let started = turnStartedAt else {
            setNavStatusText(lastStatusPhaseText)
            return
        }
        let elapsed = Date().timeIntervalSince(started)
        setNavStatusText(
            elapsed >= 3 ? "\(lastStatusPhaseText) · \(Elapsed.running(elapsed))" : lastStatusPhaseText)
    }

    private func setNavStatusText(_ text: String) {
        guard navStatusLabel.text != text else { return }
        navStatusLabel.text = text
        refreshNavAccessibility()
    }
}

extension ChatViewController {
    func updateNavControls() {
        applyBarItems()
        refreshAttachmentGating()
        refreshDial()
        composer.ultracodeEffort = viewModel.currentEffort
        composer.ultracodeInFlight = viewModel.ultracodeInFlight
        showHeaderFace()
    }
}
