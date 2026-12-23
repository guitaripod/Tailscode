import AppKit
import CodingAgentKit
import CodingAgentKitApple
import TailscodeCore

extension MainWindowController {
    /// A question that arrived from another app. The panel is its own window at the floating
    /// level, so it opens over whatever was in front and never raises the main window: the whole
    /// ceremony is the question, and the program the person was in is put back the moment the box
    /// goes. The chord is also the way back out — a second press puts the panel away, the way a
    /// launcher behaves.
    ///
    /// The app comes forward for as long as the box is up, because a key window's app is the one
    /// that receives keys; what it does not do is come forward *with its window* — the panel is
    /// the only thing that rises, and `MacFocus` hands the keyboard back when it goes.
    func summonQuickAsk() {
        if let open = QuickAskPanel.frontmost, open.isVisible {
            open.close()
            return
        }
        MacFocus.remember()
        NSApp.activate(ignoringOtherApps: true)
        presentQuickAsk()
    }

    /// The window, from anywhere the app can be asked for it — the menu bar, the Dock, a question
    /// that opened a chat. A quick ask never does this: only a conversation does.
    func presentMainWindow() {
        showWindow(nil)
        window?.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    /// A launch the login item made arrives with no window, and the app is still on the job: the
    /// chord answers, a question opens a chat, a scheduled ask fires. The listing is read here
    /// rather than waiting for a window nobody may open until noon.
    func prepareForMenuBar() {
        Task { [weak self] in await self?.sidebar.refresh() }
    }

    /// The chord summons one field and nothing else; the words land in the focused pane as a new
    /// conversation with no project directory. With no servers the chord goes to setup instead
    /// of presenting a dead field.
    /// `demoServer` adds one machine with a name long enough to test the aim strip, so the panel
    /// can be measured against the worst name a person might give a server — `--open quickask:long`.
    func presentQuickAsk(demoServer: Bool = false) {
        var profiles = ServerDirectory.shared.servers
        guard demoServer || !profiles.isEmpty || MacLocalChats.current == nil else {
            presentMainWindow()
            LocalAnswerDesk.shared.ask(.newChat, over: window) { [weak self] in self?.presentQuickAsk() }
            return
        }
        guard demoServer || SteerGate.steer({ [weak self] in self?.presentQuickAsk() }) else { return }
        if demoServer, let address = URL(string: "http://100.64.0.99:4098") {
            profiles.append(
                ConnectionProfile(
                    id: "demo-long-name", name: "build-server-in-the-basement-rack-two",
                    backend: .claudeCode, baseURL: address))
        }
        guard !profiles.isEmpty else {
            presentMainWindow()
            presentServers()
            return
        }
        quickAsk(on: profiles, present: true)
    }

    /// Builds the quick ask out of sight a moment after launch, so the first chord costs what every
    /// later one does. A run that only stages, photographs or checks the app builds nothing.
    func prepareQuickAsk() {
        guard !StagedRun.isOn else { return }
        let profiles = ServerDirectory.shared.servers
        guard !profiles.isEmpty else { return }
        quickAsk(on: profiles, present: false)
    }

    /// The quick ask over these machines, with sends that open their chat in the pane in front:
    /// shown now, or only built and kept for the first summon.
    private func quickAsk(on profiles: [ConnectionProfile], present: Bool) {
        let open = present ? QuickAskPanel.present : QuickAskPanel.prepare
        open(
            window, profiles, currentEntry?.profileID, sidebar.entries,
            { [weak self] profileID, send, attachments, done in
                guard let self,
                    let profile = ServerDirectory.shared.profiles.first(where: {
                        $0.id == profileID
                    })
                else {
                    done(NewChatDiagnosis.noSuchServer())
                    return
                }
                self.mintQuickAsk(
                    on: profile, send: send, attachments: attachments, done: done)
            },
            { [weak self] entry in
                self?.presentMainWindow()
                self?.sidebar.open(entry)
            },
            { [weak self] party, done in self?.mintParty(party, done: done) })
    }

    /// One question to every party slot: the panes are split first, beside the one in front and
    /// each beside the last, so a window with no room for another says so before anything is
    /// minted; then each seat is minted, stamped with its slot's model and level, and opened in
    /// its own pane. The panel is answered by the first seat, which is the one in front.
    private func mintParty(
        _ party: QuickAskPartySend, done: @escaping @MainActor (NewChatFailure?) -> Void
    ) {
        var panes = [splitPanes.active]
        for _ in party.seats.dropFirst() {
            guard let last = panes.last, let fresh = splitPanes.split(last, edge: .right) else {
                break
            }
            panes.append(fresh)
        }
        let seats = Array(party.seats.prefix(panes.count))
        Task { [weak self] in
            var answered = false
            for (index, seat) in seats.enumerated() {
                guard let self,
                    let profile = ServerDirectory.shared.profiles.first(where: {
                        $0.id == seat.profileID
                    }), let backend = ServerDirectory.shared.backend(for: profile)
                else { continue }
                let minted = await NewChatAttempt.mint(
                    using: backend, server: Self.newChatServer(profile), baseURL: profile.baseURL,
                    password: ServerDirectory.shared.password(for: profile), directory: nil)
                guard case .success(let session) = minted else {
                    if !answered, index == seats.count - 1 { done(minted.failureValue) }
                    continue
                }
                NewChatDefaults.stampMinted(
                    profileID: profile.id, sessionID: session.id,
                    agentOptions: backend.reasoningEffortOptions,
                    seat: (seat.model, seat.effort))
                let entry = SessionEntry(
                    profileID: profile.id, profileName: profile.name,
                    host: profile.baseURL.host ?? profile.name, backendType: profile.backend,
                    session: session)
                self.splitPanes.focus(panes[index], grabKeyboard: false)
                self.transcript.queueFirstMessage(
                    party.send, attachments: party.attachments, forSession: session.id)
                SessionSeenStore.markSeen(session.id)
                self.handleOpen(entry, backend: backend)
                if !answered {
                    answered = true
                    done(nil)
                }
            }
            guard let self else { return }
            if let first = panes.first { self.splitPanes.focus(first, grabKeyboard: true) }
            self.focusedPaneChanged()
            await self.sidebar.refresh()
        }
    }

    /// The quick-ask mint queues the words — keyed to the minted session — and opens the chat in
    /// one main-actor turn, so nothing a hand does mid-flight can slip between the queue and the
    /// open, and no other conversation can ever inherit the question. A failed mint queues
    /// nothing and answers the panel with its reason.
    ///
    /// What travels is the decision rather than the string: the catalog that could answer a slash
    /// belongs to the machine being aimed at, and it was read where the question was typed, so a
    /// command typed into a quick ask runs as a command here rather than reaching the model as the
    /// word it was typed as.
    private func mintQuickAsk(
        on profile: ConnectionProfile, send: QuickAskSend, attachments: [PendingAttachment],
        done: @escaping @MainActor (NewChatFailure?) -> Void
    ) {
        guard let backend = ServerDirectory.shared.backend(for: profile) else {
            done(NewChatDiagnosis.noCredentials(server: Self.newChatServer(profile)))
            return
        }
        let server = Self.newChatServer(profile)
        let password = ServerDirectory.shared.password(for: profile)
        Task { [weak self] in
            let minted = await NewChatAttempt.mint(
                using: backend, server: server, baseURL: profile.baseURL, password: password,
                directory: nil)
            guard case .success(let session) = minted else {
                done(minted.failureValue)
                return
            }
            guard let self else {
                done(nil)
                return
            }
            NewChatDefaults.stampMinted(
                profileID: profile.id, sessionID: session.id,
                agentOptions: backend.reasoningEffortOptions, quickAsk: true)
            let entry = SessionEntry(
                profileID: profile.id, profileName: profile.name,
                host: profile.baseURL.host ?? profile.name,
                backendType: profile.backend, session: session)
            self.transcript.queueFirstMessage(
                send, attachments: attachments, forSession: entry.session.id)
            self.presentMainWindow()
            self.sidebar.noteCreated(entry)
            /// The panel is answered — which is what closes it — only once the conversation is
            /// on screen behind it, and the keyboard is moved after the close rather than
            /// before: a field focused under a panel that is still key loses the focus again
            /// the moment that panel goes.
            done(nil)
            self.transcript.focusComposer()
            await self.sidebar.refresh()
        }
    }

    func copyToPasteboard(_ text: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
        toast(Localized.text("Copied"))
    }
}
