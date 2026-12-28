import CAdw
import CGtkShim
import CodingAgentKit
import CodingAgentKitApple
import Foundation
import TailscodeCore

extension MainWindow {
    /// The update centre, held the same way the server screen is: a second ask raises the window
    /// already open rather than stacking a second copy of a screen following a live update.
    func presentUpdates() {
        UpdatePanel.present(parent: sidebarPane)
    }

    func presentClock() {
        MeridianSheet.present(parent: sidebarPane)
    }

    /// The mark, drawn from what this device already knew. It says one thing and holds still unless
    /// something is actually being installed — an update that exists is a settled fact, and
    /// stillness is what tells a reader the app is not busy on their behalf. There is no dismiss
    /// gesture here and no other one anywhere: setting an offer aside happens inside the update
    /// centre, against that exact offer.
    ///
    /// The glyph is the rollup's own icon; the word and the tone the glyph turns are the chip's —
    /// a chip that says "Update" holds still even while another machine updates in the background,
    /// because a spinning arrow beside that word would read as the download it is not.
    func renderUpdates() {
        let rollup = UpdateLedger.rollup()
        guard let chip = rollup.chip else {
            ActivityPulse.stop(updateGlyph)
            gtk_widget_set_visible(updateBox, 0)
            return
        }
        let icon = ActivityIcon(
            symbol: rollup.icon.symbol, glyph: rollup.icon.glyph, cycle: rollup.icon.cycle,
            tone: chip.tone, motion: chip.motion)
        gtk_label_set_text(op(updateGlyph), icon.glyph)
        Gtk.setTone(updateGlyph, icon.glyphCSS, from: Self.updateTones)
        ActivityPulse.apply(icon, to: updateGlyph)
        gtk_label_set_text(op(updateHeadline), chip.title)
        Tip.set(updateBox, rollup.accessibilityLine())
        gtk_widget_set_visible(updateBox, 1)
    }

    static let updateTones = ActivityTone.allCases.map(\.glyphCSS)

    /// Every answer any machine gives, and every change to what this device is asking or
    /// following right now, redraws the mark — and is written through to the settings file,
    /// because `UserDefaults` on Linux is keyed to the running executable and a mark that lived
    /// only there would evaporate on exactly the install it exists to talk about.
    func observeUpdates() {
        for name in [UpdateLedger.didChange, UpdateDriver.didChange] {
            NotificationCenter.default.addObserver(forName: name, object: nil, queue: nil) {
                [weak self] _ in
                Gtk.onMain { [weak self] in
                    SettingsFile.capture()
                    self?.renderUpdates()
                }
            }
        }
    }

    /// The app standing aside for the build that replaces it. `g_application_quit` does not fire
    /// `close-request`, so everything typed into a composer is written down here or it is lost —
    /// and this is the only thing in the update that closes a window, which is why it happens at
    /// the restart rather than at the press.
    func quitForUpdate() {
        quitCleanly()
    }

    /// The window goes into the background rather than away: hidden, with every widget, stream and
    /// half-typed draft still in place, because the process is the thing the chord summons. The
    /// launcher, the chord on a desktop that places a window, a notification or `tailscode --ask`
    /// bring it back exactly where it was. Quitting is the app menu's own row.
    func standAside() {
        stashDrafts()
        DraftStore.flush()
        guard let window else { return }
        gtk_widget_set_visible(ptr(window), 0)
    }

    /// The process was asked to stop — by an update, by the installer or systemd sending
    /// `SIGTERM`, or by a session ending — and leaves the way a person closing the window does:
    /// drafts written down and the launch recorded as a clean exit. Cut down instead, the next
    /// launch reads an ordinary stop as a crash, and two in a row floor the governor at *loaded*
    /// for ten minutes, which turns the written-not-pasted reveal into text that lands in lumps.
    func quitCleanly() {
        guard !Gtk.isQuitting else { return }
        stashDrafts()
        DraftStore.flush()
        SettingsFile.flush()
        CleanCache.shared.flush()
        SessionListCache.flushEnqueuedSave()
        Seatbelts.shared.exitClean()
        Gtk.markQuitting()
        tearDown()
        g_application_quit(ptr(app))
    }

