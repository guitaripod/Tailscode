import UIKit

extension ChatViewController {
    func makeSideBar() -> ChatSideBar {
        ChatSideBar(
            actions: .init(
                find: { [weak self] in self?.openFind() },
                previousPrompt: { [weak self] in _ = self?.performKeyAction(.previousPrompt) },
                agents: { [weak self] in
                    guard let self else { return }
                    AgentsPresenter.toggle(from: self)
                },
                newChat: { [weak self] in self?.startNextChatHere() },
                hideKeyboard: { [weak self] in self?.view.endEditing(true) }))
    }

    func watchSideBar() {
        VerticalBar.observe(self) { chat in chat.refreshSideBar() }
        for name in [UITextField.textDidBeginEditingNotification, UITextView.textDidBeginEditingNotification] {
            NotificationCenter.default.addObserver(
                self, selector: #selector(sideBarTypingBegan), name: name, object: nil)
        }
        for name in [UITextField.textDidEndEditingNotification, UITextView.textDidEndEditingNotification] {
            NotificationCenter.default.addObserver(
                self, selector: #selector(sideBarTypingEnded), name: name, object: nil)
        }
    }

    func refreshSideBar() {
        guard sideBar.read(traitCollection) else { return }
        applyBarItems()
    }

    /// Hands every bar item to the bar the system is drawing now: the model at the end of the navigation bar, the call
    /// beside it where there is room, and the conversation's own actions at the foot of a side bar, whose own `…` holds
    /// the rare ones and whatever it has no room for. Any other bar has none: the face's menu holds everything.
    func applyBarItems() {
        let vertical = sideBar.isVertical
        let right = (vertical ? [] : [modelItem]) + (barIsNarrow ? [] : callController.barItems)
        if navigationItem.rightBarButtonItems ?? [] != right { navigationItem.rightBarButtonItems = right }
        let overflow = vertical ? sideOverflow : nil
        if navigationItem.additionalOverflowItems !== overflow { navigationItem.additionalOverflowItems = overflow }
        seatModel(inTitle: vertical)
        quietBackButton()
        setToolbarItemsIfChanged(sideBar.toolbarItems(startsChats: startsChatsFromHere))
        syncSideBarToolbar(animated: false)
    }

    /// A phone's bar holds the face in its middle and the model at its end, and nothing else would leave either its
    /// place, so there the call is in the face's menu.
    var barIsNarrow: Bool { headerFloats && !sideBar.isVertical }

    /// The way back is its arrow alone over a chat, or the name of the screen before would push the face off the middle.
    private func quietBackButton() {
        guard headerFloats, let stack = navigationController?.viewControllers, let at = stack.firstIndex(of: self), at > 0 else { return }
        let before = stack[at - 1].navigationItem
        if before.backButtonDisplayMode != .minimal { before.backButtonDisplayMode = .minimal }
    }

    func makeSideOverflow() -> UIDeferredMenuElement {
        UIDeferredMenuElement.offered { [weak self] completion in
            guard let self else { return completion([]) }
            self.endTypingForMenu()
            completion(self.overflowMenuChildren())
        }
    }

    private func setToolbarItemsIfChanged(_ items: [UIBarButtonItem]) {
        let wanted = items.isEmpty ? nil : items
        guard toolbarItems != wanted else { return }
        toolbarItems = wanted
    }

    /// Shows the stack's toolbar while this conversation is on top and its bar runs down a side,
    /// and never otherwise: without a side bar the same items would be a strip under the composer.
    func syncSideBarToolbar(animated: Bool) {
        guard let navigationController, navigationController.topViewController === self else { return }
        let hidden = !sideBar.isVertical
        guard navigationController.isToolbarHidden != hidden else { return }
        navigationController.setToolbarHidden(hidden, animated: animated)
    }

    /// Puts the toolbar away as the conversation leaves, unless what replaces it is another
    /// conversation, which shows its own.
    func releaseSideBarToolbar(animated: Bool) {
        guard let navigationController, !navigationController.isToolbarHidden,
            !(navigationController.topViewController is ChatViewController)
        else { return }
        navigationController.setToolbarHidden(true, animated: animated)
    }

    /// A sheet that asks for something to hang from hangs from the face, whose menu opened it.
    func anchorToFace(_ popover: UIPopoverPresentationController?) {
        popover?.sourceView = headerFaceButton
        popover?.sourceRect = headerFaceButton.bounds
    }

    private var startsChatsFromHere: Bool {
        splitViewController is WorkspaceSplitViewController
    }

    /// The next chat starts where every chat starts, in Home's composer, already aimed at the
    /// machine and folder of the one being read, so a press here is "another one like this".
    func startNextChatHere() {
        let directory = viewModel.session.directory
        if let split = splitViewController as? WorkspaceSplitViewController {
            split.startNewChat(profileID: viewModel.contextID, directory: directory)
        } else if let home = navigationController?.viewControllers.first as? HomeViewController {
            navigationController?.popToRootViewController(animated: true)
            home.beginNewChat(profileID: viewModel.contextID, directory: directory)
        }
    }

    /// Typing counts only in this screen's own fields — the composer, find, an answer. A long menu
    /// raises a keyboard of its own to filter by, and rebuilding the bar for that would close the
    /// very menu it serves.
    @objc private func sideBarTypingBegan(_ note: Notification) {
        guard let field = note.object as? UIView, field.isDescendant(of: view) else { return }
        setSideBarKeyboard(shown: true)
    }

    @objc private func sideBarTypingEnded(_ note: Notification) {
        guard let field = note.object as? UIView, field.isDescendant(of: view) else { return }
        setSideBarKeyboard(shown: false)
    }

    private func setSideBarKeyboard(shown: Bool) {
        guard sideBar.keyboardShown != shown else { return }
        sideBar.keyboardShown = shown
        guard sideBar.isVertical, viewIfLoaded?.window != nil else { return }
        setToolbarItemsIfChanged(sideBar.toolbarItems(startsChats: startsChatsFromHere))
    }
}
