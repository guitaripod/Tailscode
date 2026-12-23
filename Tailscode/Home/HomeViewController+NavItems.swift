import TailscodeCore
import CodingAgentKitApple
import MidgarUI
import UIKit

extension HomeViewController {
    /// Everything the left of the bar says about what this app is doing, decided in one place.
    ///
    /// The demo is a full, believable two-server world, which is exactly why it needs to say so on
    /// every screen — and why the way out of it belongs here rather than three taps deep in
    /// Settings. The standing update mark rides the same slot, on the gear itself. Two methods
    /// each rebuilding `leftBarButtonItems` from what they found there fought: whichever ran last
    /// won, and the other's item vanished.
    func updateLeftBarItems() {
        guard workspace == nil else {
            show(
                ConnectionController.shared.isDemoMode && !Self.demoBadgeHidden
                    ? [demoBadgeItem] : [])
            return
        }
        var items = [VerticalBar.isPresent(in: traitCollection) ? settingsBarItem : settingsItem]
        if let chip = UpdateLedger.rollup().chip {
            updateChip.apply(chip)
            items.append(updateChipItem)
        }
        if ConnectionController.shared.isDemoMode, !Self.demoBadgeHidden {
            items.append(demoBadgeItem)
        }
        show(items)
    }

    /// An answer landing from any machine asks for the items again, and a bar handed the same
    /// items rebuilds its buttons all the same, which is a frame spent on nothing for every one of
    /// them, behind whatever sheet is up.
    private func show(_ items: [UIBarButtonItem]) {
        let own = (navigationItem.leftBarButtonItems ?? []).filter { $0.accessibilityIdentifier != MidgarSidebar.buttonIdentifier }
        if own != items { navigationItem.leftBarButtonItems = items }
        phoneSidebar?.sidebar.offerButton(on: self)
    }

    /// The marketing set is shot in the demo world, and a badge that honestly brands every
    /// screenshot as fake would defeat the set's whole purpose — so the screenshot pipeline may
    /// hide it, and only in DEBUG builds.
    static let demoBadgeHidden: Bool = {
        #if DEBUG
            return ProcessInfo.processInfo.environment["TAILSCODE_HIDE_DEMO_BADGE"] != nil
        #else
            return false
        #endif
    }()

    /// The chip comes and goes with the fact it stands for, so an answer landing rebuilds the
    /// items rather than repainting one that may not be there.
    @objc func updatesDidChange() {
        updateLeftBarItems()
    }

    @objc func openUpdates() {
        Theme.Haptics.tap()
        UpdateCenterViewController.present(from: self)
    }

    func makeDemoBadge() -> UIBarButtonItem {
        var config = UIButton.Configuration.tinted()
        config.title = String(localized: "DEMO")
        config.baseForegroundColor = Theme.Color.warning
        config.baseBackgroundColor = Theme.Color.warning
        config.cornerStyle = .capsule
        config.buttonSize = .mini
        config.titleTextAttributesTransformer = UIConfigurationTextAttributesTransformer {
            var out = $0
            out.font = Theme.Ramp.font(.metricLabel)
            return out
        }
        let button = UIButton(configuration: config)
        button.accessibilityLabel = String(localized: "Demo mode. Sample data, no real servers.")
        button.showsMenuAsPrimaryAction = true
        button.menu = UIMenu(children: [
            UIAction(
                title: String(localized: "Set up my machine"), image: UIImage(systemName: "server.rack")
            ) { [weak self] _ in self?.presentSetup() },
            UIAction(
                title: String(localized: "Leave the demo"), image: UIImage(systemName: "xmark"),
                attributes: .destructive
            ) { _ in
                Theme.Haptics.warning()
                ConnectionController.shared.leaveDemoMode()
            },
        ])
        return UIBarButtonItem(customView: button)
    }

    /// Opens the add-server flow from wherever the app is, so the Home screen
    /// quick action reaches the same screen as the demo-mode menu's own entry.
    func presentServerSetup() {
        presentSetup()
    }