    /// The main window is being destroyed. The application holds nothing open of its own, so the
    /// last window going is the process ending: the loop is told to run nothing more for Swift.
    /// With another window still up the process lives on, and only this window's work stops.
    func windowDestroyed() {
        tearDown()
        guard !Gtk.isQuitting else { return }
        guard !otherWindowsStanding() else { return }
        window = nil
        if mainWindow === self { mainWindow = nil }
        Gtk.markQuitting()
        g_application_quit(ptr(app))
    }

    func otherWindowsStanding() -> Bool {
        let own = window.map { UnsafeMutableRawPointer($0) }
        var node = gtk_application_get_windows(ptr(UnsafeMutableRawPointer(app)))
        while let current = node {
            if let data = current.pointee.data, data != own { return true }
            node = current.pointee.next
        }
        return false
    }

    /// Ends everything the window started that would otherwise keep running into widgets that are
    /// going: the polling tasks, the list streams, the quota and update and clock clocks, the
    /// governor's tick, every pane's clock and the first-fill backfill. Safe to repeat, and safe
    /// after the widgets are gone, because it touches none.
    func tearDown() {
        guard !tornDown else { return }
        tornDown = true
        refreshTask?.cancel()
        refreshTask = nil
        usageTask?.cancel()
        usageTask = nil
        searchTask?.cancel()
        searchTask = nil
        watchCheck?.cancel()
        watchCheck = nil
        for task in listStreamTasks.values { task.cancel() }
        listStreamTasks.removeAll()
        for task in catalogFollows.values { task.cancel() }
        catalogFollows.removeAll()
        Seatbelts.shared.stop()
        UpdateWatch.stop()
        ClockWatch.shared.stop()
        if let tile = splitHost as? TileHost {
            tile.onDensityChanged = nil
            tile.eachPane { $0.quiesce() }
        }
        FillTurns.cancelAll()
        ColosseumDoor.shared?.end()
    }

    /// The chord summons one entry and nothing else; the words land in the focused pane as a new
    /// conversation with no project directory. The pane's queued first message goes out the
    /// moment the mint's own open() has built the conversation, and a mint that fails takes the
    /// words back so the next chat this pane opens cannot inherit them.
    ///
    /// The chord can come from anywhere on the desktop. An overlay stands above every window and
    /// takes the keyboard on its own, so the app is raised first only for a quick ask that is a
    /// window over it, which would otherwise open behind another app's window and lose the
    /// keystrokes that followed; otherwise the app comes forward when a question opens a chat in it.
    /// The chord is also the way back out: a second press puts the box away, the way a launcher
    /// toggles, rather than asking the desktop for the same window twice.
    func summonQuickAsk() {
        AskTimer.begin()
        if let open = QuickAskWindow.open {
            open.close()
            return
        }
        if !QuickAskStage.layerAvailable { raise() }
        presentQuickAsk()
    }

    func presentQuickAsk() {
        gatherQuickAsk { setup in
            guard !setup.servers.isEmpty else {
                self.raise()
                guard LinuxLocalChats.current != nil else { return self.presentServers() }
                LocalAnswerDesk.shared.ask(.newChat) { [weak self] in self?.presentQuickAsk() }
                return
            }
            QuickAskWindow.present(setup)
        }
    }

    /// Builds the quick ask out of sight a moment after the window is up, so the first chord costs
    /// what every later one does.
    func prepareQuickAsk() {
        gatherQuickAsk { setup in QuickAskWindow.prepare(setup) }
    }

