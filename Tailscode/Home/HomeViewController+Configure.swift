import TailscodeCore
import CodingAgentKit
import UIKit

extension HomeViewController {
    func configureCollectionView() {
        let layout = UICollectionViewCompositionalLayout { [weak self] index, environment in
            let section: NSCollectionLayoutSection
            if let self, let id = self.dataSource?.sectionIdentifier(for: index) {
                switch id {
                case .status: section = Self.plainSection(top: 0, bottom: Theme.Spacing.xs)
                case .glance:
                    section = Self.plainSection(top: Theme.Spacing.s, bottom: Theme.Spacing.m)
                case .alerts, .demoNudge, .proInvitation, .machineNews:
                    section = Self.plainSection(top: 0, bottom: Theme.Spacing.m)
                case .shelfBar:
                    section = Self.plainSection(top: Theme.Spacing.s, bottom: Theme.Spacing.s)
                case .masters:
                    section = Self.plainSection(top: Theme.Spacing.s, bottom: Theme.Spacing.m)
                case .schedule:
                    section = Self.plainSection(top: Theme.Spacing.s, bottom: Theme.Spacing.xs)
                case .asks:
                    section = Self.headedSection(columns: 1, estimatedHeight: 190)
                case .usage:
                    let wide = environment.container.effectiveContentSize.width >= 640
                    section = Self.headedSection(columns: wide ? 2 : 1, estimatedHeight: 150)
                case .needsYou, .working, .pending, .pinned, .review, .saved, .recent:
                    section = Self.bandSection(environment) { [weak self] indexPath in
                        self?.divider(under: indexPath) ?? .words
                    }
                }
            } else {
                section = Self.plainSection(top: 0, bottom: 0)
            }
            if environment.traitCollection.horizontalSizeClass == .regular {
                section.contentInsetsReference = .readableContent
            }
            return section
        }
        collectionView = UICollectionView(frame: view.bounds, collectionViewLayout: layout)
        collectionView.translatesAutoresizingMaskIntoConstraints = false
        collectionView.backgroundColor = .clear
        collectionView.delegate = self
        collectionView.refreshControl = refreshControl
        collectionView.keyboardDismissMode = .interactive
        let dismissTap = UITapGestureRecognizer(target: self, action: #selector(backgroundTapped))
        dismissTap.cancelsTouchesInView = false
        collectionView.addGestureRecognizer(dismissTap)
        refreshControl.addTarget(self, action: #selector(refresh), for: .valueChanged)
        view.addSubview(collectionView)
        collectionBottom = collectionView.bottomAnchor.constraint(equalTo: view.bottomAnchor)
        NSLayoutConstraint.activate([
            collectionView.topAnchor.constraint(equalTo: view.topAnchor),
            collectionBottom,
            collectionView.leadingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.leadingAnchor),
            collectionView.trailingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.trailingAnchor),
        ])
    }

    /// Tapping anywhere outside the composer puts the keyboard away; the tap still reaches
    /// whatever it landed on.
    @objc private func backgroundTapped(_ gesture: UITapGestureRecognizer) {
        guard composerBar.isEditingText else { return }
        view.endEditing(true)
    }

    func configureComposer() {
        composerBar.delegate = self
        configureBar()
        composerBar.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(composerBar)
        composerFloor = composerBar.bottomAnchor.constraint(
            equalTo: view.safeAreaLayoutGuide.bottomAnchor)
        composerRidesKeyboard = composerBar.bottomAnchor.constraint(
            equalTo: view.keyboardTopAnchor)
        NSLayoutConstraint.activate([composerFloor])
        rails.append(ReadableRail(composerBar, in: view))
        if #available(iOS 26.0, *) {
            let edge = UIScrollEdgeElementContainerInteraction()
            edge.scrollView = collectionView
            edge.edge = .bottom
            composerBar.addInteraction(edge)
            collectionView.bottomEdgeEffect.style = .soft
        } else {
            configureComposerScrim()
        }

