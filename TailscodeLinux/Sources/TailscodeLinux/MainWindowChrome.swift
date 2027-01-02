import CAdw
import CGtkShim
import CodingAgentKit
import CodingAgentKitApple
import Foundation
import TailscodeCore

extension MainWindow {
    /// The way in to everything the other machine makes, beside the button that starts a chat rather than
    /// inside the gear menu, which is where a preference lives and not where an action does. It promises
    /// something different before a machine is known than after, and wears the mark of whichever lane has
    /// something to say, so somebody who closed the Studio can still see what is out. A press opens the
    /// lane that mark is about, else the one used last.
    func makeStudioButton() -> UnsafeMutablePointer<GtkWidget> {
        let button = gtk_button_new_from_icon_name(StudioEntryPoint.iconName)!
        Gtk.addClass(button, "flat")
        Gtk.addClass(button, "header-door")
        Gtk.connect(UnsafeMutableRawPointer(button), "clicked") { [weak self] in
            Gtk.onMain { [weak self] in self?.presentStudio() }
        }
        studioButton = button
        let ring = ForgeButtonRing(button: button)
        studioRing = ring
        ForgeRunner.shared.watch(self) { [weak self] in
            Gtk.onMain { [weak self] in self?.refreshStudioButton() }
        }
        for name in [ForgeStore.didChange, ImageGenStore.didChange, StudioNotices.lightDidChange] {
            NotificationCenter.default.addObserver(forName: name, object: nil, queue: nil) {
                [weak self] _ in
                Gtk.onMain { [weak self] in self?.refreshStudioButton() }
            }
        }
        refreshStudioButton()
        return ring.widget
    }

    /// How both lanes stand, as the header's button wears it.
    var studioLight: StudioDoorLight {
        StudioDoorLight.read(
            image: StudioNotices.shared.light, out: StudioNotices.shared.out,
            video: ForgeRunner.shared.light, last: StudioLaneMemory.lane())
    }

    /// Whether any machine that makes pictures or clips is known.
    var isStudioConfigured: Bool { ImageGenDoor.current().isOpen || ForgeRunner.shared.endpoint != nil }

    func refreshStudioButton() {
        guard let studioButton else { return }
        let reading = studioLight
        Tip.set(studioButton, reading.tooltip(configured: isStudioConfigured))
        tailscode_set_accessible_label(studioButton, reading.label())
        studioRing?.apply(reading.light)
    }

    /// The way in to the Mac's own iPhone Duo: a phone beside the Studio button, because the device
    /// is a tool a person opens, not a preference buried in the gear menu.
    func makeDeviceButton() -> UnsafeMutablePointer<GtkWidget> {
        let button = gtk_button_new_from_icon_name("phone-symbolic")!
        Gtk.addClass(button, "flat")
        Gtk.addClass(button, "header-door")
        deviceDoor = button
        Tip.set(button, Localized.text("Open the iPhone Duo"))
        tailscode_set_accessible_label(button, Localized.text("Open the iPhone Duo"))
        Gtk.connect(UnsafeMutableRawPointer(button), "clicked") { [weak self] in
            Gtk.onMain { [weak self] in _ = self?.presentDeviceStudio(nil) }
        }
        return button
    }

    /// The one press that reads everything, wearing the letter-with-a-check that every desktop
    /// already uses for "mark all as read". It lives in the sidebar's header with the other actions
    /// and is shown only while there is something for it to read.
    func makeReadAllButton() -> UnsafeMutablePointer<GtkWidget> {
        let button = gtk_button_new_from_icon_name("mail-read-symbolic")!
        Gtk.addClass(button, "flat")
        Tip.set(button, Localized.text("Mark all as read"))
        tailscode_set_accessible_label(button, Localized.text("Mark all as read"))
        Gtk.connect(UnsafeMutableRawPointer(button), "clicked") { [weak self] in
            Gtk.onMain { [weak self] in self?.markEverythingRead() }
        }
        gtk_widget_set_visible(button, 0)
        readAllButton = button
        return button
    }