    /// What a quick ask opened now would be handed: every machine with what its agent takes, the
    /// chats it can reopen, and sends that open their chat in the pane in front.
    private func gatherQuickAsk(_ then: @escaping @Sendable (QuickAskSetup) -> Void) {
        let pane = activePane
        let fallback = pane.entry?.profileID
        Task { [weak self] in
            let profiles = await ServerDirectory.shared.servers()
            var gathered: [String: [String]] = [:]
            var grammar: [String: Bool] = [:]
            for profile in profiles {
                let backend = await ServerDirectory.shared.backend(for: profile)
                gathered[profile.id] = backend?.reasoningEffortOptions ?? []
                grammar[profile.id] = backend?.resolvesCommandsFromPromptText == true
            }
            let efforts = gathered
            let promptTextGrammar = grammar
            AskTimer.note("servers \(profiles.count)")
            Gtk.onMain { [weak self] in
                guard let self else { return }
                then(
                    QuickAskSetup(
                        servers: profiles, agentEfforts: efforts,
                        promptTextGrammar: promptTextGrammar, preferredServer: fallback,
                        recents: self.entries, parent: self.window,
                        onAsk: { [weak self] profileID, send, attachments, done in
                            Gtk.onMain { [weak self] in
                                self?.createChat(
                                    onProfileID: profileID, directory: nil, into: pane,
                                    firstMessage: send, attachments: attachments, quickAsk: true,
                                    done: Self.raising(after: done))
                            }
                        },
                        onResume: { [weak self] entry in
                            Gtk.onMain { [weak self] in
                                guard let self else { return }
                                ColosseumDoor.shared?.giveWay()
                                pane.open(entry)
                                self.renderSidebar()
                                self.raise()
                            }
                        },
                        onAskParty: { [weak self] party, done in
                            Gtk.onMain { [weak self] in
                                self?.askParty(party, from: pane, done: Self.raising(after: done))
                            }
                        }))
            }
        }
    }

    /// A send that went out opens its chat here, so the app comes forward to show it.
    private static func raising(
        after done: @escaping @Sendable (NewChatFailure?) -> Void
    ) -> @Sendable (NewChatFailure?) -> Void {
        { failure in
            if failure == nil { Gtk.onMain { mainWindow?.raise() } }
            done(failure)
        }
    }

    /// Every pane closes: the chat list collapses into the split view, the file tree and the
    /// terminal give their space back to the conversation. The choice survives relaunch.
    enum ClosablePane: String, CaseIterable {
        case sidebar
        case files
        case terminal

        var key: String { "tailscode.pane.\(rawValue)" }

        var isShown: Bool { UserDefaults.standard.object(forKey: key) as? Bool ?? true }

        init(_ pane: SettingsContext.Pane) {
            switch pane {
            case .sidebar: self = .sidebar
            case .terminal: self = .terminal
            }
        }
    }

    /// Whether a pane is on screen. The terminal is a shell on a machine, so while the app holds no
    /// machine at all, or nothing but this computer's own chats, it stands down instead of taking a
    /// third of a stranger's first window to say it has nothing to show; what the person chose is
    /// kept and comes back with the first server.
    func paneShown(_ pane: ClosablePane) -> Bool {
        pane.isShown && !(pane == .terminal && terminalStandsDown)
    }

    /// A terminal someone just opened is a terminal they want to type into; focus follows the
    /// reveal, on idle so the widget is on screen by the time focus lands.
    func togglePane(_ pane: ClosablePane) {
        guard pane != .terminal || !terminalStandsDown || !listsOnlyLocalChats else { return sayWhatAShellTakes() }
        choosePane(pane, shown: !pane.isShown)
    }

    /// Writes down whether a pane is wanted, which Settings may say of one that cannot stand yet.
    private func choosePane(_ pane: ClosablePane, shown: Bool) {
        SettingsFile.set(shown, forKey: pane.key)
        applyPane(pane)
        if pane == .terminal, paneShown(.terminal) {
            Gtk.onMain { [weak self] in self?.focus(.terminal) }
        }
    }

    /// A shell is a server's, so where only this computer's folder is read the press says what one
    /// takes.
    private func sayWhatAShellTakes() {
        toast(
            TerminalUnavailable.noServerYet.words,
            remedy: StudioRemedy(title: LinuxLocalChats.reading.setUpToAnswer) {
                LocalAnswerDesk.shared.ask(.nothing)
            })
    }

