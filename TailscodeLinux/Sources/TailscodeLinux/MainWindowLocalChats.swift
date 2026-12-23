import CGtkShim
import CodingAgentKit
import CodingAgentKitApple
import Foundation
import TailscodeCore

/// The window's half of this computer's own chats (`LinuxLocalChats`): putting them on show and away,
/// what an empty pane says about them, and handing them to the server that can answer them.
extension MainWindow {
    func startLocalChats() {
        LocalAnswerDesk.shared.window = self
        LocalAnswerDesk.shared.wake()
    }

    /// Whether a machine is this computer's folder, whose chats can be read and not answered.
    func watchesOnly(_ profileID: String) -> Bool {
        knownProfiles.contains { $0.id == profileID && $0.isLocalChats }
    }

    /// Whether this computer's folder is all the window lists: no server, and no demo.
    var listsOnlyLocalChats: Bool { !knownProfiles.isEmpty && !hasServers }

    /// Whether the window lists anything that answers, a server of the person's or the demo's.
    var hasServers: Bool { !knownProfiles.allSatisfy(\.isLocalChats) }

    /// Takes in what the window lists. The quota strip says it is reading only while there is a server
    /// to ask, so it is drawn again when that changes.
    func takeProfiles(_ profiles: [ConnectionProfile]) {
        let hadServers = hasServers
        knownProfiles = profiles
        if hasServers != hadServers { renderUsage(lastQuotas) }
        letGoOfTheDemo()
    }

    /// The demo's chats leave the window with the demo, whichever way it ended.
    private func letGoOfTheDemo() {
        for machine in DemoWorld.profiles where DemoMode.isOver(for: machine.id) { letGo(of: machine.id) }
    }

    /// No chat of a machine this window no longer lists stays in a pane, among the saved ones or in a
    /// notice, nothing goes on watching one, and no shell of it is shown.
    private func letGo(of machine: String) {
        emptyPanes { $0 == machine }
        for lease in Array(watchLeases.values) where lease.key.profileID == machine { stopWatching(lease.key.pinKey) }
        terminal.forget(profileID: machine)
        SavedChatStore.removeAll(profileID: machine)
        ActivityInbox.forget(profileID: machine)
    }

    /// Reads with every listing whether the chats are one press away, and whether the folder on show can
    /// still be read.
    func takeLocalChats(hasLostFolder: Bool) {
        hasLostLocalChats = hasLostFolder
        offersLocalChats =
            LinuxLocalChats.current == nil && EmptyWelcome.holdsNoRealServer(knownProfiles) && !waitsForTheMove
            && LinuxLocalChats.isKept
    }

    /// Puts this computer's chats on show, or asks for their folder again when they already are.
    /// - Parameters:
    ///   - host: the window a panel stands over, this one when nil.
    ///   - answered: told whenever a folder was asked for, whatever came of it.
    func showLocalChats(
        over host: Gtk.WeakWidget? = nil, then answered: @escaping @Sendable () -> Void = {}
    ) {
        let parent = host ?? window.map { Gtk.WeakWidget($0) }
        let before = LinuxLocalChats.current
        let told: LinuxLocalChats.Answer = { [weak self] isShown in
            if isShown { self?.localChatsCameOnShow(after: before) }
            answered()
        }
        if before == nil {
            LinuxLocalChats.show(over: parent, then: told)
        } else {
            LinuxLocalChats.choose(over: parent, then: told)
        }
    }

    /// The demo gives way to chats of the person's own, and the list opens the newest of them where no
    /// other chat stands. A folder found again at another place holds the same chats: every pane keeps the
    /// one it shows, and reads it there.
    func localChatsCameOnShow(after before: LocalChats?) {
        let now = LinuxLocalChats.current
        let moved = before != nil && before?.path != now?.path ? now : nil
        Task { [weak self] in
            if await ServerDirectory.shared.isDemoMode() { await ServerDirectory.shared.leaveDemoMode() }
            if let profile = moved?.profile(on: .linux) {
                await ServerDirectory.shared.reload()
                if let backend = await ServerDirectory.shared.backend(for: profile) {
                    Gtk.onMain { [weak self] in self?.reseat(profile, through: backend) }
                }
            }
            await self?.refresh()
        }
    }

    /// The chats of a machine are read through another backend from now on, under the same names: every
    /// pane keeps the one it shows, and whatever listened to the old one listens to the new.
    private func reseat(_ profile: ConnectionProfile, through backend: any CodingAgentBackend) {
        guard isStanding, let splitHost else { return }
        listStreamTasks.removeValue(forKey: profile.id)?.cancel()
        catalogFollows.removeValue(forKey: profile.id)?.cancel()
        for key in live.hub.keys where key.profileID == profile.id { live.hub.reopen(key) }
        splitHost.eachPane { $0.takeServer(profile, backend: backend) }
    }

    func stopLocalChats() {
        guard let id = LinuxLocalChats.current?.id else { return }
        LinuxLocalChats.stop()
        localChatsWentAway(id)
        Task { [weak self] in await self?.refresh() }
    }