    func makeSidebarPane() -> UnsafeMutablePointer<GtkWidget> {
        let toolbar = adw_toolbar_view_new()!
        let header = adw_header_bar_new()!
        sidebarHeader = header
        adw_header_bar_set_show_end_title_buttons(op(header), 0)
        adw_header_bar_set_title_widget(op(header), makeSidebarTitle())
        let newChat = Gtk.button("+", css: ["flat", "header-door"]) { [weak self] in
            self?.presentNewChat()
        }
        Tip.set(newChat, Localized.text("New chat"))
        newChat.wears("chat.new")
        for door in [newChat, makeStudioButton(), makeDeviceButton()] {
            gtk_widget_set_valign(door, GTK_ALIGN_CENTER)
            adw_header_bar_pack_start(op(header), door)
        }
        let gear = Gtk.menuButton("⚙", css: ["flat"]) { [weak self] in
            let settings: @Sendable () -> Void = { [weak self] in
                Gtk.onMain { [weak self] in self?.presentSettings() }
            }
            let servers: @Sendable () -> Void = { [weak self] in
                Gtk.onMain { [weak self] in self?.presentServers() }
            }
            let software: @Sendable () -> Void = { [weak self] in
                Gtk.onMain { [weak self] in self?.presentUpdates() }
            }
            let about: @Sendable () -> Void = { [weak self] in
                Gtk.onMain { [weak self] in AboutWindow.present(parent: self?.window) }
            }
            let quit: @Sendable () -> Void = { [weak self] in
                Gtk.onMain { [weak self] in self?.quitCleanly() }
            }
            let phone: @Sendable () -> Void = { [weak self] in
                Gtk.onMain { [weak self] in self?.phoneCard.present() }
            }
            let studio: @Sendable () -> Void = { [weak self] in
                Gtk.onMain { [weak self] in self?.presentStudio() }
            }
            let delegate: @Sendable () -> Void = { [weak self] in
                Gtk.onMain { [weak self] in self?.presentDelegate() }
            }
            let scheduled: @Sendable () -> Void = { [weak self] in
                Gtk.onMain { [weak self] in self?.presentScheduled() }
            }
            let masters: @Sendable () -> Void = { [weak self] in
                Gtk.onMain { [weak self] in self?.presentMasters() }
            }
            let archive: @Sendable () -> Void = { [weak self] in
                Gtk.onMain { [weak self] in self?.setArchiveShown(true) }
            }
            var rows: [(String, String, @Sendable () -> Void)] = []
            if let filed = self?.archivedCount(), filed > 0 {
                rows.append(
                    (ChatArchiveRule.door(count: filed), ChatArchiveRule.doorSubtitle, archive))
            }
            let device: @Sendable () -> Void = { [weak self] in
                Gtk.onMain { [weak self] in _ = self?.presentDeviceStudio(nil) }
            }
            rows.append(
                (Localized.text("iPhone Duo"),
                 Localized.text("The Mac's own iPhone Duo, with its apps"), device))
            return rows + [
                (StudioEntryPoint.menuTitle,
                 StudioEntryPoint.tooltip(configured: self?.isStudioConfigured ?? false), studio),
                (DelegateEntryPoint.menuTitle, DelegateEntryPoint.subtitle, delegate),
                (ScheduleWords.title + "…",
                 Localized.text("What your machines ask on their own, and when"), scheduled),
                (MasterWords.title + "…",
                 Localized.text("Standing roles whose every task starts fresh with what they know"), masters),
                (Localized.text("Settings…"),
                 Localized.text("Type sizes, the prompt box, vim mode, layout"), settings),
                (Localized.text("Servers…"),
                 Localized.text("Add, probe, update or remove a server"), servers),
                (Localized.text("Software…"),
                 Localized.text("What this app and every server is running"), software),
                (Localized.text("Tailscode on iPhone…"),
                 Localized.text("Your agents find you on your phone"), phone),
                (Localized.text("About Tailscode"),
                 Localized.text("Version, what it was built with, diagnostics to paste"), about),
                (Localized.text("Quit Tailscode"),
                 Localized.text("Closing the window leaves the chord answering; this ends it"),
                 quit),
            ]
        }
        Tip.set(gear, Localized.text("Settings and more"))
        sidebarGear = gear
        gear.wears("app.settings")
        adw_header_bar_pack_end(op(header), gear)
        adw_header_bar_pack_end(op(header), makeReadAllButton())
        adw_toolbar_view_add_top_bar(op(toolbar), header)

        let column = Gtk.box(GTK_ORIENTATION_VERTICAL, spacing: 0)
        gtk_box_append(ptr(column), makeAgentsEntry())
        gtk_search_entry_set_placeholder_text(
            op(searchEntry), Localized.text("Filter chats  /   ⏎ to search inside"))
        Gtk.margins(searchEntry, top: 4, bottom: 4, leading: 6, trailing: 6)
        Gtk.connect(UnsafeMutableRawPointer(searchEntry), "search-changed") { [weak self] in
            self?.catchUpWithFilter()
        }
        Gtk.connect(UnsafeMutableRawPointer(searchEntry), "activate") { [weak self] in
            Gtk.onMain { [weak self] in self?.runTranscriptSearch() }
        }
        gtk_widget_set_hexpand(searchEntry, 1)
        searchEntry.wears("chat.filter")
        let searchRow = Gtk.box(GTK_ORIENTATION_HORIZONTAL, spacing: 0)
        gtk_box_append(ptr(searchRow), searchEntry)
        let funnel = makeFilterButton()
        Gtk.margins(funnel, top: 4, bottom: 4, leading: 0, trailing: 4)
        gtk_box_append(ptr(searchRow), funnel)
        Gtk.margins(calendarToggle.widget, top: 4, bottom: 4, leading: 0, trailing: 6)
        calendarToggle.onCalendar = { [weak self] shows in Gtk.onMain { [weak self] in self?.setCalendar(shows) } }
        gtk_box_append(ptr(searchRow), calendarToggle.widget)
        gtk_box_append(ptr(column), searchRow)
        Gtk.margins(sidebarStatus, top: 0, bottom: 2, leading: 10, trailing: 6)
        gtk_widget_set_visible(sidebarStatus, 0)
        gtk_box_append(ptr(column), sidebarStatus)
        gtk_box_append(ptr(column), sidebarBanner)
        gtk_box_append(ptr(column), calendarSlot)
        gtk_box_append(ptr(column), makeShippedPeek())

        let scroller = gtk_scrolled_window_new()!
        gtk_scrolled_window_set_policy(op(scroller), GTK_POLICY_NEVER, GTK_POLICY_AUTOMATIC)
        Gtk.margins(sidebarList, top: 2, bottom: 8, leading: 6, trailing: 6)
        gtk_scrolled_window_set_child(op(scroller), makeSidebarViewport())
        gtk_widget_set_vexpand(scroller, 1)
        gtk_widget_set_focusable(scroller, 1)
        Gtk.addClass(scroller, "chat-list")
        let listOverlay = gtk_overlay_new()!
        gtk_overlay_set_child(op(listOverlay), scroller)
        gtk_widget_set_vexpand(listOverlay, 1)
        gtk_box_append(ptr(column), listOverlay)
        sidebarListOverlay = listOverlay
        sidebarScroller = scroller
        installRowVerbs(on: listOverlay)
        Gtk.onPressHold(
            scroller,
            down: { [weak self] in self?.holdSidebar() },
            up: { [weak self] in
                Gtk.onMain { [weak self] in
                    Gtk.onMain { [weak self] in self?.releaseSidebar() }
                }
            })
        if let adjustment = gtk_scrolled_window_get_vadjustment(op(scroller)) {
            Gtk.onNotify(UnsafeMutableRawPointer(adjustment), property: "upper") { [weak self] in
                Gtk.onMain { [weak self] in
                    self?.reapplySidebarScroll()
                    self?.applySidebarReveal()
                }
            }
            Gtk.connect(UnsafeMutableRawPointer(adjustment), "value-changed") { [weak self] in
                self?.rowVerbsScrolled()
            }
        }

        gtk_widget_set_visible(updateBox, 0)
        Gtk.addClass(updateBox, "update-footer")
        Gtk.margins(updateBox, top: 6, bottom: 6, leading: 0, trailing: 10)
        gtk_widget_set_cursor_from_name(updateBox, "pointer")
        Tip.set(updateBox, Localized.text("What every machine is running"))
        updateBox.wears("app.updates")
        gtk_widget_set_valign(updateGlyph, GTK_ALIGN_CENTER)
        gtk_widget_set_hexpand(updateHeadline, 1)
        gtk_box_append(ptr(updateBox), updateGlyph)
        gtk_box_append(ptr(updateBox), updateHeadline)
        Gtk.onRelease(updateBox) { [weak self] in self?.presentUpdates() }
        let footRow = Gtk.box(GTK_ORIENTATION_HORIZONTAL, spacing: 8)
        Gtk.addClass(footRow, "clock-footer")
        Gtk.margins(clockChip.widget, top: 6, bottom: 6, leading: 10, trailing: 0)
        gtk_widget_set_hexpand(updateBox, 1)
        gtk_box_append(ptr(footRow), clockChip.widget)
        gtk_box_append(ptr(footRow), updateBox)
        phoneCard.ownsMachine = { [weak self] in
            self?.knownProfiles.contains(where: \.isOwnServer) ?? false
        }
        phoneCard.sidebarHeight = { [weak self] in self?.sidebarTall ?? 0 }
        gtk_box_append(ptr(column), phoneCard.widget)
        gtk_box_append(ptr(column), footRow)
        ClockWatch.shared.start()

        gtk_widget_set_visible(usageBox, 0)
        Gtk.addClass(usageBox, "usage-footer")
        Gtk.margins(usageBox, top: 6, bottom: 8, leading: 10, trailing: 10)
        gtk_widget_set_cursor_from_name(usageBox, "pointer")
        Tip.set(usageBox, Localized.text("The full quota picture"))
        usageBox.wears("app.usage")
        Gtk.onRelease(usageBox) { [weak self] in self?.presentUsage() }
        NotificationCenter.default.addObserver(
            forName: ProjectIconDesk.didChange, object: nil, queue: nil
        ) { [weak self] _ in
            Gtk.onMain { [weak self] in self?.renderSidebar() }
        }
        NotificationCenter.default.addObserver(
            forName: ModelNaming.didChange, object: nil, queue: nil
        ) { [weak self] _ in
            Gtk.onMain { [weak self] in self?.renderSidebar() }
        }
        NotificationCenter.default.addObserver(
            forName: ChatDensitySetting.didChange, object: nil, queue: nil
        ) { [weak self] _ in
            SettingsFile.capture()
            Gtk.onMain { [weak self] in
                guard let self else { return }
                MatrixTheme.install()
                self.applyLayoutPreferences()
            }
        }
        NotificationCenter.default.addObserver(
            forName: ActivityStyleSetting.didChange, object: nil, queue: nil
        ) { [weak self] _ in
            SettingsFile.capture()
            Gtk.onMain { [weak self] in self?.applyLayoutPreferences() }
        }
        NotificationCenter.default.addObserver(
            forName: NeuralPanelStore.didChange, object: nil, queue: nil
        ) { [weak self] _ in
            SettingsFile.capture()
            BrainPanels.forget()
            Gtk.onMain { [weak self] in self?.settleIronwitPanels() }
        }
        NotificationCenter.default.addObserver(
            forName: BrainPanels.typeDidMove, object: nil, queue: nil
        ) { [weak self] _ in
            Gtk.onMain { [weak self] in
                self?.splitHost.eachPane { pane in
                    for view in pane.brains.liveViews {
                        view.rethemed()
                        view.panelsChanged()
                    }
                }
            }
        }
        NotificationCenter.default.addObserver(
            forName: QuotaBoardStore.didChange, object: nil, queue: nil
        ) { [weak self] _ in
            SettingsFile.capture()
            Gtk.onMain { [weak self] in
                guard let self else { return }
                self.renderUsage(self.lastQuotas)
            }
        }
        NotificationCenter.default.addObserver(
            forName: MoneySetting.didChange, object: nil, queue: nil
        ) { [weak self] _ in
            Gtk.onMain { [weak self] in
                UsagePanel.redraw()
                guard let self else { return }
                self.renderUsage(self.lastQuotas)
                self.splitHost.eachPane { $0.restateMoney() }
            }
        }
        NotificationCenter.default.addObserver(
            forName: ModelCatalogStore.didChange, object: nil, queue: nil
        ) { [weak self] _ in
            Gtk.onMain { [weak self] in self?.renderSidebar() }
        }
        Tip.set(orb.widget, OrbPainter.tooltip(Localized.text("Nothing is running")))
        Gtk.onPrimaryRelease(orb.widget) { [weak self] in
            Gtk.onMain { [weak self] in self?.orbPressed(secondary: false) }
        }
        Gtk.onRightClick(orb.widget) { [weak self] _, _ in
            Gtk.onMain { [weak self] in self?.orbPressed(secondary: true) }
        }
        gtk_box_append(ptr(column), makeMasterShelf())
        gtk_box_append(ptr(column), makeScheduleLine())
        gtk_box_append(ptr(column), usageBox)
        gtk_box_append(ptr(column), orb.widget)

        adw_toolbar_view_set_content(op(toolbar), measuredSidebar(column))
        sidebarColumn = column
        Gtk.addClass(toolbar, "sidebar-pane")
        sidebarPane = toolbar
        return toolbar
    }

