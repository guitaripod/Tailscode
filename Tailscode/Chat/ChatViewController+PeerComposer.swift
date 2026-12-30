import CodingAgentKit
import MidgarCore
import TailscodeCore
import UIKit

extension ChatViewController {
    /// Every model the `@` list offers here. Built off the main thread when the chat's catalog
    /// lands and again whenever an `@` opens, so a keystroke only ever reads a list already made;
    /// built here only when nothing was made yet.
    var peerCandidates: [PeerCandidate] {
        if let heldPeerCandidates { return heldPeerCandidates }
        let found = PeerCandidates.list(
            party: ModelParty.slots(), servers: peerServers(), lead: viewModel.displayedModel)
        heldPeerCandidates = found
        return found
    }

    /// Builds the list again away from the main thread from what this device holds now, and puts
    /// it in front of an `@` still open.
    func warmPeerCandidates() {
        let servers = peerServers()
        let lead = viewModel.displayedModel
        let links = viewModel.backend.capabilities.supportsChatLinks
        let session = viewModel.session.id
        Task { [weak self] in
            let (found, chats) = await Task.detached(priority: .userInitiated) {
                (
                    PeerCandidates.list(party: ModelParty.slots(), servers: servers, lead: lead),
                    links ? PeerCandidates.chats(Self.listedChats, servers: servers, asking: session) : []
                )
            }.value
            guard let self else { return }
            let changed = self.heldPeerCandidates != found || self.heldLinkableChats != chats
            self.heldPeerCandidates = found
            self.heldLinkableChats = chats
            if changed, self.mentionToken != nil { self.updateComposerPalette(for: self.composer.rawText) }
        }
    }

    /// An `@` just opened: the list is made again at once, and the other servers are asked for
    /// their catalogs when they were not asked in the last minute, so what refused or came back
    /// since shows before a pick.
    func peerMentionOpened() {
        warmPeerCandidates()
        let others = ConnectionController.shared.profiles.compactMap { profile -> (profileID: String, backend: any CodingAgentBackend)? in
            guard profile.id != viewModel.contextID, let backend = peerServerBackend(profile.id) else { return nil }
            return (profile.id, backend)
        }
        guard !others.isEmpty else { return }
        Task { [weak self] in
            guard await PeerCatalogRefresh.shared.refresh(others) else { return }
            self?.warmPeerCandidates()
        }
    }

    /// This chat's server and every other one this device holds, each with its last catalog.
    func peerServers() -> [PeerServerCatalog] {
        let profiles = ConnectionController.shared.profiles
        return partySources().map { source in
            let own = source.profileID == viewModel.contextID
            let address = own ? nil : profiles.first { $0.id == source.profileID }?.baseURL.absoluteString
            let able = own ? viewModel.backend.capabilities : peerServerBackend(source.profileID)?.capabilities
            return PeerServerCatalog(
                server: PeerServerRef(id: source.profileID, name: source.name, address: address),
                models: source.models, takesCalls: able?.supportsPeers ?? false,
                reachable: source.isReachable ?? true, takesChats: able?.supportsChatLinks ?? false)
        }
    }

    /// The models and the chats the letters typed find.
    func peerAnswer(_ query: String) -> PeerMentionAnswer {
        guard !query.contains("/") else { return .empty }
        return PeerMention.answer(
            query, in: peerCandidates, chats: heldLinkableChats,
            leadTakesCalls: viewModel.backend.capabilities.supportsPeers)
    }

    /// The Models section of the `@` list for the letters typed, above the chats and the files.
    func peerSections(_ answer: PeerMentionAnswer) -> [SlashCommandSection] {
        if answer.leadCannotLead {
            let row = SlashCommand(
                id: "peer:cannot-lead", keywords: [], title: PeerReading.cannotTakeCalls(machine: viewModel.serverName),
                subtitle: "", symbol: "circle.slash", dimmed: true
            ) {}
            return [SlashCommandSection(title: String(localized: "MODELS"), commands: [row])]
        }
        let rows = answer.party.isEmpty ? answer.models : answer.party
        guard !rows.isEmpty else { return [] }
        let title = answer.party.isEmpty ? String(localized: "MODELS") : String(localized: "PARTY")
        return [SlashCommandSection(title: title, commands: rows.map(peerCommand))]
    }