    func presentSetup() {
        Theme.Haptics.tap()
        ServerAddition.request(from: self) { [weak self] in
            guard let self else { return }
            let setup = ServerSetupViewController(mode: .addServer)
            let nav = UINavigationController(rootViewController: setup)
            nav.navigationBar.prefersLargeTitles = true
            setup.navigationItem.leftBarButtonItem = UIBarButtonItem(
                systemItem: .close,
                primaryAction: UIAction { [weak nav] _ in nav?.dismiss(animated: true) })
            setup.onConnected = { [weak nav] in nav?.dismiss(animated: true) }
            present(nav, animated: true)
        }
    }

    /// The phone's bar is the agents': all of it right of the sidebar's button is one window into the Colosseum
    /// (`ColosseumBarWindow`), opened in one press whatever Home is showing. Every tool has its place in the
    /// sidebar and the composer is the new chat, so nothing else stands there. A bar down a side edge, which has no
    /// such room and no sidebar, carries the Colosseum's mark and one button for the tools, and a device Metal cannot
    /// draw on keeps the orb. A render
    /// that is out is the exception, because the light round its button is how the app says where
    /// a clip or a picture is — that button stays in the bar for as long as the light is lit. The
    /// iPad keeps its pencil: beside a chat list, where no box is in reach, starting a chat is the
    /// list's own action.
    func updateComposeButton() {
        let servers = viewModel.servers
        let door = ImageGenDoor.current()
        let rendering = ForgeRunner.shared.light != .dark
        let painting = StudioNotices.shared.light != .dark
        let vertical = VerticalBar.isPresent(in: traitCollection)
        let state =
            servers.map { "\($0.id)|\($0.name)|\($0.backend.rawValue)" }.joined(separator: "\u{1}")
            + "\u{1}image=\(door.isOpen)\u{1}columns=\(workspace != nil)"
            + "\u{1}render=\(rendering)\u{1}paint=\(painting)\u{1}vertical=\(vertical)\u{1}window=\(showsBarWindow)"
        guard state != appliedComposeButtonState else { return }
        appliedComposeButtonState = state
        let agents = vertical ? agentsBarItem : agentsItem
        var items =
            workspace == nil
            ? (showsBarWindow ? [] : [agents, toolsItem(for: servers, imageOpen: door.isOpen)])
            : [agents, newChatItem(for: servers)]
        barWindow.menu = barWindowMenu(for: servers)
        navigationItem.titleView = showsBarWindow ? barWindow : nil
        if rendering { items.append(videoItem) }
        if painting { items.append(imageItem) }
        navigationItem.rightBarButtonItems = items
    }

    /// The orb in a glass of its own at the bar's trailing edge, never merged into the tools' glass:
    /// it is the one item in the bar that is alive, and the same item every pass, because the bead
    /// it carries keeps its field from frame to frame.
    func makeAgentsItem() -> UIBarButtonItem {
        let item = UIBarButtonItem(customView: agentsOrb)
        item.title = "Colosseum"
        item.image = UIImage(systemName: AgentsPresenter.symbol)
        if #available(iOS 26.0, *) { item.sharesBackground = false }
        return item
    }

    /// The same way in for a bar down a side edge, which never takes in a custom view and would
    /// leave the orb a row of its own across the top: the Colosseum's mark, the same press and the
    /// same menu.
    func makeAgentsBarItem() -> UIBarButtonItem {
        let item = UIBarButtonItem(
            title: "Colosseum", image: UIImage(systemName: AgentsPresenter.symbol),
            primaryAction: UIAction { [weak self] action in self?.presentAgents(out: action.sender as? UIBarButtonItem) },
            menu: AgentsOrbButton.menu())
        item.accessibilityHint = String(localized: "Shows what every agent is doing")
        VerticalBar.rank(item, .keep)
        return item
    }

    private func newChatItem(for servers: [ConnectionProfile]) -> UIBarButtonItem {
        let compose = UIImage(systemName: "square.and.pencil")
        let item: UIBarButtonItem
        if servers.count > 1 {
            item = UIBarButtonItem(
                image: compose,
                menu: UIMenu(
                    title: String(localized: "New chat on…"), children: newChatActions(for: servers)))
        } else {
            item = UIBarButtonItem(
                image: compose,
                primaryAction: UIAction { [weak self] _ in
                    guard let self, let profile = self.viewModel.servers.first else { return }
                    self.startChat(on: profile)
                })
        }
        item.accessibilityLabel = String(localized: "New chat")
        return item
    }