    /// The sidebar's column under a watch of no size of its own that hears the column's height,
    /// which the phone card stands or stays away by. The column's own height never depends on the
    /// card, so the card coming and going cannot make the height it is judged by flicker.
    private func measuredSidebar(_ column: UnsafeMutablePointer<GtkWidget>) -> UnsafeMutablePointer<GtkWidget> {
        let host = gtk_overlay_new()!
        gtk_overlay_set_child(op(host), column)
        let watch = Gtk.widthWatch()
        gtk_overlay_add_overlay(op(host), watch)
        Gtk.onAreaResize(watch) { [weak self] _, height in
            Gtk.onMain { [weak self] in
                guard let self, height != self.sidebarTall else { return }
                self.sidebarTall = height
                self.phoneCard.refresh()
            }
        }
        return host
    }

    /// A name is a word or it is nothing. The app's own name spelled TAILSCO… is a header that
    /// looks broken rather than a header that ran out of room, so the label never ellipsizes and
    /// gives way whole: below the width it needs the title simply is not drawn, and the two
    /// buttons either side of it — new chat, settings — keep the bar they were always the point of.
    func makeSidebarTitle() -> UnsafeMutablePointer<GtkWidget> {
        let label = Gtk.label("TAILSCODE", css: "section-header", selectable: false)
        gtk_label_set_ellipsize(op(label), PANGO_ELLIPSIZE_NONE)
        sidebarTitle = label
        return label
    }