    private func peerCommand(_ row: PeerMentionRow) -> SlashCommand {
        let candidate = row.candidate
        let chip = candidate.chip
        let pickable = candidate.pickable
        return SlashCommand(
            id: "peer:\(chip.server.id):\(chip.model):\(candidate.slot ?? 0)", keywords: [],
            title: candidate.slot.map { "\($0)  \(candidate.title)" } ?? candidate.title,
            subtitle: candidate.note(), symbol: "circle.fill",
            highlight: row.highlight.map { $0 + (candidate.slot == nil ? 0 : "\(candidate.slot ?? 0)  ".count) },
            tint: Theme.Color.modelIdentity(PeerReading.chip(chip)), dimmed: !pickable,
            subtitleTint: Self.noteTint(candidate.tone)
        ) { [weak self] in
            guard pickable else { return }
            self?.acceptPeer(candidate)
        }
    }

    /// The second line's colour for a row that warns.
    private static func noteTint(_ tone: PeerCandidate.Tone) -> UIColor? {
        switch tone {
        case .refused: return Theme.Color.danger
        case .warning: return Theme.Color.warning
        case .plain, .dimmed: return nil
        }
    }

    /// Writes the chosen model over the half-typed name as a chip.
    func acceptPeer(_ candidate: PeerCandidate) {
        guard let token = mentionToken else { return }
        Theme.Haptics.selection()
        let span = token.replaced(in: composer.rawText)
        let range = NSRange(location: span.lowerBound, length: span.count)
        composer.placeChip(candidate.chip, replacing: range)
        MidgarLog.info("peer: chose slot=\(candidate.slot ?? 0) remote=\(candidate.chip.server.address != nil)", category: .ui)
    }

    /// What the box knows about where its chips run, for the lines above it and for Send.
    var peerFacts: PeerLineFacts {
        PeerLineFacts(
            lead: leadWord, uncommitted: git?.snapshot.changedTotal ?? 0, chips: composer.chips,
            catalogs: peerServers(),
            working: composer.chips.contains { $0.chat != nil } ? PeerCandidates.working(SessionListCache.live ?? []) : [],
            speaking: spokenTo(composer.chips, in: composer.chipWords))
    }

    /// The chips a message is spoken to, none where the server takes no guests.
    func spokenTo(_ chips: [PeerChip], in words: String) -> Set<Int> {
        viewModel.backend.capabilities.supportsGuests ? PeerChip.speaking(chips, in: words) : []
    }