        configureAccessories()
        view.addSubview(deck)
        NSLayoutConstraint.activate([
            deck.bottomAnchor.constraint(
                equalTo: accessories.topAnchor, constant: -Theme.Spacing.s),
            deck.leadingAnchor.constraint(
                equalTo: view.safeAreaLayoutGuide.leadingAnchor, constant: Theme.Spacing.m),
            deck.trailingAnchor.constraint(
                equalTo: view.safeAreaLayoutGuide.trailingAnchor, constant: -Theme.Spacing.m),
            deck.heightAnchor.constraint(equalToConstant: LaptopDeck.height),
        ])
        deck.isHidden = true
        let deckScrim = UIView()
        deckScrim.translatesAutoresizingMaskIntoConstraints = false
        deckScrim.isUserInteractionEnabled = false
        deckScrim.backgroundColor = Theme.Color.groupedBackground
        view.insertSubview(deckScrim, belowSubview: composerBar)
        NSLayoutConstraint.activate([
            deckScrim.topAnchor.constraint(equalTo: deck.topAnchor, constant: -Theme.Spacing.l),
            deckScrim.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            deckScrim.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            deckScrim.bottomAnchor.constraint(equalTo: view.bottomAnchor),
        ])
        deckScrim.isHidden = true
        deckScrimView = deckScrim

