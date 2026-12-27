import CodingAgentKitApple
import MidgarCore
import TailscodeCore
import UIKit

/// Things another app handed over are asked where they go, and then land in that composer unsent:
/// Home owns every place a chat can start, so the question is asked here.
extension HomeViewController {
    func receive(_ handoff: Handoff) {
        loadViewIfNeeded()
        guard viewIfLoaded?.window != nil else {
            pendingHandoffs.append(handoff)
            return
        }
        if presentedViewController != nil {
            dismiss(animated: true) { [weak self] in self?.receive(handoff) }
            return
        }
        guard !viewModel.servers.isEmpty else {
            handoff.release()
            presentServerSetup()
            return
        }
        HandoffSheetViewController.present(
            from: self, handoff: handoff, choices: handoffChoices(),
            onChoose: { [weak self] destination in
                guard let self else { return handoff.release() }
                self.place(handoff, at: destination)
            },
            onCancel: { handoff.release() })
    }

    /// Whatever arrived before Home had a window, asked about once it does.
    func receivePendingHandoffs() {
        guard viewIfLoaded?.window != nil, !pendingHandoffs.isEmpty else { return }
        let waiting = pendingHandoffs
        pendingHandoffs = []
        guard let newest = waiting.last else { return }
        waiting.dropLast().forEach { $0.release() }
        receive(newest)
    }

    /// The likeliest places first: the folders of the chats touched most recently on any machine,
    /// then each machine's own remembered folders; every machine to ask; the chats under way.
    func handoffChoices() -> HandoffSheetViewController.Choices {
        let servers = viewModel.servers
        let names = Dictionary(servers.map { ($0.id, $0.name) }, uniquingKeysWith: { first, _ in first })
        let several = servers.count > 1
        let recent = viewModel.entries
            .filter { names[$0.profileID] != nil && $0.session.parentID == nil }
            .sorted { $0.session.updatedAt > $1.session.updatedAt }
        var seen = Set<String>()
        var folders: [HandoffSheetViewController.Place] = []
        func offer(_ profile: String, _ directory: String) {
            guard folders.count < 6, seen.insert("\(profile)\u{1F}\(directory)").inserted else { return }
            let machine = names[profile] ?? ""
            folders.append(
                HandoffSheetViewController.Place(
                    destination: .newChat(profileID: profile, directory: directory),
                    title: (directory as NSString).lastPathComponent,
                    subtitle: several ? "\(machine) · \(directory)" : directory, symbol: "folder",
                    subtitleIsPath: true))
        }
        for entry in recent {
            if let directory = entry.session.directory { offer(entry.profileID, directory) }
        }
        for profile in servers {
            for directory in recentDirectories(for: profile) { offer(profile.id, directory) }
        }
        for profile in servers where profile.isServer {
            folders.append(
                HandoffSheetViewController.Place(
                    destination: .chooseFolder(profileID: profile.id),
                    title: several
                        ? String(localized: "Another folder on \(profile.name)…")
                        : String(localized: "Another folder…"),
                    subtitle: String(localized: "Search folders, browse, or type a path"),
                    symbol: "folder.badge.plus"))
        }
        let machines = servers.map { profile in
            HandoffSheetViewController.Place(
                destination: .ask(profileID: profile.id),
                title: String(localized: "Ask on \(profile.name)"),
                subtitle: ServerLabel.kind(profile), symbol: profile.symbolName)
        }
        let chats = recent.prefix(6).map { entry in
            let when = Elapsed.ago(entry.session.updatedAt)
            let title = entry.session.title.isEmpty ? String(localized: "Untitled chat") : entry.session.title
            return HandoffSheetViewController.Place(
                destination: .chat(sessionID: entry.session.id), title: title,
                subtitle: several ? "\(entry.profileName) · \(when)" : when,
                symbol: "bubble.left.and.text.bubble.right")
        }
        return HandoffSheetViewController.Choices(folders: folders, machines: machines, chats: chats)
    }

    func place(_ handoff: Handoff, at destination: HandoffSheetViewController.Destination) {
        MidgarLog.info("handoff: placed in \(Self.described(destination))", category: .lifecycle)
        switch destination {
        case .chat(let sessionID):
            HandoffInbox.park(handoff, for: sessionID)
            openSession(withID: sessionID)
            return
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
            guard let file = handoff.files.first, let mime = Handoff.mime(of: file) else { return handoff.release() }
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