    /// A peer's chat says, above its box, which lead asked for the work and opens that lead's chat.
    func refreshAskedBy() {
        let asked = viewModel.session.askedBy
        composer.askedBy = asked
        askedByButton.isHidden = asked == nil
        guard let asked else { return }
        var config = UIButton.Configuration.plain()
        config.contentInsets = NSDirectionalEdgeInsets(top: 4, leading: 10, bottom: 4, trailing: 10)
        config.background.backgroundColor = ChatChip.fillColor(ChatChrome.boxFill)
        config.cornerStyle = .capsule
        config.image = UIImage(
            systemName: "arrow.turn.down.right",
            withConfiguration: UIImage.SymbolConfiguration(textStyle: .footnote, scale: .small))
        config.imagePadding = 6
        config.baseForegroundColor = Theme.Color.secondaryLabel
        var title = AttributedString(PeerReading.askedBy(asked) + " ›")
        title.font = UIFont.preferredFont(forTextStyle: .footnote)
        config.attributedTitle = title
        config.titleLineBreakMode = .byTruncatingTail
        askedByButton.configuration = config
        askedByButton.contentHorizontalAlignment = .leading
        askedByButton.accessibilityLabel = PeerReading.askedBy(asked)
        askedByButton.accessibilityHint = String(localized: "Opens the chat that asked")
        if askedByButton.actions(forTarget: self, forControlEvent: .touchUpInside) == nil {
            askedByButton.addTarget(self, action: #selector(openAskingLead), for: .touchUpInside)
        }
    }

    @objc private func openAskingLead() {
        guard let asked = viewModel.session.askedBy, let url = SceneRouting.sessionURL(asked.sessionID) else { return }
        Theme.Haptics.tap()
        PendingRoute.deliver(url)
    }

    /// Draws the lines above the field for the chips the box holds now, and the ring on the chip of
    /// every chat at work.
    func refreshPeerLines() {
        guard composer.holdsChips else { return peerLinesView.show([]) }
        let facts = peerFacts
        composer.showWorking(facts.working)
        peerLinesView.show(PeerLine.lines(composer.chips, facts: facts))
    }

    /// The box as it is kept between visits: the words with each chip as its `@handle`, the chips,
    /// then the folded pastes.
    var keptComposerDraft: String {
        PeerMark.keep(
            composer.holdsChips ? composer.chipWords : composer.rawText, pastes: pendingPastes,
            chips: composer.chips)
    }

    func composerChipsDidChange() {
        refreshPeerLines()
        recordComposerDraft()
    }

    func composerWillSend(chips: [PeerChip]) {
        sendingPeerChips = chips
        peerLinesView.show([])
    }

    /// A chip naming a model that cannot run where it says holds the send until it is removed.
    /// So does a video still being fetched, which the message then leaves with by itself.
    func composerRefusesSend() -> Bool {
        if gathering.hold({ [weak self] in self?.composer.triggerSend() }) {
            presentToast(Localized.text("This goes as soon as the video is here."))
            return true
        }
        guard composer.holdsChips else { return false }
        let facts = peerFacts
        guard PeerLine.blocksSend(facts) else { return false }
        refreshPeerLines()
        presentToast(String(localized: "Remove the model that can't run before sending."))
        return true
    }

    /// Sends the words with the roster their chips make, each other server's grant fetched first.
    func sendWithPeers(_ text: String, chips: [PeerChip]) {
        let roster = PeerLine.sent(chips, facts: peerFacts)
        let speaking = spokenTo(roster, in: text)
        PeerRecents.record(chips)
        warmPeerCandidates()
        let session = viewModel.session.id
        let machine = viewModel.serverName.isEmpty ? nil : viewModel.serverName
        let remote = PeerChip.chatsByServer(PeerChip.roster(roster))
        Task { [weak self] in
            var grants: [String: String] = [:]
            for (server, chats) in remote {
                guard let hosting = self?.peerServerBackend(server.id) as? any PeerHostingBackend else { continue }
                if let grant = try? await hosting.peerGrant(leadSession: session, leadMachine: machine, chats: chats) {
                    grants[server.id] = grant.grant
                }
            }
            self?.sendDraft(text, peers: PeerChip.roster(roster, grants: grants, speaking: speaking))
        }
    }

    /// What a tap on a chip offers: its role, its level, how many run, where, and taking it out.
    func composerChipMenu(at index: Int) -> UIMenu? {
        let chips = composer.chips
        guard chips.indices.contains(index) else { return nil }
        let chip = chips[index]
        if let chat = chip.chat { return chatChipMenu(chip, chat: chat, at: index) }
        let roles = PeerRole.allCases.map { role in
            UIAction(
                title: PeerReading.role(role), subtitle: PeerReading.roleMeaning(role),
                state: chip.role == role ? .on : .off
            ) { [weak self] _ in self?.composer.changeChip(at: index) { $0.role = role } }
        }
        var sections: [UIMenuElement] = [
            UIMenu(title: String(localized: "Role"), options: .displayInline, children: roles)
        ]
        let levels = peerLevels(for: chip)
        if !levels.isEmpty {
            let picks = levels.map { level in
                UIAction(title: level, state: chip.level == level ? .on : .off) { [weak self] _ in
                    self?.composer.changeChip(at: index) { $0.level = level }
                }
            }
            sections.append(UIMenu(title: String(localized: "Level"), children: picks))
        }
        let copies = (1...PeerChip.copyLimit).map { count in
            UIAction(title: count.formatted(), state: chip.copies == count ? .on : .off) { [weak self] _ in
                self?.composer.changeChip(at: index) { $0.copies = count }
            }
        }
        sections.append(UIMenu(title: String(localized: "Copies"), children: copies))
        let homes = peerHomes(for: chip)
        if homes.count > 1 {
            let picks = homes.map { home in
                UIAction(title: home.server.name, state: home.server.id == chip.server.id ? .on : .off) { [weak self] _ in
                    self?.composer.changeChip(at: index) { $0.server = home.server }
                }
            }
            sections.append(UIMenu(title: String(localized: "Runs on"), children: picks))
        }
        sections.append(
            UIAction(title: String(localized: "Remove"), image: UIImage(systemName: "xmark"), attributes: .destructive) {
                [weak self] _ in self?.composer.removeChip(at: index)
            })
        return UIMenu(title: chip.label, children: sections)
    }

    /// The model's own levels on the server the chip runs on.
    private func peerLevels(for chip: PeerChip) -> [String] {
        guard let catalog = peerServers().first(where: { $0.server.id == chip.server.id }),
            let model = catalog.models.first(where: { PeerCandidates.wire($0.selection, in: catalog.models) == chip.model })
        else { return [] }
        return model.variants ?? []
    }

    /// Every server that runs the chip's model through the same door, as the party card lists them.
    private func peerHomes(for chip: PeerChip) -> [PeerServerCatalog] {
        peerServers().filter { catalog in
            catalog.reachable && catalog.models.contains { PeerCandidates.wire($0.selection, in: catalog.models) == chip.model }
        }
    }

    /// The runs of this chat still going, by name, for Stop's toast.
    var livePeerRuns: [PeerRun] {
        viewModel.trackedSubagents.compactMap(\.peer).filter { !$0.state.isSettled }
    }

    /// Stop under the box ends the lead's turn and the runs it started, and the toast names each.
    func stopLeadAndPeers() {
        let live = Set(livePeerRuns.map(\.run))
        viewModel.abort()
        guard !live.isEmpty else { return }
        let lead = leadWord
        Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(900))
            await self?.viewModel.refreshPeers()
            guard let self else { return }
            let stopped = self.viewModel.trackedSubagents.compactMap(\.peer)
                .filter { live.contains($0.run) && $0.state == .stopped }.map(\.name)
            self.presentToast(PeerReading.stopped(lead: lead, runs: stopped))
        }
    }

    /// A long press on Stop ends the lead's turn alone; the peers carry on.
    func stopLeadKeepingPeers() {
        guard viewModel.backend is any PeerHostingBackend else {
            viewModel.abort()
            return
        }
        Theme.Haptics.tap()
        let stop = viewModel.stopTurn(keepingPeers: true)
        Task { [weak self] in
            guard await stop.value else { return }
            self?.presentToast(PeerReading.peersKeepGoing)
        }
    }
}