        commandPalette.isHidden = true
        commandPalette.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(commandPalette)
        NSLayoutConstraint.activate([
            commandPalette.bottomAnchor.constraint(
                equalTo: accessories.topAnchor, constant: -Theme.Spacing.xs),
            commandPalette.topAnchor.constraint(
                greaterThanOrEqualTo: view.safeAreaLayoutGuide.topAnchor,
                constant: Theme.Spacing.s
            ).withPriority(.required - 1),
        ])
        rails.append(
            ReadableRail(
                host: view,
                compact: [
                    commandPalette.leadingAnchor.constraint(
                        equalTo: view.safeAreaLayoutGuide.leadingAnchor, constant: Theme.Spacing.l),
                    commandPalette.trailingAnchor.constraint(
                        equalTo: view.safeAreaLayoutGuide.trailingAnchor, constant: -Theme.Spacing.l),
                ],
                regular: [
                    commandPalette.leadingAnchor.constraint(
                        equalTo: view.readableContentGuide.leadingAnchor, constant: Theme.Spacing.l),
                    commandPalette.trailingAnchor.constraint(
                        equalTo: view.readableContentGuide.trailingAnchor, constant: -Theme.Spacing.l),
                ]))
        configureOrb()
    }

    /// Before iOS 26 there is no scroll edge effect, so the board ran on, sharp, under the box and
    /// the home indicator. Canvas fading in above the box and solid below it stands in for the soft
    /// edge iOS 26 draws there.
    private func configureComposerScrim() {
        composerScrim.translatesAutoresizingMaskIntoConstraints = false
        view.insertSubview(composerScrim, belowSubview: composerBar)
        NSLayoutConstraint.activate([
            composerScrim.topAnchor.constraint(equalTo: composerBar.topAnchor, constant: -Theme.Spacing.l),
            composerScrim.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            composerScrim.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            composerScrim.bottomAnchor.constraint(equalTo: view.bottomAnchor),
        ])
    }

    /// The three things that float in the gap between the board and the box, in one stack so they
    /// can never land on top of each other: what failed, what is offered, what is in hand. Each
    /// hides itself, and a stack with nothing in it takes no room at all — the bar's own floor
    /// never moves.
    private func configureAccessories() {
        accessories.axis = .vertical
        accessories.spacing = Theme.Spacing.xs
        accessories.translatesAutoresizingMaskIntoConstraints = false
        failureCard.isHidden = true
        suggestions.isHidden = true
        attachmentStrip.isHidden = true
        [failureCard, suggestions, attachmentStrip].forEach(accessories.addArrangedSubview)
        configureSettingPills()
        view.addSubview(accessories)
        NSLayoutConstraint.activate([
            accessories.bottomAnchor.constraint(
                equalTo: composerBar.topAnchor, constant: -Theme.Spacing.xs),
        ])
        rails.append(ReadableRail(accessories, in: view))
        FloatingVideoRoom.keep(above: accessories.topAnchor, in: self)
        attachmentStrip.onRemove = { [weak self] id in
            guard let self else { return }
            for gone in self.attachments where gone.id == id { UploadLauncher.drop(gone, on: self.composerBackend) }
            self.attachments.removeAll { $0.id == id }
            Theme.Haptics.tap()
            self.refreshAttachments()
        }
        attachmentStrip.onRemovePaste = { [weak self] id in
            Theme.Haptics.tap()
            self?.removeComposePaste(id)
        }
        attachmentStrip.onOpenPaste = { [weak self] id in self?.readComposePaste(id) }
        attachmentStrip.onStudio = { [weak self] attachment, errand in
            guard let self else { return }
            StudioCourier.carry(attached: attachment, for: errand, over: self) { [weak self] in self?.toast($0) }
        }
        attachmentStrip.onClearCarry = { [weak self] in
            guard let self else { return }
            self.composeCarry = nil
            Theme.Haptics.tap()
            self.refreshAttachments()
        }
        failureCard.onFix = { [weak self] in self?.applyFix() }
        failureCard.onDismiss = { [weak self] in
            Theme.Haptics.tap()
            self?.dismissFailure()
        }
        enhancement.onStatusChange = { [weak self] status in
            self?.handleEnhancementStatus(status)
        }
        view.addInteraction(UIDropInteraction(delegate: self))
    }

    /// What a press on a setting over the box does in the lanes that make something, each the same walk its
    /// studio answers.
    private func configureSettingPills() {
        let videoChips = composerBar.pills.video, imageChips = composerBar.pills.image
        videoChips.onPick = { [weak self] field, id in
            ForgeRunner.shared.pick(field, id: id)
            Theme.Haptics.selection()
        }
        videoChips.onOpen = { [weak self] in
            Theme.Haptics.tap()
            self?.presentVideo()
        }
        imageChips.onWalk = { field in
            Theme.Haptics.selection()
            ImageStudio.shared.advance(field)
        }
        imageChips.onEngine = { engine in
            Theme.Haptics.selection()
            ImageStudio.shared.choose(engine: engine)
        }
        imageChips.onAspect = { aspect in
            Theme.Haptics.selection()
            ImageStudio.shared.choose(aspect: aspect)
        }
        imageChips.onSize = { size in
            Theme.Haptics.selection()
            ImageStudio.shared.choose(size: size)
        }
        imageChips.onDetail = { detail in
            Theme.Haptics.selection()
            ImageStudio.shared.choose(detail: detail)
        }
        imageChips.onOpen = { [weak self] in
            Theme.Haptics.tap()
            self?.presentImage()
        }
    }

    /// The composer follows the keyboard only while this screen is the one being typed into.
    ///
    /// `keyboardLayoutGuide` tracks the keyboard whether or not its own view controller is on
    /// screen, so a chat popped with its keyboard still up handed Home a guide sitting halfway up
    /// the display — and the docked bar was drawn there, floating in the middle of the screen, for
    /// as long as the dismissal took. Home has exactly one text field, so the rule is simple: the
    /// bar rests at the bottom edge, and takes the keyboard's word for where it goes only from the
    /// moment its own composer starts being typed into until this screen goes away.
    ///
    /// The floor is the safe area's bottom, which is exactly where `KeyboardTopGuide` rests with no
    /// keyboard up. Adopting it is therefore a change of authority rather than a change of
    /// position, and the bar neither hops nor spends the first tap climbing out from under the
    /// home indicator.
    func composerFollowsKeyboard(_ follows: Bool) {
        guard composerRidesKeyboard.isActive != follows else { return }
        if follows {
            composerFloor.isActive = false
            composerRidesKeyboard.isActive = true
        } else {
            composerRidesKeyboard.isActive = false
            composerFloor.isActive = true
        }
    }

    private func configureOrb() {
        agentsOrb.onPress = { [weak self] in self?.presentAgents(out: self?.agentsOrb) }
        barWindow.onPress = { [weak self] in self?.presentAgents(out: self?.barWindow.glimpse) }
        barWindow.onMenu = { [weak self] in self?.barWindowMenu() ?? UIMenu() }
        barWindow.onTouch = { [weak self] isDown in
            guard let self, isDown else { return AgentsPresenter.forget() }
            AgentsPresenter.prepare(from: self, out: self.barWindow.glimpse)
        }
        composerBar.onAuraChanged = { [weak self] in self?.applyOrbState() }
        NotificationCenter.default.addObserver(
            self, selector: #selector(boardCoverChanged(_:)), name: AgentsPresenter.boardCoverDidChange,
            object: nil)
    }

    /// The Colosseum hides Home whole, so Home rests under it in this window and nowhere else.
    @objc private func boardCoverChanged(_ note: Notification) {
        guard let scene = note.object as? UIWindowScene, scene === view.window?.windowScene,
            let covered = note.userInfo?["covered"] as? Bool
        else { return }
        setUnderColosseum(covered)
    }

    /// The orb reads the same board the list draws: what this device is streaming first-hand
    /// wins, the listing's own working flag counts, and every unreachable server rests one quiet
    /// weight on the body.
    func applyOrbState() {
        let presence = SessionActivity.shared.presenceSummary()
        var kinds = viewModel.entries.map { PresenceSignal.kind(presence: presence[$0.session.id] ?? .unobserved, session: $0.session) }
        kinds += viewModel.unreachable.map { _ in ActivityKind.offline }
        let signal = PresenceSignal.aggregate(kinds, ultracode: composerBar.auraIsActive)
        agentsSignal = signal
        agentsOrb.update(signal: signal)
        barWindow.update(signal: signal)
    }

    private static func plainSection(top: CGFloat, bottom: CGFloat) -> NSCollectionLayoutSection {
        let item = NSCollectionLayoutItem(
            layoutSize: .init(widthDimension: .fractionalWidth(1), heightDimension: .estimated(72)))
        let group = NSCollectionLayoutGroup.vertical(
            layoutSize: .init(widthDimension: .fractionalWidth(1), heightDimension: .estimated(72)),
            subitems: [item])
        let section = NSCollectionLayoutSection(group: group)
        section.contentInsets = NSDirectionalEdgeInsets(
            top: top, leading: Theme.Spacing.l, bottom: bottom, trailing: Theme.Spacing.l)
        return section
    }

    /// A section of whole cards under a label — the questions waiting on the person, the account's
    /// quota — rather than rows sharing a surface.
    private static func headedSection(columns: Int, estimatedHeight: CGFloat) -> NSCollectionLayoutSection {
        let item = NSCollectionLayoutItem(
            layoutSize: .init(
                widthDimension: .fractionalWidth(1 / CGFloat(columns)),
                heightDimension: .estimated(estimatedHeight)))
        let group = NSCollectionLayoutGroup.horizontal(
            layoutSize: .init(widthDimension: .fractionalWidth(1), heightDimension: .estimated(estimatedHeight)),
            repeatingSubitem: item, count: columns)
        group.interItemSpacing = .fixed(Theme.Spacing.m)
        let section = NSCollectionLayoutSection(group: group)
        section.interGroupSpacing = Theme.Spacing.m
        section.contentInsets = NSDirectionalEdgeInsets(
            top: Theme.Spacing.xs, leading: Theme.Spacing.l, bottom: Theme.Spacing.xl,
            trailing: Theme.Spacing.l)
        section.boundarySupplementaryItems = [
            NSCollectionLayoutBoundarySupplementaryItem(
                layoutSize: .init(widthDimension: .fractionalWidth(1), heightDimension: .estimated(30)),
                elementKind: UICollectionView.elementKindSectionHeader, alignment: .top)
        ]
        return section
    }

    /// The line under a row of a band: from where its words begin, across the card under a foot, or
    /// none between a lead and the peers that stand under it.
    private enum Divider { case words, whole, hidden }

    private func divider(under indexPath: IndexPath) -> Divider {
        let next = IndexPath(item: indexPath.item + 1, section: indexPath.section)
        if dataSource.itemIdentifier(for: next)?.peerLine != nil { return .hidden }
        if case .more = dataSource.itemIdentifier(for: indexPath) { return .whole }
        return .words
    }

    /// A band is one grouped list: the rows of one kind of attention, sharing a surface, with the
    /// separator starting where the text does so the state tiles read as one column.
    private static func bandSection(
        _ environment: NSCollectionLayoutEnvironment, divider: @escaping (IndexPath) -> Divider
    ) -> NSCollectionLayoutSection {
        var configuration = UICollectionLayoutListConfiguration.themed(.insetGrouped)
        configuration.headerMode = .supplementary
        configuration.backgroundColor = .clear
        let inset = ChatRowContentView.textInset(for: environment.traitCollection)
        configuration.itemSeparatorHandler = { indexPath, separators in
            var out = separators
            let line = divider(indexPath)
            if line == .hidden { out.bottomSeparatorVisibility = .hidden }
            out.bottomSeparatorInsets = NSDirectionalEdgeInsets(
                top: 0, leading: line == .whole ? 0 : inset, bottom: 0, trailing: 0)
            return out
        }
        let section = NSCollectionLayoutSection.list(using: configuration, layoutEnvironment: environment)
        section.contentInsets = NSDirectionalEdgeInsets(
            top: 0, leading: Theme.Spacing.l, bottom: Theme.Spacing.xl, trailing: Theme.Spacing.l)
        return section
    }

    func configureDataSource() {
        let statusCell = UICollectionView.CellRegistration<HomeStatusCell, HomeStatusCard> {
            cell, _, card in cell.configure(card)
        }
        let glanceCell = UICollectionView.CellRegistration<HomeGlanceCell, QuotaGlanceCard> {
            cell, _, card in cell.configure(card)
        }
        let shelfBarCell = UICollectionView.CellRegistration<HomeShelfBarCell, HomeShelfBarCard> {
            [weak self] cell, _, card in
            cell.configure(card)
            cell.onPick = { [weak self] picked in
                HomeShelfPeek.current = HomeShelfPeek.current == picked ? .none : picked
                self?.applySnapshot()
            }
        }
        let alertCell = UICollectionView.CellRegistration<ServerAlertCell, ServerAlertCard> {
            [weak self] cell, _, card in
            cell.configure(card)
            cell.onAction = { [weak self] action in
                guard action == .retry else { return ReachDoors.open(action) }
                Task { await self?.load(.user) }
            }
            cell.onHelp = { [weak self] in self?.presentReachHelp(card.reading) }
        }
        let scheduleCell = UICollectionView.CellRegistration<ScheduleLineCell, ScheduleLineCard> {
            cell, _, card in cell.configure(card)
        }
        let newsCell = UICollectionView.CellRegistration<MachineNewsCell, MachineNewsCard> {
            [weak self] cell, _, card in
            cell.configure(card)
            cell.onPrimary = { MachineDesk.shared.answer(card.news, primary: true) }
            cell.onSecondary = { MachineDesk.shared.answer(card.news, primary: false) }
            cell.onShare = { [weak self] text, source in self?.shareCommand(text, from: source) }
        }
        let mastersCell = UICollectionView.CellRegistration<MasterShelfCell, MasterShelfCard> {
            [weak self] cell, _, card in
            cell.configure(card)
            cell.onOpen = { [weak self] row in self?.openMaster(row) }
            cell.onAll = { [weak self] in self?.pushMasters() }
            cell.onNew = { [weak self] source in
                guard let self else { return }
                MasterRouter.newMaster(from: self, sourceView: source)
            }
        }
        let demoNudgeCell = UICollectionView.CellRegistration<DemoNudgeCell, DemoNudgeCard> {
            [weak self] cell, _, _ in
            cell.onSetUp = { [weak self] in self?.presentSetup() }
            cell.onNotNow = { [weak self] in self?.dismissDemoNudge() }
        }
        let proInvitationCell = UICollectionView.CellRegistration<ProInvitationCell, ProInvitationCard> {
            [weak self] cell, _, card in
            cell.configure(card)
            cell.onAccept = { [weak self] in
                if let notice = card.notice { self?.acceptProNotice(notice) } else { self?.acceptProInvitation() }
            }
            cell.onNotNow = { [weak self] in
                if let notice = card.notice { self?.setAsideProNotice(notice) } else { self?.declineProInvitation() }
            }
        }
        let chatCell = UICollectionView.CellRegistration<ChatRowCell, ChatRowCard> {
            cell, _, card in
            Self.dress(cell, facts: card.facts, attention: card.band == .needsYou)
        }
        let askCell = UICollectionView.CellRegistration<AskCardCell, AskCard> {
            [weak self] cell, _, card in
            cell.configure(card)
            cell.onOpen = { [weak self] in self?.openChat(for: card.entry) }
        }
        let quotaCell = UICollectionView.CellRegistration<QuotaCardCell, QuotaCard> {
            cell, _, card in cell.configure(card)
        }
        let savedCell = UICollectionView.CellRegistration<ChatRowCell, SavedCard> {
            cell, _, card in
            Self.dress(cell, facts: card.facts, attention: false)
        }
        let moreCell = UICollectionView.CellRegistration<ChatRowCell, HomeMoreCard> {
            cell, _, card in Self.dress(cell, foot: card.foot)
        }
        let peerCell = UICollectionView.CellRegistration<ChatRowCell, HomePeerCard> {
            cell, _, card in Self.dress(cell, line: .peer(card.facts, closes: card.closes), attention: card.band == .needsYou)
        }
        let peerFootCell = UICollectionView.CellRegistration<ChatRowCell, HomePeerFootCard> {
            cell, _, card in Self.dress(cell, line: .foot(card.foot), attention: card.band == .needsYou)
        }
        let placeholderCell = UICollectionView.CellRegistration<RecentPlaceholderCell, Int> {
            _, _, _ in
        }

        dataSource = UICollectionViewDiffableDataSource(collectionView: collectionView) {
            [weak self] collectionView, indexPath, listed in
            let item = self?.boardItems[listed] ?? listed
            switch item {
            case .status(let card):
                return collectionView.dequeueConfiguredReusableCell(
                    using: statusCell, for: indexPath, item: card)
            case .glance(let card):
                return collectionView.dequeueConfiguredReusableCell(
                    using: glanceCell, for: indexPath, item: card)
            case .alert(let card):
                return collectionView.dequeueConfiguredReusableCell(
                    using: alertCell, for: indexPath, item: card)
            case .demoNudge(let card):
                return collectionView.dequeueConfiguredReusableCell(
                    using: demoNudgeCell, for: indexPath, item: card)
            case .schedule(let card):
                return collectionView.dequeueConfiguredReusableCell(
                    using: scheduleCell, for: indexPath, item: card)
            case .machineNews(let card):
                return collectionView.dequeueConfiguredReusableCell(
                    using: newsCell, for: indexPath, item: card)
            case .shelfBar(let card):
                return collectionView.dequeueConfiguredReusableCell(
                    using: shelfBarCell, for: indexPath, item: card)
            case .masters(let card):
                return collectionView.dequeueConfiguredReusableCell(
                    using: mastersCell, for: indexPath, item: card)
            case .proInvitation(let card):
                return collectionView.dequeueConfiguredReusableCell(
                    using: proInvitationCell, for: indexPath, item: card)
            case .chat(let card):
                return collectionView.dequeueConfiguredReusableCell(
                    using: chatCell, for: indexPath, item: card)
            case .ask(let card):
                return collectionView.dequeueConfiguredReusableCell(
                    using: askCell, for: indexPath, item: card)
            case .quota(let card):
                return collectionView.dequeueConfiguredReusableCell(
                    using: quotaCell, for: indexPath, item: card)
            case .saved(let card):
                return collectionView.dequeueConfiguredReusableCell(
                    using: savedCell, for: indexPath, item: card)
            case .more(let card):
                return collectionView.dequeueConfiguredReusableCell(
                    using: moreCell, for: indexPath, item: card)
            case .peer(let card):
                return collectionView.dequeueConfiguredReusableCell(
                    using: peerCell, for: indexPath, item: card)
            case .peerFoot(let card):
                return collectionView.dequeueConfiguredReusableCell(
                    using: peerFootCell, for: indexPath, item: card)
            case .placeholder(let index):
                return collectionView.dequeueConfiguredReusableCell(
                    using: placeholderCell, for: indexPath, item: index)
            }
        }

        let header = UICollectionView.SupplementaryRegistration<HomeHeaderView>(
            elementKind: UICollectionView.elementKindSectionHeader
        ) { [weak self] view, _, indexPath in
            self?.configureHeader(view, at: indexPath)
        }
        dataSource.supplementaryViewProvider = { collectionView, _, indexPath in
            collectionView.dequeueConfiguredReusableSupplementary(using: header, for: indexPath)
        }
    }
}