    /// The divider's position rather than the pane's allocation: this runs from `notify::position`,
    /// where the drag has already moved the divider and GTK has not yet laid the pane out, so the
    /// allocation is still the width the title was last judged against — and a header that decides
    /// on a stale width is a `+` button that disappears for one drag and comes back on the next.
    /// `sidebarWidth` turns that position into the chat list's width whichever edge it stands on.
    func fitSidebarTitle() {
        guard let sidebarTitle else { return }
        let width = sidebarWidth()
        guard width > 0 else { return }
        if width != sidebarFittedWidth {
            sidebarFittedWidth = width
            refitSidebarRows()
        }
        var minimum: Int32 = 0
        var natural: Int32 = 0
        var minimumBaseline: Int32 = 0
        var naturalBaseline: Int32 = 0
        gtk_widget_measure(
            sidebarTitle, GTK_ORIENTATION_HORIZONTAL, -1, &minimum, &natural, &minimumBaseline,
            &naturalBaseline)
        sidebarTitleWidth = max(sidebarTitleWidth, natural)
        agentsEntry?.fit(sidebarWidth: width)
        fitSidebarHeader(width: width)
    }

    /// The chat list moves when this window says so, and for no other reason. A scrolled window
    /// wraps whatever it is given in a viewport that scrolls itself to keep the focused widget
    /// visible, and every row here is a button: a rebuild that destroys the row holding focus, a
    /// press that lands on a row, `ctrl+w h` — each of them re-homes focus inside the list, and the
    /// viewport answers by scrolling somewhere nobody asked to go, under a reader who was mid-list.
    /// So the viewport is built here rather than conjured, with that behaviour off, and the one
    /// case that genuinely wants the list to move — the keyboard cursor walking past the fold —
    /// is `applySidebarReveal`, which scrolls the least it can rather than centring on the row.
    func makeSidebarViewport() -> UnsafeMutablePointer<GtkWidget> {
        let viewport = gtk_viewport_new(nil, nil)!
        gtk_viewport_set_scroll_to_focus(op(viewport), 0)
        gtk_viewport_set_child(op(viewport), sidebarList)
        return viewport
    }

