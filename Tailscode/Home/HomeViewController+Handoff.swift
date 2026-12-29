import CodingAgentKitApple
import MidgarCore
import TailscodeCore
import UIKit

/// Things another app handed over are asked where they go, over whatever is on screen, and then land
/// in that composer unsent. Home owns every place a chat can start, so the question is Home's to ask
/// even while a chat, a page or a sheet covers it.
extension HomeViewController {
    func receive(_ handoff: Handoff, in window: UIWindow? = nil) {
        loadViewIfNeeded()
        guard let window = window ?? view.window ?? navigationController?.view.window else {
            pendingHandoffs.append(handoff)
            return
        }
        guard !viewModel.servers.isEmpty else {
            handoff.release()
            presentServerSetup()
            return
        }
        window.endEditing(true)
        ask(about: handoff, in: window)
        Task { [weak self] in await self?.load() }
    }

    /// Whatever arrived before there was a window to ask in, asked about once there is.
    func receivePendingHandoffs() {
        guard viewIfLoaded?.window != nil, !pendingHandoffs.isEmpty else { return }
        let waiting = pendingHandoffs
        pendingHandoffs = []
        guard let newest = waiting.last else { return }
        waiting.dropLast().forEach { $0.release() }
        receive(newest)
    }

    /// The listing moved under an open sheet.
    func refreshHandoffChoices() {
        guard let handoffSheet else { return }
        handoffSheet.update(handoffChoices())
    }

    /// Presents the sheet from the topmost screen. A second share takes the first one's place, and
    /// one that arrives while a screen is still coming or going waits for it, because UIKit drops a
    /// presentation started in the middle of another without a word.
    private func ask(about handoff: Handoff, in window: UIWindow, tries: Int = 40) {
        if let standing = handoffSheet?.navigationController, !standing.isBeingDismissed,
            standing.presentingViewController != nil, !standing.isBeingPresented
        {
            standing.dismiss(animated: true) { [weak self] in self?.ask(about: handoff, in: window) }
            return
        }
        guard let top = Self.stage(in: window) else {
            guard tries > 0 else {
                MidgarLog.error("handoff: no screen settled to ask from", category: .lifecycle)
                pendingHandoffs.append(handoff)
                return
            }
            Task { @MainActor [weak self] in
                try? await Task.sleep(for: .milliseconds(100))
                guard let self else { return handoff.release() }
                self.ask(about: handoff, in: window, tries: tries - 1)
            }
            return
        }
        MidgarLog.info("handoff: asking over \(type(of: top))", category: .lifecycle)
        handoffSheet = HandoffSheetViewController.present(
            from: top, handoff: handoff, choices: handoffChoices(),
            onChoose: { [weak self, weak window] destination in
                guard let self else { return handoff.release() }
                self.place(handoff, at: destination, in: window)
            },
            onCancel: { handoff.release() })
    }

    /// The topmost screen, or nothing while one is on its way in or out.
    static func stage(in window: UIWindow) -> UIViewController? {
        guard var top = window.rootViewController else { return nil }
        while let next = top.presentedViewController {
            guard !next.isBeingDismissed, !next.isBeingPresented else { return nil }
            top = next
        }
        return top
    }

    /// The conversation the person has open, whatever they have opened on top of it.
    private var openChat: ChatViewController? {
        navigationController?.viewControllers.last { $0 is ChatViewController } as? ChatViewController
    }

    /// The likeliest places first: the chat that is open, the folders of the chats touched most
    /// recently on any machine and then each machine's own remembered folders, the chats under
    /// way, and every machine to ask.
    func handoffChoices() -> HandoffSheetViewController.Choices {
        let servers = viewModel.servers
        let names = Dictionary(servers.map { ($0.id, $0.name) }, uniquingKeysWith: { first, _ in first })
        let recent = viewModel.entries
            .filter { names[$0.profileID] != nil && $0.session.parentID == nil }
            .sorted { $0.session.updatedAt > $1.session.updatedAt }
        let open = openChat?.sessionID
        return HandoffSheetViewController.Choices(
            open: viewModel.entries.first { $0.session.id == open }.map(handoffChat),
            folders: handoffFolders(recent: recent, names: names),
            chats: recent.filter { $0.session.id != open }.prefix(5).map(handoffChat),
            machines: servers.map { profile in
                HandoffSheetViewController.Place(
                    destination: .ask(profileID: profile.id), title: profile.name,
                    subtitle: ServerLabel.kind(profile), symbol: profile.symbolName, tint: profile.brandColor,
                    spoken: String(localized: "Ask on \(profile.name)"))
            })
    }