    func applyPane(_ pane: ClosablePane) {
        let shown = paneShown(pane)
        switch pane {
        case .files:
            return
        case .sidebar:
            guard let sidebarPane else { return }
            gtk_widget_set_visible(sidebarPane, shown ? 1 : 0)
        case .terminal:
            gtk_widget_set_visible(terminal.widget, shown ? 1 : 0)
        }
        updateTitleButtonSides()
    }

    func applyPanePreferences() {
        for pane in ClosablePane.allCases { applyPane(pane) }
        applyLayoutPreferences()
    }

    /// Everything the settings window can change that is not a colour: the window's own pane
    /// sizes here, and each conversation pane restyling itself.
    /// Every open Ironwit takes the setup that is held now. A slider sends a run of changes in one
    /// drag, and they are answered once a pause instead of once each.
    func settleIronwitPanels() {
        ironwitPanelsTicket &+= 1
        let mine = ironwitPanelsTicket
        Gtk.after(30) { [weak self] in
            guard let self, self.ironwitPanelsTicket == mine else { return }
            self.splitHost.eachPane { pane in
                for view in pane.brains.liveViews { view.panelsChanged() }
            }
        }
    }

    func applyLayoutPreferences() {
        applySidebarEdge()
        if let terminalPaned {
            gtk_paned_set_position(op(terminalPaned), Preferences.divider(.terminal) ?? 600)
        }
        terminal.setFontScale(Preferences.terminalScale)
        terminal.applyPalette(MatrixTheme.palette)
        orb.applyTheme()
        ClockWatch.shared.themeChanged()
        studioRing?.retheme()
        splitHost.eachPane { $0.applyLayoutPreferences() }
        splitHost.applyRatios()
    }

    /// The chat list's width, read from whichever side of the divider it stands on.
    func sidebarWidth() -> Int32 {
        guard let splitWidget else { return sidebarPane.map { gtk_widget_get_width($0) } ?? 0 }
        guard paneShown(.sidebar) else { return Int32(Preferences.divider(.sidebar) ?? 300) }
        let total = gtk_widget_get_width(splitWidget)
        guard total > 0 else { return Int32(Preferences.divider(.sidebar) ?? 300) }
        return SidebarPlacement.width(
            position: gtk_paned_get_position(op(splitWidget)), total: total,
            handle: sidebarHandleWidth, edge: sidebarEdge ?? Preferences.sidebarEdge)
    }

    /// Places the divider so the chat list keeps `width`, on whichever edge it stands.
    func setSidebarWidth(_ width: Int32) {
        guard let splitWidget else { return }
        let total = gtk_widget_get_width(splitWidget)
        guard total > 0 else {
            gtk_paned_set_position(op(splitWidget), max(width, 0))
            return
        }
        let edge = Preferences.sidebarEdge
        let clamped = SidebarPlacement.clampedWidth(
            width, total: total, handle: sidebarHandleWidth, edge: edge)
        gtk_paned_set_position(
            op(splitWidget),
            SidebarPlacement.position(
                width: clamped, total: total, handle: sidebarHandleWidth, edge: edge))
    }

    /// A window that has not been allocated yet cannot turn a width into a position; wait for the
    /// first layout and try again rather than guess with a width of zero. The window is presented
    /// before its allocation is known, and the listing tick is close enough behind that a wrong
    /// position must not be left for it to save.
    private func applySidebarWidth(_ width: Int32, attempts: Int = 10) {
        guard let splitWidget else { return }
        if gtk_widget_get_width(splitWidget) > 0 || attempts == 0 {
            setSidebarWidth(width)
            return
        }
        Gtk.after(50) { [weak self] in self?.applySidebarWidth(width, attempts: attempts - 1) }
    }