    /// The tiling tree on the left of the content area, the project it works in on the right.
    /// Both panes may be squeezed below their natural width: without that, a pane whose content
    /// is naturally wide makes the split wider than the window, and GTK resolves that by drawing
    /// the conversation off the left edge.
    func makeContentPane() -> UnsafeMutablePointer<GtkWidget> {
        let toolbar = adw_toolbar_view_new()!
        let header = adw_header_bar_new()!
        adw_header_bar_set_show_start_title_buttons(op(header), 0)
        adw_header_bar_set_title_widget(op(header), makeTitleRow())
        let sidebarToggle = Gtk.button("☰", css: ["flat"]) { [weak self] in self?.togglePane(.sidebar) }
        Tip.set(sidebarToggle, Localized.text("Show or hide the chat list"))
        sidebarToggle.wears("pane.sidebar")
        adw_header_bar_pack_start(op(header), sidebarToggle)
        adw_header_bar_pack_end(op(header), makeActionsButton())
        let terminalToggle = Gtk.button("⌨", css: ["flat"]) { [weak self] in self?.togglePane(.terminal) }
        Tip.set(terminalToggle, Localized.text("Show or hide the terminal"))
        terminalToggle.wears("pane.terminal")
        adw_header_bar_pack_end(op(header), terminalToggle)
        let chip = Gtk.menuButton("", css: ["flat", "live-chip"]) { [weak self] in
            self?.liveChipSections() ?? []
        }
        gtk_widget_set_visible(chip, 0)
        adw_header_bar_pack_end(op(header), chip)
        liveChipHold = Gtk.WeakWidget(chip)
        Gtk.addClass(header, "content-header")
        adw_toolbar_view_add_top_bar(op(toolbar), header)
        contentHeader = header

        adw_toolbar_view_set_content(op(toolbar), splitHost.container)
        contentPane = toolbar
        return toolbar
    }

    /// Window controls belong to the panes on the window's outer edges: the content's leading edge
    /// when the chat list is on the right, the chat list's when it is on the left, and both on the
    /// content while the chat list is hidden and the content is the whole window.
    func updateTitleButtonSides() {
        let edge = sidebarEdge ?? Preferences.sidebarEdge
        let sidebarShown = paneShown(.sidebar)
        if let sidebarHeader {
            adw_header_bar_set_show_start_title_buttons(op(sidebarHeader), sidebarShown && edge == .left ? 1 : 0)
            adw_header_bar_set_show_end_title_buttons(op(sidebarHeader), sidebarShown && edge == .right ? 1 : 0)
        }
        if let contentHeader {
            adw_header_bar_set_show_start_title_buttons(op(contentHeader), !sidebarShown || edge == .right ? 1 : 0)
            adw_header_bar_set_show_end_title_buttons(op(contentHeader), !sidebarShown || edge == .left ? 1 : 0)
        }
    }

    func makeActionsButton() -> UnsafeMutablePointer<GtkWidget> {
        let actions = Gtk.menuButton("⋯", css: ["flat"]) { [weak self] in
            guard let self else { return [] }
            return self.chatMenuSections()
        }
        Tip.set(actions, Localized.text("Actions for this chat and the layout"))
        actions.wears("chat.actions")
        actionsHold = Gtk.WeakWidget(actions)
        return actions
    }

    /// Whether a pane verb that is a switch is on for the focused pane, for the mark in the menu.
    func paneMenuMarks(_ id: String) -> Bool {
        guard let tile = splitHost as? TileHost else { return false }
        switch id {
        case "split.pin": return tile.activeIsPinned
        case "split.park": return tile.activeIsParked
        default: return false
        }
    }

    /// What the chat list last heard about a conversation, for a pane that holds it without
    /// streaming it: its title and the face its row wears.
    func listFace(for session: SplitPaneSession) -> (title: String, activity: ActivityKind?)? {
        guard
            let entry = entries.first(where: {
                $0.profileID == session.profileID && $0.session.id == session.sessionID
            })
        else { return nil }
        let model = SessionRowModel(
            entry: entry, unreachable: unreachable.contains(entry.profileID), unread: false,
            saved: false)
        return (model.title, model.state.activity)
    }

    /// The live chip: how many chats are whole out of how many are open, drawn only once there are
    /// two to count.
    func updateLiveChip() {
        guard isStanding, let chip = liveChip, let tile = splitHost as? TileHost else { return }
        let counts = tile.liveCounts
        let shown = counts.chats > 1
        if gtk_widget_get_visible(chip) != (shown ? 1 : 0) {
            gtk_widget_set_visible(chip, shown ? 1 : 0)
        }
        guard shown else { return }
        let title = LiveChipReading.title(
            live: counts.live, chats: counts.chats, decision: tile.lastDecision)
        guard title != liveChipText else { return }
        liveChipText = title
        gtk_menu_button_set_label(op(chip), title)
        tailscode_set_accessible_label(chip, title)
    }