extension HomeViewController {
    /// A band's heading says how many it holds and what can be done to all of them, which are
    /// facts about the band rather than about any one row: a supplementary view is not
    /// reconfigured with the items, so every pass that changes the board says it again.
    fileprivate func configureHeader(_ view: HomeHeaderView, at indexPath: IndexPath) {
        guard let section = dataSource.sectionIdentifier(for: indexPath.section) else { return }
        let count = collectionView.numberOfItems(inSection: indexPath.section)
        let reading = bandReadings[section]
        switch section {
        case .needsYou, .asks:
            view.configure(title: String(localized: "Needs you"), count: reading?.total ?? count, needsYou: true)
        case .working:
            view.configure(
                title: String(localized: "Working"), count: reading?.total ?? count,
                fold: fold(.working))
        case .pending:
            view.configure(
                title: String(localized: "Pending"), count: reading?.total ?? count,
                icon: ActivityKind.pending(picksUp: true).icon, fold: fold(.pending))
        case .pinned:
            view.configure(
                title: String(localized: "Pinned"), count: reading?.total ?? count,
                fold: fold(.pinned))
        case .review:
            view.configure(
                title: String(localized: "In review"), count: reading?.total ?? count,
                fold: fold(.review))
        case .saved:
            view.configure(
                title: String(localized: "Saved"), count: reading?.fresh, fold: fold(.saved),
                actionTitle: String(localized: "See all")
            ) { [weak self] in
                self?.pushSaved()
            }
        case .recent:
            view.configure(
                title: String(localized: "Recent"), count: reading?.fresh,
                fold: reading == nil ? nil : fold(.recent),
                door: reading == nil
                    ? nil
                    : HomeHeaderView.Door(
                        symbol: "magnifyingglass", label: String(localized: "Search chats")
                    ) { [weak self] in
                        self?.pushChats()
                    },
                actionTitle: hasNews ? String(localized: "Mark read") : nil,
                actionLabel: String(localized: "Mark all as read")
            ) { [weak self] in
                self?.markEverythingRead()
            }
        case .usage:
            view.configure(
                title: String(localized: "Usage"), actionTitle: String(localized: "Details")
            ) { [weak self] in
                self?.pushUsage()
            }
        case .status, .schedule, .machineNews, .shelfBar, .masters, .glance, .alerts, .demoNudge, .proInvitation:
            break
        }
    }

    private func fold(_ section: SessionSection) -> HomeHeaderView.Fold {
        HomeHeaderView.Fold(isShut: HomeFolds.shut().contains(section)) { [weak self] in
            self?.toggleFold(section)
        }
    }

    func refreshVisibleHeaders() {
        let kind = UICollectionView.elementKindSectionHeader
        for indexPath in collectionView.indexPathsForVisibleSupplementaryElements(ofKind: kind) {
            guard let view = collectionView.supplementaryView(forElementKind: kind, at: indexPath)
                as? HomeHeaderView
            else { continue }
            configureHeader(view, at: indexPath)
        }
    }
}