/// At most three lines over the field, each naming what the chips in the box will do. The one that
/// says who a model works for wears the feature's beta mark, since this is where a person meets peers.
final class PeerLinesView: UIStackView {
    private var shown: [PeerLine] = []
    private lazy var beta = BetaBadge(feature: .peers) { [weak self] in
        (self?.shown ?? []).map(\.text)
    }

    override init(frame: CGRect) {
        super.init(frame: frame)
        axis = .vertical
        spacing = 2
        isHidden = true
        isAccessibilityElement = false
        backUp()
    }

    @available(*, unavailable) required init(coder: NSCoder) { fatalError() }

    func show(_ lines: [PeerLine]) {
        shown = lines
        arrangedSubviews.forEach { $0.removeFromSuperview() }
        isHidden = lines.isEmpty
        for (index, line) in lines.enumerated() {
            let label = UILabel()
            label.numberOfLines = 2
            label.adjustsFontForContentSizeCategory = true
            label.attributedText = Self.text(line)
            label.accessibilityLabel = line.pieces.map(\.text).joined()
            addArrangedSubview(index == 0 && line.kind != .asks ? marked(label) : label)
        }
    }

    /// The lines' own card, in the chips' fill, since the transcript runs on underneath them.
    private func backUp() {
        backgroundColor = ChatChip.fillColor(ChatChrome.boxFill)
        layer.cornerRadius = Theme.Spacing.m
        layer.cornerCurve = .continuous
        isLayoutMarginsRelativeArrangement = true
        directionalLayoutMargins = NSDirectionalEdgeInsets(
            top: Theme.Spacing.xs, leading: Theme.Spacing.m, bottom: Theme.Spacing.xs, trailing: Theme.Spacing.m)
    }

    /// The first line with the beta mark at its end.
    private func marked(_ label: UILabel) -> UIView {
        label.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        let row = UIStackView(arrangedSubviews: [label, beta, UIView()])
        row.axis = .horizontal
        row.alignment = .center
        row.spacing = Theme.Spacing.s
        return row
    }

    private static func text(_ line: PeerLine) -> NSAttributedString {
        let plain = UIFont.preferredFont(forTextStyle: .callout)
        let strong = UIFontMetrics(forTextStyle: .callout).scaledFont(for: .systemFont(ofSize: 16, weight: .semibold))
        let tone = line.kind == .unready || line.kind == .refused ? Theme.Color.danger : Theme.Color.secondaryLabel
        let text = NSMutableAttributedString(
            string: line.symbol + " ", attributes: [.font: plain, .foregroundColor: tone])
        for piece in line.pieces {
            text.append(
                NSAttributedString(
                    string: piece.text,
                    attributes: [
                        .font: piece.strong ? strong : plain,
                        .foregroundColor: piece.strong ? Theme.Color.label : tone,
                    ]))
        }
        return text
    }
}
