import AppKit
import TailscodeCore

/// Where the keyboard goes when a key moves the window's attention: along with the pane it moved to,
/// through the chat list while the list has it, and back to the conversation when a chat is chosen.
extension MainWindowController {
    /// Runs a verb that moves between panes and takes the keyboard along: into the new pane's box for a
    /// hand that was in one, else to its conversation, where the next key is a command as the last was.
    func movingPanes(_ verb: () -> Void) {
        let old = splitPanes.active
        let wasInABox = splitPanes.orderedPanes.contains(where: \.isTypedIn)
        focused = .transcript
        verb()
        guard splitPanes.active !== old else { return }
        if wasInABox { transcript.takeKeyboard() } else { transcript.leaveComposer() }
    }

    /// The keys that scroll a conversation walk the chats while the keyboard is in their list, and Enter
    /// goes into the one it is on.
    func walksChats(_ action: KeyAction) -> Bool {
        guard sidebar.hasTheKeyboard else { return false }
        focused = .chats
        switch action {
        case .scrollDown: sidebar.walk(by: 1)
        case .scrollUp: sidebar.walk(by: -1)
        case .halfPageDown: sidebar.walk(by: 5)
        case .halfPageUp: sidebar.walk(by: -5)
        case .scrollTop: sidebar.walk(by: -sidebar.rows.count)
        case .scrollBottom: sidebar.walk(by: sidebar.rows.count)
        case .openSelected:
            guard sidebar.pressStandingRow() else { return true }
            focused = .transcript
            transcript.takeKeyboard()
            return true
        default: return false
        }
        focus(.chats)
        return true
    }

    /// Esc: the marks first, then the find bar, then whatever has the keyboard gives it back to the app,
    /// then a model open in the pane goes, and last the words that narrow the chat list, once they are not being typed any more.
    func leaveInsert() {
        if sidebar.clearMarks() { return }
        let pane = transcript
        guard !pane.isFinding else { return pane.setFindShown(false) }
        if keyContext() == .normal, vimWithTheKeyboard == nil {
            if pane.closeModel() || sidebar.clearFilterWords() { return }
        }
        pane.composer.dismissCompletion()
        focused = .transcript
        pane.leaveComposer()
        closeCheatsheet()
    }

    /// The box takes the keyboard the way the key that asked for it says: `a` past the caret, `o` on a
    /// line of its own. In a pane that holds no chat it is what that is typed into.
    func enterBox() {
        focused = .transcript
        openFoldedPane()
        guard !transcript.enterSlot(), !transcript.composer.isHidden else { return }
        transcript.composer.editor.enter(with: KeyboardReading.entry(for: lastKeyval))
    }

    /// The menu of the chat the list's cursor is on, where that row is, or this chat's own menu while
    /// the list is away.
    func presentCursorMenu() {
        guard sidebarShown, sidebar.presentCursorMenu() else { return presentActionsMenu() }
    }

    /// Everything the open chat can do, under its button, or from the top of the window while the
    /// toolbar has no room for it.
    func presentActionsMenu() {
        guard let window, let content = window.contentView else { return }
        dresses(window)
        if let button = ToolbarKeys.button("chat.actions", in: window) { return button.performClick(nil) }
        let menu = NSMenu()
        menu.delegate = self
        let top = content.isFlipped ? content.safeAreaInsets.top : content.bounds.maxY - content.safeAreaInsets.top
        menu.popUp(positioning: nil, at: NSPoint(x: content.bounds.midX, y: top), in: content)
    }

    /// The panel that narrows the chat list, brought out with the list when that is hidden.
    func openFilterPanel() {
        withTheList { $0.toggleFilterPanel() }
    }

    func startFiltering() {
        focused = .chats
        withTheList { $0.focusFilter() }
    }

    /// The calendar with the keyboard on the day of the chat under the cursor, or the list again and the
    /// keyboard where it was before.
    func toggleCalendar() {
        guard sidebar.calendarFocus == nil else {
            let held = sidebar.calendarHasTheKeyboard
            _ = sidebar.toggleCalendar()
            if held { focus(calendarCameFrom) }
            return
        }
        calendarCameFrom = focused
        focused = .chats
        withTheList {
            _ = $0.toggleCalendar()
            $0.giveCalendarTheKeyboard()
        }
    }

    /// Does something in the chat list, which is brought out first when it is hidden.
    private func withTheList(_ act: @escaping @MainActor (SidebarViewController) -> Void) {
        guard !sidebarShown else { return act(sidebar) }
        togglePane(.sidebar) { [weak self] in
            if let self { act(self.sidebar) }
        }
    }
}

extension MainWindowController {
    /// The window opens with the keyboard on its conversation, not in the filter field, which is only the
    /// first thing AppKit finds: with vim on the first key is a command, without it the box is written in.
    func landKeyboard() {
        isCommanding = PromptEditor.vimPreferred
        defer { isCommanding = false }
        focused = .transcript
        transcript.takeKeyboard()
    }

    func paneLeavesBox(_ pane: TranscriptViewController) {
        splitPanes.focus(pane, grabKeyboard: false)
        leaveInsert()
    }
}

extension TranscriptViewController {
    /// The keyboard comes to this pane: to its box, or to the conversation while the pane is asking what
    /// to show, whose keys are the answers, and for a hand that got here with a command while vim is on,
    /// whose next key is a command too.
    func takeKeyboard() {
        guard chooser == nil, takesWords, host?.isCommanding != true else { return leaveComposer() }
        focusComposer()
    }

    /// The keyboard goes back to the app: letters are the window's keys again, and the empty box says
    /// which of them writes and which lists them all.
    func leaveComposer() {
        view.window?.makeFirstResponder(nil)
        composer.editor.showKeyHint(host.flatMap { KeyboardReading.awayFromTheBox($0.shortcuts) })
    }
}