    /// Five folders and the way to any other, which fill three rows of two. The chooser moves
    /// between machines by itself, so one tile opens it for all of them.
    private func handoffFolders(
        recent: [SessionEntry], names: [String: String]
    ) -> [HandoffSheetViewController.Place] {
        var found: [(profile: String, directory: String)] = []
        func offer(_ profile: String, _ directory: String) {
            guard found.count < 5, !found.contains(where: { $0 == (profile, directory) }) else { return }
            found.append((profile, directory))
        }
        for entry in recent {
            if let directory = entry.session.directory { offer(entry.profileID, directory) }
        }
        for profile in viewModel.servers {
            for directory in recentDirectories(for: profile) { offer(profile.id, directory) }
        }
        func name(_ directory: String) -> String { (directory as NSString).lastPathComponent }
        let tints = HandoffTileCell.tints(ofFolders: found.map { name($0.directory) })
        var places = zip(found, tints).map { place, tint in
            let isAlone = !found.contains {
                $0.directory != place.directory && $0.profile == place.profile && name($0.directory) == name(place.directory)
            }
            return HandoffSheetViewController.Place(
                destination: .newChat(profileID: place.profile, directory: place.directory),
                title: name(place.directory),
                subtitle: names.count > 1 && isAlone ? names[place.profile] : place.directory,
                symbol: "folder.fill", tint: tint)
        }
        let machines = viewModel.servers.filter(\.isServer)
        let last = AppPreferences.lastComposeTarget?.0
        if let machine = machines.first(where: { $0.id == last }) ?? machines.first {
            places.append(
                HandoffSheetViewController.Place(
                    destination: .chooseFolder(profileID: machine.id),
                    title: String(localized: "Another folder…"), subtitle: nil,
                    symbol: "folder.badge.plus", tint: Theme.Color.accent))
        }
        return places
    }

    private func handoffChat(_ entry: SessionEntry) -> HandoffSheetViewController.Chat {
        let row = SessionRowModel(
            entry: entry, unreachable: viewModel.unreachable.contains(entry.profileID), unread: false, saved: false,
            pinned: false, presence: appliedPresence[entry.session.id] ?? .unobserved,
            observedAt: viewModel.observedAt[entry.profileID], now: Date())
        return HandoffSheetViewController.Chat(
            sessionID: entry.session.id,
            facts: ChatRowFacts(row: row, vocabulary: appliedVocabulary, preset: .compact))
    }

    func place(
        _ handoff: Handoff, at destination: HandoffSheetViewController.Destination, in window: UIWindow? = nil
    ) {
        MidgarLog.info("handoff: placed in \(Self.described(destination))", category: .lifecycle)
        if case .chat(let sessionID) = destination, openChat?.sessionID != sessionID {
            HandoffInbox.park(handoff, for: sessionID)
            openSession(withID: sessionID)
            return
        }
        guard let root = window?.rootViewController, root.presentedViewController != nil else {
            return settle(handoff, at: destination)
        }
        root.dismiss(animated: true) { [weak self] in
            guard let self else { return handoff.release() }
            self.settle(handoff, at: destination)
        }
    }

    /// Puts what arrived where it was sent, once nothing is presented over the place.
    private func settle(_ handoff: Handoff, at destination: HandoffSheetViewController.Destination) {
        switch destination {
        case .chat:
            guard let chat = openChat else { return handoff.release() }
            navigationController?.popToViewController(chat, animated: true)
            chat.take(handoff)
        case .newChat(let profileID, let directory):
            guard let profile = viewModel.servers.first(where: { $0.id == profileID }) else {
                return handoff.release()
            }
            navigationController?.popToViewController(self, animated: true)
            setComposeTarget(profile: profile, directory: directory)
            fill(with: handoff)
        case .chooseFolder(let profileID):
            guard let profile = viewModel.servers.first(where: { $0.id == profileID }) else {
                return handoff.release()
            }
            navigationController?.popToViewController(self, animated: true)
            setComposeTarget(profile: profile, directory: nil, announces: false)
            fill(with: handoff, focus: false)
            chooseComposeTarget(profile: profile)
        case .ask(let profileID):
            navigationController?.popToViewController(self, animated: true)
            setLane(.ask, animated: composerBar.lane != .ask)
            aimAsk(at: profileID)
            fill(with: handoff)
        case .studio(let errand):
            takeToStudio(handoff, for: errand)
        }
    }

    /// The Studio keeps a copy of its own, so what arrived is let go as soon as it is read.
    private func takeToStudio(_ handoff: Handoff, for errand: StudioErrand) {
        let presenter = navigationController ?? self
        Task { @MainActor [weak self] in
            guard let shared = handoff.files.first, let file = await PhoneClipboard.sendable([shared]).first,
                let mime = Handoff.mime(of: file)
            else { return handoff.release() }
            let data = await Task.detached(priority: .userInitiated) { try? Data(contentsOf: file) }.value
            handoff.release()
            StudioCourier.carry(
                attached: data ?? Data(), named: file.lastPathComponent, mime: mime, for: errand, over: presenter
            ) { [weak self] in self?.toast($0) }
        }
    }

    /// The files go in once the aim has settled, so they are judged by what that machine and
    /// model take; the words go in at the caret, folding when they are long.
    private func fill(with handoff: Handoff, focus: Bool = true) {
        Task { @MainActor [weak self] in
            let holding = await handoff.holding()
            await UploadLauncher.ask(self?.composerBackend)
            guard let self else { return holding.release() }
            self.take(holding)
            if let words = handoff.words {
                if PasteFold.folds(words) {
                    self.homeComposerDidPasteLargeText(words)
                } else {
                    self.composerBar.insertText(words)
                }
            }
            if focus { self.focusComposer() }
        }
    }

    private static func described(_ destination: HandoffSheetViewController.Destination) -> String {
        switch destination {
        case .newChat: "a new chat"
        case .chooseFolder: "a new chat in a chosen folder"
        case .ask: "a question"
        case .chat: "a chat under way"
        case .studio: "the Studio"
        }
    }
}