    func liveChipSections() -> [Gtk.MenuSection] {
        guard let tile = splitHost as? TileHost else { return [] }
        let decision = tile.lastDecision
        var rows = [
            Gtk.MenuRow(title: LiveChipReading.explanation(decision: decision), detail: nil),
            Gtk.MenuRow(
                title: Localized.text("Keep all live"), detail: nil,
                on: Seatbelts.shared.liveBudget == .all,
                action: {
                    Gtk.onMain {
                        Seatbelts.shared.setLiveBudget(
                            Seatbelts.shared.liveBudget == .all ? .auto : .all)
                    }
                }),
        ]
        if decision?.level.overridesPreference == true {
            rows.append(Gtk.MenuRow(title: LiveChipReading.ignoredNote, detail: nil))
        }
        return [Gtk.MenuSection(heading: nil, rows: rows)]
    }

    /// The pane verbs in the menu, for a person who never learns the chords: Core's groups in
    /// Core's order, each row wearing the keys it is on right now, rebinding included. Only a
    /// window with something to arrange offers them.
    func paneMenuSections() -> [Gtk.MenuSection] {
        guard splitHost.paneCount > 1 else { return [] }
        let named = SplitMenu.arrangements.map { arrangement in
            Gtk.MenuRow(
                title: "\(arrangement.glyph) \(arrangement.title)", detail: nil,
                on: SplitEven.shape(of: splitHost.layout) == arrangement,
                action: { [weak self] in
                    Gtk.onMain { [weak self] in self?.splitHost.arrange(arrangement) }
                })
        }
        var sections = [Gtk.MenuSection(heading: Localized.text("Panes"), rows: named)]
        var groups = SplitMenu.groups.map { ($0.title, $0.shortcutIDs) }
        groups.append((Localized.text("Focus"), ["split.cycle", "split.cycleBack"]))
        if splitHost.supportsDensity {
            groups.append((Localized.text("Live"), ["split.pin", "split.park"]))
        }
        for (title, ids) in groups {
            let rows = ids.compactMap { id -> Gtk.MenuRow? in
                guard let definition = SplitMenu.definition(id) else { return nil }
                let keys = shortcuts.effective[id]?.joined(separator: " / ")
                return Gtk.MenuRow(
                    title: definition.title, detail: keys,
                    on: paneMenuMarks(id),
                    action: { [weak self] in
                        Gtk.onMain { [weak self] in _ = self?.perform(definition.action) }
                    })
            }
            sections.append(Gtk.MenuSection(heading: title, rows: rows))
        }
        return sections
    }

    /// A two-second floating confirmation — the answer to "did my click do anything".
    func toast(_ text: String) {
        guard ColosseumDoor.shared?.say(text) != true, let toastOverlay else { return }
        guard let toast = adw_toast_new(text) else { return }
        adw_toast_set_timeout(toast, 2)
        raise(toast, on: toastOverlay)
    }

    /// Puts a toast up clear of the prompt box, which is where the hands and the eyes are. One that
    /// waits behind another is lifted when its turn comes.
    func raise(_ toast: OpaquePointer, on overlay: UnsafeMutablePointer<GtkWidget>) {
        Gtk.connect(UnsafeMutableRawPointer(toast), "dismissed") { [weak self] in
            Gtk.onMain { [weak self] in self?.liftToasts() }
        }
        adw_toast_overlay_add_toast(op(overlay), toast)
        liftToasts()
    }

    private func liftToasts() {
        guard let toastOverlay else { return }
        let clearance = toastClearance(in: toastOverlay)
        var child = gtk_widget_get_first_child(toastOverlay)
        while let widget = child {
            if String(cString: gtk_widget_get_css_name(widget)) == "toast" {
                gtk_widget_set_margin_bottom(widget, clearance)
            }
            child = gtk_widget_get_next_sibling(widget)
        }
    }

    /// How far up the foot of the window the lowest prompt boxes reach.
    private func toastClearance(in overlay: UnsafeMutablePointer<GtkWidget>) -> Int32 {
        let height = Double(gtk_widget_get_height(overlay))
        let tops = splitHost.orderedPanes.compactMap { pane -> Double? in
            guard gtk_widget_get_mapped(pane.editor.widget) != 0,
                let box = Gtk.bounds(of: pane.editor.widget, in: overlay), box.y + box.height > height * 0.7
            else { return nil }
            return box.y
        }
        return tops.min().map { Int32(max(0, height - $0)) } ?? 0
    }

    /// The same with what can be done about it on a button, for as long as it takes to decide.
    func toast(_ text: String, remedy: StudioRemedy?) {
        guard let remedy else { return toast(text) }
        guard let toastOverlay, let toast = adw_toast_new(text) else { return }
        adw_toast_set_timeout(toast, 8)
        adw_toast_set_button_label(toast, remedy.title)
        Gtk.connect(UnsafeMutableRawPointer(toast), "button-clicked") {
            Gtk.onMain { remedy.perform() }
        }
        raise(toast, on: toastOverlay)
    }

    /// A confirmation that replaces the one before it rather than queueing behind it: a wheel
    /// turned five notches says where it landed now, not five sentences in a row over ten seconds.
    func flash(_ text: String) {
        guard ColosseumDoor.shared?.say(text) != true, let toastOverlay, let toast = adw_toast_new(text) else { return }
        if let lastFlash {
            adw_toast_dismiss(lastFlash)
            g_object_unref(UnsafeMutableRawPointer(lastFlash))
        }
        adw_toast_set_timeout(toast, 2)
        g_object_ref(UnsafeMutableRawPointer(toast))
        lastFlash = toast
        raise(toast, on: toastOverlay)
        FileHandle.standardOutput.write(Data("FLASH \(text)\n".utf8))
    }