    /// Nothing of the folder stays behind, no row of it and nothing that waits to answer one of its chats.
    func localChatsWentAway(_ id: String) {
        LocalAnswerSheet.close()
        LocalAnswerDesk.shared.dismissAll()
        letGo(of: id)
        entries.removeAll { $0.profileID == id }
        SessionListCache.enqueueSave(entries)
        noteListingMoved()
    }

    /// Empties every pane whose chat is on a machine this window no longer lists, one still waiting to
    /// be opened again among them, and takes the chat's name off the window with it.
    private func emptyPanes(where isGone: (_ profileID: String) -> Bool) {
        var emptied: Set<PaneID> = []
        splitHost.eachPane { pane in
            let waiting = heldSession(for: pane.id)?.profileID
            guard let machine = pane.entry?.profileID ?? waiting, isGone(machine) else { return }
            emptied.insert(pane.id)
            pane.reset(placeholder: "")
        }
        guard !emptied.isEmpty else { return }
        for id in emptied {
            pendingBindings[id] = nil
            readyToWake[id] = nil
            parkedBindings[id] = nil
        }
        splitHost.setHeld(parkedBindings)
        if parkedBindings.isEmpty { dismissRestoreBanner() }
        refreshChromeForActivePane()
        splitHost.persist()
    }

    /// What an empty pane says on a computer with chats of its own: that they are one press away, and
    /// once they are on show what it takes to answer them. Nil where that is not this window's news.
    func localChatsWelcome() -> EmptyWelcome? {
        let reading = LinuxLocalChats.reading
        if LinuxLocalChats.current != nil {
            guard !hasLostLocalChats else { return EmptyWelcome.make(lost: reading) }
            return EmptyWelcome.make(
                watching: reading, hasChats: entries.contains { watchesOnly($0.profileID) },
                answer: LocalAnswerDesk.shared.standingCard())
        }
        guard offersLocalChats else { return nil }
        countLocalChats()
        return EmptyWelcome.make(showing: reading, count: localChatsCount, demoActive: !knownProfiles.isEmpty)
    }

    private func countLocalChats() {
        guard !hasCountedLocalChats else { return }
        hasCountedLocalChats = true
        LinuxLocalChats.count { [weak self] count in
            guard let self, self.isStanding, let count else { return }
            self.localChatsCount = count
            self.refreshWelcome()
        }
    }

    /// `localchats=<phase>` holds the answer's card (`LocalAnswerFixtures`) still over the box of the chat that asks
    /// something, `newchat:<phase>` on its sheet and `pick:<phase>` in an empty pane, for a picture of a state that is
    /// over before anybody could take one. `localchats=show` puts the folder on show first, as its button does.
    func driveLocalChats(_ state: String) {
        guard state != "show" else { return showLocalChats() }
        let parts = state.split(separator: ":", maxSplits: 1).map(String.init)
        guard let phase = LocalAnswerFixtures.phase(named: parts.last ?? state, platform: .linux) else {
            let names = LocalAnswerFixtures.names.joined(separator: ", ")
            FileHandle.standardError.write(Data("localchats: no state \(state); try \(names)\n".utf8))
            return
        }
        let desk = LocalAnswerDesk.shared
        desk.stage(phase)
        switch parts.count > 1 ? parts[0] : "" {
        case "newchat": desk.ask(.newChat)
        case "pick":
            emptyPanes { _ in true }
            refreshWelcome()
        default:
            guard let asking = entries.first(where: { $0.session.openQuestion != nil }) else { return }
            open(asking)
            activePane.fillComposer(with: "Keep them signed in, and rewrite the cookie on their next visit.")
            desk.ask(in: activePane, words: activePane.draftText(), saying: nil, message: nil) {}
        }
    }

    /// What it takes to answer moved, or somebody asked: every card in this window takes it in.
    func localAnswerChanged() {
        guard isStanding, let splitHost else { return }
        splitHost.eachPane { $0.refreshAnswerCard() }
        if splitHost.orderedPanes.contains(where: { $0.shownWelcome?.step.answer != nil }) { refreshWelcome() }
    }

    /// A server of this computer answers for its chats from now on, under the same id. The chats on
    /// screen stay there, and whatever listened to the folder listens to the server.
    func takeServer(_ profile: ConnectionProfile, backend: any CodingAgentBackend) {
        guard isStanding else { return }
        keepTerminalClosed()
        takeProfiles(knownProfiles.filter { $0.id != profile.id } + [profile])
        ModelNews.expectFirstCatalog(of: profile.id)
        lastCatalogWarm[profile.id] = nil
        reseat(profile, through: backend)
        terminal.forget(profileID: profile.id)
        workspaceSync(activePane)
        takeLocalChats(hasLostFolder: false)
        refreshWelcome()
        Task { [weak self] in
            await self?.refresh()
            _ = await self?.refreshUsage()
        }
    }

    /// The terminal stood down while only the folder was listed. Where nobody ever asked for one it stays
    /// closed, rather than take a third of the window from the chat whose answer is going out.
    private func keepTerminalClosed() {
        let key = ClosablePane.terminal.key
        guard listsOnlyLocalChats, UserDefaults.standard.object(forKey: key) == nil else { return }
        SettingsFile.set(false, forKey: key)
    }
}