    func newChatActions(for servers: [ConnectionProfile]) -> [UIMenuElement] {
        servers.map { profile in
            UIAction(
                title: profile.name, subtitle: ServerLabel.server(profile.backend),
                image: UIImage(systemName: profile.backend.symbolName)?
                    .withTintColor(profile.backend.brandColor, renderingMode: .alwaysOriginal)
            ) { [weak self] _ in self?.startChat(on: profile) }
        }
    }

    private func toolsItem(for servers: [ConnectionProfile], imageOpen: Bool) -> UIBarButtonItem {
        var sections: [UIMenuElement] = []
        if servers.count > 1 {
            sections.append(
                UIMenu(
                    title: String(localized: "New chat on…"), options: .displayInline,
                    children: newChatActions(for: servers)))
        }
        var tools: [UIMenuElement] = []
        if let delegate = delegateElement(for: servers) { tools.append(delegate) }
        tools.append(
            UIAction(
                title: ForgeEntryPoint.menuTitle,
                image: UIImage(systemName: ForgeEntryPoint.symbol)
            ) { [weak self] _ in self?.openVideo() })
        if imageOpen {
            tools.append(
                UIAction(
                    title: ImageGenEntryPoint.menuTitle,
                    image: UIImage(systemName: ImageGenEntryPoint.symbol)
                ) { [weak self] _ in self?.openImage() })
        }
        sections.append(UIMenu(options: .displayInline, children: tools))
        sections.append(chatsMenu())
        let item = UIBarButtonItem(
            image: UIImage(systemName: "ellipsis"), menu: UIMenu(children: sections))
        item.accessibilityLabel = String(localized: "Tools")
        return item
    }

    /// The whole list and the one press that reads all of it, reachable whatever the board is
    /// showing: RECENT can be shut, or empty, and its heading with it. The press is asked for each
    /// time the menu opens, since whether there is anything to read changes under a built menu.
    private func chatsMenu() -> UIMenu {
        let all = UIAction(
            title: String(localized: "All Chats"),
            image: UIImage(systemName: "bubble.left.and.bubble.right")
        ) { [weak self] _ in self?.pushChats() }
        return UIMenu(options: .displayInline, children: [all, readElement()])
    }

    func readElement() -> UIMenuElement {
        UIDeferredMenuElement.offered { [weak self] provide in
            guard let self, self.hasNews else { return provide([]) }
            provide([
                UIAction(
                    title: String(localized: "Mark all as read"),
                    image: UIImage(systemName: "envelope.open")
                ) { [weak self] _ in self?.markEverythingRead() }
            ])
        }
    }

    /// The dispatcher's door: one server opens its board outright, more than one asks which
    /// machine first. A free copy meets the Pro sheet with the delegate pitch either way.
    private func delegateElement(for servers: [ConnectionProfile]) -> UIMenuElement? {
        let image = UIImage(systemName: DelegateEntryPoint.symbol)
        switch servers.count {
        case 0:
            return nil
        case 1:
            return UIAction(
                title: DelegateEntryPoint.menuTitle, subtitle: BetaWords.label, image: image
            ) { [weak self] _ in
                guard let self, let profile = servers.first else { return }
                DelegateGate.open(from: self, profile: profile)
            }
        default:
            return UIMenu(
                title: DelegateEntryPoint.menuTitle, subtitle: BetaWords.label, image: image,
                children: servers.map { profile in
                    UIAction(
                        title: profile.name, subtitle: ServerLabel.address(profile),
                        image: UIImage(systemName: profile.backend.symbolName)?
                            .withTintColor(profile.backend.brandColor, renderingMode: .alwaysOriginal)
                    ) { [weak self] _ in
                        guard let self else { return }
                        DelegateGate.open(from: self, profile: profile)
                    }
                })
        }
    }
}