    var windowIsActive: Bool {
        guard let window else { return false }
        return gtk_window_is_active(ptr(window)) != 0
    }

    /// At most a handful of transcripts are kept renderable; the oldest falls out so a long day
    /// of chats does not become a memory of every one of them. One a server had and this computer only
    /// watches now is another transcript: its rows are drawn without what comes from the web.
    func rememberRows(_ rows: [TranscriptRow], for chat: LiveKey) {
        if sessionRows[chat] == nil {
            sessionRowOrder.append(chat)
            if sessionRowOrder.count > 6 {
                let evicted = sessionRowOrder.removeFirst()
                sessionRows[evicted] = nil
            }
        }
        sessionRows[chat] = rows
    }

    func rememberedRows(for chat: LiveKey) -> [TranscriptRow]? {
        sessionRows[chat]
    }

    /// A pane changed which conversation it holds. The layout on disk carries the sessions, so a
    /// relaunch restores what the panes were actually showing, and the chat list's merged row
    /// re-reads its members from the same snapshot.
    func paneRebound() {
        splitHost.persist()
    }

    /// A pane took a conversation: the window chrome follows it only when that pane is the
    /// focused one — an unfocused pane opening in the background must not steal the title bar.
    func paneOpened(_ pane: ChatPane) {
        guard pane === activePane else { return }
        refreshChromeForActivePane()
    }

    /// The focused pane changed — by keyboard, click, or a structural verb. The title bar, the
    /// file tree, the terminal and the remembered last-session all follow the eye.
    func focusedPaneChanged() {
        StudioNotices.shared.lookAgain()
        Seatbelts.shared.touch(activePane.id)
        refreshChromeForActivePane()
        activePane.readyPickers(after: ChatPane.pickerCalm)
        renderSidebar()
    }

    /// A press anywhere inside a pane makes it the focused one — the transcript, the prompt box,
    /// the band, a pill, a permission card, the chooser, and either button. It runs in the capture
    /// phase, before the widget under the pointer acts, so a control in a background pane acts on
    /// its own conversation rather than on whichever pane the eye had left behind. GTK has already
    /// placed keyboard focus where the press landed, so nothing is grabbed.
    func paneClicked(_ pane: ChatPane) {
        Trace.mark("paneClicked \(splitHost.orderedPanes.firstIndex(where: { $0 === pane }) ?? -1)")
        focused = .transcript
        splitHost.focus(pane, grabKeyboard: false)
        Seatbelts.shared.touch(pane.id)
        if parkedBindings[pane.id] != nil { resume(pane.id) }
    }

    /// The same rule for the regions beside the tree: pressing in the chat list, the file tree or
    /// the terminal is what makes them the keyboard's region, so Tab cycles from where the hand
    /// actually is. Only the region moves — the press keeps whatever it was going to do, and
    /// nothing is given the keyboard that the press did not already give it.
    func regionClicked(_ pane: Pane) {
        guard focused != pane else { return }
        focused = pane
        if pane != .transcript { activePane.dismissCompletion() }
    }

    /// One capture-phase watcher on the window itself decides what a press activated. It has to be
    /// the toplevel: a menu button pops its popover on the press, and a gesture on any widget in
    /// between never sees that sequence at all. Nothing is claimed, so the press still does
    /// whatever it was going to do — this only decides what it was aimed at.
    func installPressRouting(on window: UnsafeMutablePointer<GtkWidget>) {
        let root = UInt(bitPattern: window)
        Gtk.onPressCapture(window) { [weak self] x, y in
            guard let self, let base = UnsafeMutableRawPointer(bitPattern: root) else { return }
            self.pressLanded(x: x, y: y, in: ptr(base))
        }
    }

    /// A press ends a sequence of keys that was under way: the hand has gone to the pointer.
    func pressLanded(x: Double, y: Double, in window: UnsafeMutablePointer<GtkWidget>) {
        pendingChords = []
        guard SheetStack.shared?.isUp != true, ColosseumDoor.shared?.isUp != true else { return }
        if let pane = splitHost.pane(at: x, y: y, in: window) {
            paneClicked(pane)
            return
        }
        for (widget, region) in regionTargets
        where widget.map({ Gtk.contains($0, x: x, y: y, in: window) }) == true {
            regionClicked(region)
            return
        }
    }

    var regionTargets: [(UnsafeMutablePointer<GtkWidget>?, Pane)] {
        [(sidebarColumn, .chats), (terminal.widget, .terminal)]
    }

    /// A pane became something other than a chat, or what it shows changed: the title bar follows it
    /// when it is the focused pane.
    func slotTitleChanged(_ pane: ChatPane) {
        guard let splitHost, pane === splitHost.activePane, let title = pane.slotTitle else { return }
        gtk_label_set_text(op(titleLabel), title)
        wearHeaderFace(pane, facts: nil)
    }

    /// A pane's peers moved: the header follows when it is the focused pane, so its count of
    /// peers working or waiting is never stale.
    func peerHeaderChanged(_ pane: ChatPane) {
        guard pane === activePane, pane.slotTitle == nil, let title = pane.headerTitle else { return }
        gtk_label_set_text(op(titleLabel), title)
    }