    /// Puts the chat list on the edge the preference names, keeping its width and the divider's
    /// meaning. The children are referenced across the detach because the paned owns the only
    /// reference to either of them.
    func applySidebarEdge() {
        guard let splitWidget, let sidebarPane, let contentPane else { return }
        let edge = Preferences.sidebarEdge
        if sidebarEdge != edge {
            let width = sidebarWidth()
            g_object_ref(UnsafeMutableRawPointer(sidebarPane))
            g_object_ref(UnsafeMutableRawPointer(contentPane))
            Gtk.detachFromParent(sidebarPane)
            Gtk.detachFromParent(contentPane)
            if edge == .left {
                gtk_paned_set_start_child(op(splitWidget), sidebarPane)
                gtk_paned_set_end_child(op(splitWidget), contentPane)
                gtk_paned_set_resize_start_child(op(splitWidget), 0)
                gtk_paned_set_resize_end_child(op(splitWidget), 1)
            } else {
                gtk_paned_set_start_child(op(splitWidget), contentPane)
                gtk_paned_set_end_child(op(splitWidget), sidebarPane)
                gtk_paned_set_resize_start_child(op(splitWidget), 1)
                gtk_paned_set_resize_end_child(op(splitWidget), 0)
            }
            g_object_unref(UnsafeMutableRawPointer(sidebarPane))
            g_object_unref(UnsafeMutableRawPointer(contentPane))
            sidebarEdge = edge
            updateTitleButtonSides()
            let kept = width > 0 ? width : Int32(Preferences.divider(.sidebar) ?? 300)
            Preferences.setDivider(.sidebar, position: kept)
            applySidebarWidth(kept)
        } else {
            applySidebarWidth(Int32(Preferences.divider(.sidebar) ?? 300))
        }
    }

    /// The divider's handle is the room the two panes do not fill; measured once the children have
    /// an allocation so a width does not lose a point every time it is saved and restored.
    func learnSidebarHandle() {
        guard let splitWidget, let sidebarPane, let contentPane else { return }
        let total = gtk_widget_get_width(splitWidget)
        let children = gtk_widget_get_width(sidebarPane) + gtk_widget_get_width(contentPane)
        guard total > 0, children > 0, total > children else { return }
        let handle = total - children
        guard handle > 0, handle < 32 else { return }
        sidebarHandleWidth = handle
    }

    /// The desktop's dark preference flipped: reload the stylesheet for the other palette and let
    /// every pane re-derive its rows, whose prose markup carries the palette's colors baked in.
    func retheme() {
        MatrixTheme.install()
        terminal.applyPalette(MatrixTheme.palette)
        splitHost.eachPane { $0.retheme() }
        studioSheet?.rethemed()
        ColosseumDoor.shared?.restyle()
        PadDriver.shared.wearTheme()
    }

    /// Everything that wears an icon is drawn again once a hand on the Icons page has rested, the way
    /// a change of theme draws it, and the choice goes to the settings file at once.
    func observeIcons() {
        NotificationCenter.default.addObserver(forName: MarkLookStore.didChange, object: nil, queue: nil) { [weak self] _ in
            SettingsFile.capture()
            Gtk.onMain { [weak self] in
                guard let self else { return }
                self.iconChanges += 1
                let mine = self.iconChanges
                Gtk.after(120) { [weak self] in
                    Gtk.onMain { [weak self] in
                        guard let self, self.iconChanges == mine else { return }
                        self.retheme()
                        self.applyLayoutPreferences()
                        self.wearIcons()
                    }
                }
            }
        }
    }

    /// The chat list, the face in the title, every pane's pill and the model lists, the open one and the
    /// ones kept ready, in the icons chosen now: none of them is a transcript's row, and each would
    /// otherwise wait for its chat's next word.
    func wearIcons() {
        splitHost.eachPane { $0.refreshPills() }
        wearHeaderFace(activePane, facts: nil)
        lastSidebar = nil
        renderSidebar()
        ModelChooserWindow.open?.wearIcons()
        activePane.readyPickers(after: ChatPane.pickerCalm)
    }

    /// The width the chat list may never fall under, and the reason the sidebar is allowed to be
    /// squeezed below what it naturally wants at all: a list whose rows carry a pill that comes and
    /// goes has a natural width that comes and goes with it, and a divider GTK is free to push out
    /// to that width moves the whole tiling tree every time a chat starts or stops answering. So
    /// the divider is exactly where it was put, and the floor is held here rather than by the rows.
    static let sidebarFloor: Int32 = 190

