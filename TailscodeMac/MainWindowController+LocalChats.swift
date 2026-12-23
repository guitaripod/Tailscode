import AppKit
import CodingAgentKit
import CodingAgentKitApple
import MidgarCore
import TailscodeCore

/// The window's half of this Mac's own chats (`MacLocalChats`): putting them on show and away, what an
/// empty pane says about them, and stepping aside for a server that lists the same ones.
extension MainWindowController {
    func startLocalChats() {
        LocalAnswerDesk.shared.hub = self
        NotificationCenter.default.addObserver(
            forName: LocalAnswerDesk.didChange, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self,
                    self.splitPanes.orderedPanes.contains(where: { $0.shownWelcome?.step.answer != nil })
                else { return }
                self.refreshWelcome()
            }
        }
        NotificationCenter.default.addObserver(
            forName: ServerDirectory.didChange, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.localChatsMayBeServed() }
        }
        localChatsCameForward()
    }

    /// The app was opened or came back: a line handed out earlier may have been pasted since, or a
    /// server of this Mac's added on another road.
    func localChatsCameForward() {
        LocalAnswerDesk.shared.wake()
        localChatsMayBeServed()
    }

    private func localChatsMayBeServed() {
        guard let id = MacLocalChats.current?.id else { return }
        MacLocalChats.yieldIfServed { [weak self] in self?.localChatsWentAway(id) }
    }

    func comeForward() {
        showWindow(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    /// Puts this Mac's chats on show, or asks for their folder again when they already are.
    /// - Parameters:
    ///   - host: where the panel hangs, this window when nil.
    ///   - answered: told whenever a folder was asked for, whatever came of it.
    func showLocalChats(over host: NSWindow? = nil, then answered: @escaping @MainActor () -> Void = {}) {
        let before = MacLocalChats.current
        let told: MacLocalChats.Answer = { [weak self] isShown in
            if isShown { self?.localChatsCameOnShow(after: before) }
            answered()
        }
        if before == nil {
            MacLocalChats.show(over: host ?? window, then: told)
        } else {
            MacLocalChats.choose(over: host ?? window, then: told)
        }
    }

    /// The demo gives way to chats of the person's own, and the list opens the newest of them where no
    /// other chat stands. The press that asked for them went with the welcome, so the keyboard goes to the
    /// chat unless something else has it. A folder found again at another place holds the same chats: every
    /// pane keeps the one it shows, and reads it there.
    func localChatsCameOnShow(after before: LocalChats?) {
        if ServerDirectory.shared.isDemoMode {
            ServerDirectory.shared.leaveDemoMode()
            letGoOfTheDemo()
        }
        if let before, let now = MacLocalChats.current, now.path != before.path {
            let profile = now.profile(on: .mac)
            if let backend = ServerDirectory.shared.backend(for: profile) { reseat(profile, through: backend) }
        }
        sidebar.selectedID = currentEntry?.session.id
        Task {
            await sidebar.refresh()
            refreshWelcome()
            if let window, window.firstResponder === window { landKeyboard() }
        }
    }

    func stopLocalChats() {
        guard let id = MacLocalChats.current?.id else { return }
        MacLocalChats.stop()
        localChatsWentAway(id)
    }

    /// The demo's chats leave the window with the demo, whichever way it ended.
    func letGoOfTheDemo() {
        for machine in DemoWorld.profiles where DemoMode.isOver(for: machine.id) { letGo(of: machine.id) }
    }

    /// The chats of a machine are read through another backend from now on, under the same names: every
    /// pane keeps the one it shows, and whatever listened to the old one listens to the new.
    func reseat(_ profile: ConnectionProfile, through backend: any CodingAgentBackend) {
        sidebar.stopListening(to: profile.id)
        TileRuntime.shared.reseat(profile.id, through: backend)
        splitPanes.eachPane { $0.takeServer(profile, backend: backend) }
    }

    /// No chat of a machine this Mac no longer shows stays in a pane, among the saved ones or in a notice,
    /// nothing goes on watching one, and no shell of it is shown.
    private func letGo(of machine: String) {
        emptyPanes { $0 == machine }
        TileRuntime.shared.stopWatching(profileID: machine)
        terminalPane.forget(profileID: machine)
        SavedChatStore.removeAll(profileID: machine)
        ActivityInbox.forget(profileID: machine)
    }

    /// Nothing of the folder stays behind, no row of it and nothing that waits to answer one of its chats.
    private func localChatsWentAway(_ id: String) {
        LocalAnswerDesk.shared.dismissAll()
        LocalAnswerSheet.close {}
        letGo(of: id)
        sidebar.forgetMachine(id)
        Task {
            await sidebar.refresh()
            refreshWelcome()
        }
    }

    /// Empties every pane whose chat is on a machine this Mac no longer shows, one still waiting to be
    /// opened again among them, and takes the chat's name off the window and its row out of the list's
    /// selection with it.
    private func emptyPanes(where isGone: (_ profileID: String) -> Bool) {
        let waiting = heldSessions
        var hasEmptied = false
        for (id, pane) in splitPanes.panes {
            guard let machine = pane.currentEntry?.profileID ?? waiting[id]?.profileID, isGone(machine) else { continue }
            pane.resetPane(placeholder: "")
            pendingBindings[id] = nil
            wakingBindings[id] = nil
            parkedBindings[id] = nil
            hasEmptied = true
        }
        guard hasEmptied else { return }
        forgetHeldPanesGone()
        sidebar.selectedID = currentEntry?.session.id
        focusedPaneChanged()
        splitPanes.persist()
    }

    /// What an empty pane says on a Mac with chats of its own: that they are one press away, and once
    /// they are on show what it takes to answer them. Nil where that is not this window's news.
    func localChatsWelcome() -> EmptyWelcome? {
        guard welcomeFixture == nil else { return nil }
        let reading = MacLocalChats.reading
        if MacLocalChats.current != nil {
            guard !ServerDirectory.shared.hasLostLocalChats else { return EmptyWelcome.make(lost: reading) }
            return EmptyWelcome.make(
                watching: reading,
                hasChats: sidebar.allEntries.contains { ServerDirectory.shared.watchesOnly($0.profileID) },
                answer: LocalAnswerDesk.shared.standingCard())
        }
        guard MacLocalChats.isOffered else { return nil }
        countLocalChats()
        return EmptyWelcome.make(
            showing: reading, count: localChatsCount, demoActive: ServerDirectory.shared.isDemoMode)
    }

    #if DEBUG
        /// `--open local-chats[:state]` over the folder `TAILSCODE_LOCAL_CHATS` names: a phase of the answer's
        /// card (`LocalAnswerFixtures`) above the box of the chat that asks something, `newchat:<phase>` on its
        /// sheet, `pick:<phase>` in an empty pane, and `offer` before any of it is on show.
        func stageLocalChats(_ state: String) {
            let parts = state.split(separator: ":", maxSplits: 1).map(String.init)
            guard parts.first != "offer" else {
                MacLocalChats.stageOffer(count: 214)
                Task {
                    await sidebar.refresh()
                    emptyPanes { _ in true }
                    refreshWelcome()
                }
                return
            }
            guard let phase = LocalAnswerFixtures.phase(named: parts.last ?? state, platform: .mac) else {
                return sayOfStaging("no state \(state); try \(LocalAnswerFixtures.names.joined(separator: ", "))")
            }
            let desk = LocalAnswerDesk.shared
            desk.stage(phase)
            Task {
                await sidebar.refresh()
                switch parts.count > 1 ? parts[0] : "" {
                case "newchat": desk.ask(.newChat, over: window)
                case "pick":
                    emptyPanes { _ in true }
                    refreshWelcome()
                default:
                    guard let asking = sidebar.allEntries.first(where: { $0.session.openQuestion != nil }) else {
                        return sayOfStaging("none of \(sidebar.allEntries.count) chats asks anything")
                    }
                    openSession(withID: asking.session.id)
                    transcript.composer.fill(with: "Keep them signed in, and rewrite the cookie on their next visit.")
                    desk.ask(in: transcript, words: transcript.composer.draftText, saying: nil, message: nil) {}
                }
            }
        }

        private func sayOfStaging(_ words: String) {
            FileHandle.standardError.write(Data("local-chats: \(words)\n".utf8))
        }
    #endif

    /// Once a launch, as they are first offered: how many there are, and that they were.
    private func countLocalChats() {
        guard !hasCountedLocalChats else { return }
        hasCountedLocalChats = true
        MidgarSignals.noteScreen("local_chats_offer")
        Task {
            guard let count = await MacLocalChats.count() else { return }
            localChatsCount = count
            refreshWelcome()
        }
    }
}