    func refreshChromeForActivePane() {
        let pane = activePane
        if let title = pane.slotTitle {
            gtk_label_set_text(op(titleLabel), title)
        } else if let entry = pane.entry {
            gtk_label_set_text(op(titleLabel), pane.headerTitle ?? "")
            Preferences.setLastSession(entry.session.id)
        } else {
            gtk_label_set_text(op(titleLabel), "")
        }
        wearHeaderFace(pane, facts: nil)
        workspaceSync(pane)
    }

    /// The header's title as the bar shows it: the focused chat's face leading its words.
    private func makeTitleRow() -> UnsafeMutablePointer<GtkWidget> {
        let row = Gtk.box(GTK_ORIENTATION_HORIZONTAL, spacing: 8)
        gtk_widget_set_valign(headerFace.widget, GTK_ALIGN_CENTER)
        gtk_widget_set_visible(headerFace.widget, 0)
        gtk_box_append(ptr(row), headerFace.widget)
        gtk_box_append(ptr(row), titleLabel)
        titleRowHold = Gtk.WeakWidget(row)
        Gtk.onRightClick(row) { [weak self] x, y in
            Gtk.onMain { [weak self] in self?.presentFaceMenu(x: x, y: y) }
        }
        return row
    }

    /// Everything the focused chat can do and the layout's verbs, under a right click on the face
    /// in its header or the title it leads: the ⋯ button's own list, and the page that says how the
    /// face shows its effort. Said on stdout as well, since a harness cannot photograph a popover.
    func presentFaceMenu(x: Double, y: Double) {
        guard headerFaceChat != nil, let row = titleRowHold?.widget else { return }
        let power = Gtk.MenuRow(title: PowerBoard.Words.title, detail: PowerBoard.Words.summary) { [weak self] in
            self?.presentSettings(page: .power)
        }
        let sections = (chatMenuSections() + [Gtk.MenuSection(heading: nil, rows: [power])]).map { section in
            section.rows.compactMap { row in row.action.map { (title: row.title, detail: row.detail, action: $0) } }
        }
        Gtk.contextMenu(on: row, x: x, y: y, heading: headerFace.crest?.name, sections: sections)
        let said = sections.joined().map(\.title).joined(separator: " | ")
        FileHandle.standardOutput.write(Data("FACEMENU \(said)\n".utf8))
    }

    private func chatMenuSections() -> [Gtk.MenuSection] {
        let chat = activePane.actionRows().map { Gtk.MenuRow(title: $0.0, detail: $0.1, action: $0.2) }
        return [Gtk.MenuSection(heading: nil, rows: chat)] + paneMenuSections()
    }

    /// The face leading the title acts out the focused chat's turn from the facts its status band
    /// reads; another chat taking focus starts its own reading, so it never celebrates the last
    /// one's ending, and a preview or an empty pane shows no face. A pane that reads its turn
    /// before the window has tiled any pane is no window's focus yet, so it is left alone.
    func wearHeaderFace(_ pane: ChatPane, facts: StatusFacts?) {
        guard let splitHost, pane === splitHost.activePane else { return }
        guard pane.slotTitle == nil, let entry = pane.entry else {
            headerFaceChat = nil
            gtk_widget_set_visible(headerFace.widget, 0)
            return
        }
        if headerFaceChat != entry.session.id {
            headerFaceChat = entry.session.id
            headerFaceState = ChatHeaderFace()
        }
        if let facts { headerFaceState.read(facts, now: Date()) }
        let crest = AgentCrest.read(
            entry.session, agent: entry.backendType, model: pane.activeModelID,
            providerID: pane.activeSelection?.providerID,
            effort: AgentCrest.effort(of: entry))
        headerFace.show(
            crest, icon: headerFaceState.icon, settled: headerFaceState.settled, seed: entry.session.id,
            finishedAt: headerFaceState.finishedAt)
        gtk_widget_set_visible(headerFace.widget, 1)
    }

    /// Whether the title has been laid out wearing the agent of the chat called `sessionID`.
    func headerFaceShows(_ sessionID: String) -> Bool {
        headerFaceChat == sessionID && gtk_widget_get_mapped(headerFace.widget) != 0
            && gtk_widget_get_width(headerFace.widget) > 0
    }

    /// The title's face lifted out for `pane`'s climb from `old` to `new`, wearing its agent, or
    /// none when the title shows another chat or no face at all.
    func liftedFace(of pane: ChatPane, from old: PowerTier, to new: PowerTier) -> TransformationLift.Face? {
        guard pane === splitHost?.activePane, let crest = headerFace.crest, let seed = headerFaceChat,
            gtk_widget_get_visible(headerFace.widget) != 0
        else { return nil }
        return TransformationLift.Face(
            view: headerFace, before: crest.wearing(old),
            after: crest.wearing(new),
            icon: headerFaceState.settled ? nil : headerFaceState.icon, seed: seed, pane: pane.root)
    }

    /// The file tree and the terminal are workspace chrome, not pane chrome: they point at the
    /// focused pane's project, and follow focus rather than multiplying per pane.
    func workspaceSyncIfFocused(_ pane: ChatPane) {
        guard pane === activePane else { return }
        workspaceSync(pane)
    }

    func workspaceSync(_ pane: ChatPane) {
        terminal.show(
            profileID: pane.entry?.profileID, server: pane.entry?.profileName, backend: pane.backend,
            directory: pane.entry?.session.directory, sessionID: pane.entry?.session.id)
    }
}