    func holdSidebarFloor() {
        learnSidebarHandle()
        fitSidebarTitle()
        fitUsageStrip()
        Gtk.after(60) { [weak self] in self?.fitSidebarTitle() }
        guard let splitWidget else { return }
        let total = gtk_widget_get_width(splitWidget)
        guard total > 400 else { return }
        let width = sidebarWidth()
        let clamped = SidebarPlacement.clampedWidth(
            width, total: total, handle: sidebarHandleWidth, edge: Preferences.sidebarEdge)
        if clamped != width { setSidebarWidth(clamped) }
    }

    /// The dividers are read back rather than watched: a size saved a few seconds after the drag
    /// is indistinguishable from one saved during it. A position saved on a wide window would
    /// leave nothing for the other pane on a narrow one, so every divider is pulled back inside
    /// the window it is actually in before it is saved.
    func clampDividers() {
        if let splitWidget {
            let total = gtk_widget_get_width(splitWidget)
            if total > 400 {
                let width = sidebarWidth()
                let clamped = SidebarPlacement.clampedWidth(
                    width, total: total, handle: sidebarHandleWidth,
                    edge: Preferences.sidebarEdge)
                if clamped != width { setSidebarWidth(clamped) }
            }
        }
        if let terminalPaned {
            let height = gtk_widget_get_height(terminalPaned)
            guard height > 300 else { return }
            let position = gtk_paned_get_position(op(terminalPaned))
            if position > height - 120 { gtk_paned_set_position(op(terminalPaned), height - 120) }
        }
    }

    /// The window's own shape, read back on the same slow tick as the dividers.
    func rememberWindow() {
        guard let window else { return }
        let maximized = gtk_window_is_maximized(ptr(window)) != 0
        Preferences.setWindowMaximized(maximized)
        guard !maximized else { return }
        Preferences.setWindowSize(
            width: gtk_widget_get_width(window), height: gtk_widget_get_height(window))
    }

    func rememberDividers() {
        learnSidebarHandle()
        clampDividers()
        fitSidebarTitle()
        fitUsageStrip()
        rememberWindow()
        Preferences.setLastSession(activePane.sessionID)
        if let splitWidget, gtk_widget_get_visible(sidebarPane ?? splitWidget) != 0 {
            let width = sidebarWidth()
            if width > 0 { Preferences.setDivider(.sidebar, position: width) }
        }
        if let terminalPaned, gtk_widget_get_visible(terminal.widget) != 0 {
            Preferences.setDivider(.terminal, position: gtk_paned_get_position(op(terminalPaned)))
        }
        splitHost.captureRatios()
        splitHost.persist()
    }

    func presentSettings(page: SettingsPage? = nil) {
        SettingsWindow.present(
            parent: window, page: page,
            onLayoutChanged: { [weak self] in
                Gtk.onMain { [weak self] in self?.applyLayoutPreferences() }
            },
            onShortcutsChanged: { [weak self] in
                Gtk.onMain { [weak self] in self?.reloadShortcuts(announce: false) }
            },
            onShowCheatsheet: { [weak self] in
                Gtk.onMain { [weak self] in
                    guard let self else { return }
                    if let window = self.window { gtk_window_present(ptr(window)) }
                    if !self.keySheet.isUp { self.toggleKeySheet() }
                }
            },
            onOrbChanged: { [weak self] in
                Gtk.onMain { [weak self] in self?.orb.applyEnabled() }
            },
            onUsageKeysChanged: { [weak self] in
                Task { [weak self] in
                    _ = await self?.refreshUsage()
                }
            },
            onServersChanged: { [weak self] in
                Task { [weak self] in await self?.refresh() }
            },
            onOpenUpdates: { [weak self] in
                Gtk.onMain { [weak self] in self?.presentUpdates() }
            },
            isPaneShown: { pane in ClosablePane(pane).isShown },
            setPaneShown: { [weak self] pane, shown in
                Gtk.onMain { [weak self] in
                    guard let self, ClosablePane(pane).isShown != shown else { return }
                    self.choosePane(ClosablePane(pane), shown: shown)
                }
            })
    }
}
