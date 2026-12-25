import AppKit
import CodingAgentKit
import TailscodeCore

/// The whole menu bar; every ⌘ equivalent lives here, one action per item. The key monitor
/// returns nil for ⌘ events on purpose, so these are the only owners of the command layer — and
/// validation reads the hub's state on every open, so a verb that cannot land right now says so
/// by dimming instead of failing quietly.
@MainActor
final class MainMenu: NSObject {
    private unowned let hub: MainWindowController
    private let modelMenu = NSMenu(title: Localized.text("Model"))
    private let masterTaskMenu = NSMenu(title: Localized.text("New Task With"))

    private var paneMenuHolders: [NSMenuItem] = []
    private var keepLiveItem: NSMenuItem?
    private var conversationChordItems: [(NSMenuItem, KeyAction)] = []
    private var pauseItem: NSMenuItem?
    private var agentsItem: NSMenuItem?
    private let deviceChatItem = NSMenuItem(
        title: DeviceChatWords.newChat, action: #selector(deviceChat), keyEquivalent: "")

    init(hub: MainWindowController) {
        self.hub = hub
        super.init()
        hub.onShortcutsReloaded = { [weak self] in self?.refreshPaneChords() }
    }

    func install() {
        let main = NSMenu()
        main.addItem(makeAppMenu())
        main.addItem(makeFileMenu())
        main.addItem(makeEditMenu())
        main.addItem(makeChatMenu())
        main.addItem(makeModelMenu())
        main.addItem(makeViewMenu())
        main.addItem(makeGoMenu())
        main.addItem(makeStudioMenu())
        main.addItem(makeWindowMenu())
        main.addItem(makeHelpMenu())
        NSApp.mainMenu = main
    }

    private func makeAppMenu() -> NSMenuItem {
        let menu = NSMenu()
        menu.addItem(
            withTitle: Localized.text("About Tailscode"),
            action: #selector(NSApplication.orderFrontStandardAboutPanel(_:)), keyEquivalent: "")
        menu.addItem(item(Localized.text("Software…"), #selector(software), ""))
        if ProAccess.shared.sellsPro {
            menu.addItem(item(ProOffer.title + "…", #selector(pro), ""))
        }
        menu.addItem(.separator())
        menu.addItem(item(Localized.text("Settings…"), #selector(settings), ","))
        menu.addItem(.separator())
        let services = NSMenu(title: Localized.text("Services"))
        menu.addItem(submenu(Localized.text("Services"), services))
        NSApp.servicesMenu = services
        menu.addItem(.separator())
        menu.addItem(
            withTitle: Localized.text("Hide Tailscode"), action: #selector(NSApplication.hide(_:)),
            keyEquivalent: "h")
        system(
            menu, Localized.text("Hide Others"),
            #selector(NSApplication.hideOtherApplications(_:)), "h", [.command, .option])
        system(menu, Localized.text("Show All"), #selector(NSApplication.unhideAllApplications(_:)))
        menu.addItem(.separator())
        menu.addItem(
            withTitle: Localized.text("Quit Tailscode"),
            action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        return holder(menu)
    }

    private func makeFileMenu() -> NSMenuItem {
        let menu = NSMenu(title: Localized.text("File"))
        menu.addItem(item(Localized.text("New Chat"), #selector(newChat), "n"))
        deviceChatItem.target = self
        menu.addItem(deviceChatItem)
        menu.addItem(item(Localized.text("Quick Ask…"), #selector(quickAsk), ""))
        masterTaskMenu.delegate = self
        menu.addItem(submenu(Localized.text("New Task With"), masterTaskMenu))
        menu.addItem(.separator())
        menu.addItem(item(Localized.text("Close"), #selector(closeFront(_:)), "w"))
        return holder(menu)
    }

    private func makeEditMenu() -> NSMenuItem {
        let menu = NSMenu(title: Localized.text("Edit"))
        menu.addItem(withTitle: Localized.text("Undo"), action: Selector(("undo:")), keyEquivalent: "z")
        menu.addItem(withTitle: Localized.text("Redo"), action: Selector(("redo:")), keyEquivalent: "Z")
        menu.addItem(.separator())
        menu.addItem(withTitle: Localized.text("Cut"), action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        menu.addItem(withTitle: Localized.text("Copy"), action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        menu.addItem(withTitle: Localized.text("Paste"), action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        system(
            menu, Localized.text("Paste and Match Style"),
            #selector(NSTextView.pasteAsPlainText(_:)), "V", [.command, .option])
        system(menu, Localized.text("Delete"), #selector(NSText.delete(_:)))
        menu.addItem(
            withTitle: Localized.text("Select All"), action: #selector(NSText.selectAll(_:)),
            keyEquivalent: "a")
        menu.addItem(.separator())
        let finding = NSMenu(title: Localized.text("Find"))
        finding.addItem(item(Localized.text("Find in Conversation"), #selector(find), "f"))
        finding.addItem(item(Localized.text("Find Next"), #selector(findNext), "g"))
        finding.addItem(item(Localized.text("Find Previous"), #selector(findPrevious), "G"))
        menu.addItem(submenu(Localized.text("Find"), finding))
        menu.addItem(.separator())
        menu.addItem(submenu(Localized.text("Spelling and Grammar"), spellingMenu()))
        menu.addItem(submenu(Localized.text("Substitutions"), substitutionsMenu()))
        menu.addItem(submenu(Localized.text("Transformations"), transformationsMenu()))
        menu.addItem(submenu(Localized.text("Speech"), speechMenu()))
        return holder(menu)
    }

    /// The text services every Mac text field answers — a prompt, a rename, a path — routed to
    /// whichever field is typing, as AppKit's own menus route them. The app's own defaults turn
    /// the rewrites off (see `AppDelegate.typeWhatIsTyped`), and this is where a person turns one
    /// back on for themselves.
    private func spellingMenu() -> NSMenu {
        let menu = NSMenu(title: Localized.text("Spelling and Grammar"))
        system(
            menu, Localized.text("Show Spelling and Grammar"),
            #selector(NSText.showGuessPanel(_:)), ":")
        system(
            menu, Localized.text("Check Document Now"), #selector(NSText.checkSpelling(_:)), ";")
        menu.addItem(.separator())
        system(
            menu, Localized.text("Check Spelling While Typing"),
            #selector(NSTextView.toggleContinuousSpellChecking(_:)))
        system(
            menu, Localized.text("Check Grammar With Spelling"),
            #selector(NSTextView.toggleGrammarChecking(_:)))
        system(
            menu, Localized.text("Correct Spelling Automatically"),
            #selector(NSTextView.toggleAutomaticSpellingCorrection(_:)))
        return menu
    }

    private func substitutionsMenu() -> NSMenu {
        let menu = NSMenu(title: Localized.text("Substitutions"))
        system(
            menu, Localized.text("Show Substitutions"),
            #selector(NSTextView.orderFrontSubstitutionsPanel(_:)))
        menu.addItem(.separator())
        system(
            menu, Localized.text("Smart Copy/Paste"),
            #selector(NSTextView.toggleSmartInsertDelete(_:)))
        system(
            menu, Localized.text("Smart Quotes"),
            #selector(NSTextView.toggleAutomaticQuoteSubstitution(_:)))
        system(
            menu, Localized.text("Smart Dashes"),
            #selector(NSTextView.toggleAutomaticDashSubstitution(_:)))
        system(
            menu, Localized.text("Smart Links"),
            #selector(NSTextView.toggleAutomaticLinkDetection(_:)))
        system(
            menu, Localized.text("Data Detectors"),
            #selector(NSTextView.toggleAutomaticDataDetection(_:)))
        system(
            menu, Localized.text("Text Replacement"),
            #selector(NSTextView.toggleAutomaticTextReplacement(_:)))
        return menu
    }

    private func transformationsMenu() -> NSMenu {
        let menu = NSMenu(title: Localized.text("Transformations"))
        system(menu, Localized.text("Make Upper Case"), #selector(NSResponder.uppercaseWord(_:)))
        system(menu, Localized.text("Make Lower Case"), #selector(NSResponder.lowercaseWord(_:)))
        system(menu, Localized.text("Capitalize"), #selector(NSResponder.capitalizeWord(_:)))
        return menu
    }

    private func speechMenu() -> NSMenu {
        let menu = NSMenu(title: Localized.text("Speech"))
        system(menu, Localized.text("Start Speaking"), #selector(NSTextView.startSpeaking(_:)))
        system(menu, Localized.text("Stop Speaking"), #selector(NSTextView.stopSpeaking(_:)))
        return menu
    }

    private func makeChatMenu() -> NSMenuItem {
        let menu = NSMenu(title: Localized.text("Chat"))
        menu.addItem(item(Localized.text("Send"), #selector(send), "\r"))
        menu.addItem(item(Localized.text("Stop Turn"), #selector(stop), "."))
        let leadOnly = item(Localized.text("Stop Lead Only"), #selector(stopLeadOnly), ".", [.command, .option])
        leadOnly.isAlternate = true
        menu.addItem(leadOnly)
        menu.addItem(item(ScheduleWords.askLaterMenu, #selector(askLater), "\r", [.option]))
        menu.addItem(.separator())
        conversationChordItems = [
            (bound(Localized.text("Previous Prompt"), #selector(previousPrompt), .previousPrompt), .previousPrompt),
            (bound(Localized.text("Next Prompt"), #selector(nextPrompt), .nextPrompt), .nextPrompt),
            (bound(Localized.text("Chapters…"), #selector(showChapters), .showChapters), .showChapters),
            (bound(Localized.text("Copy Last Answer"), #selector(copyLastAnswer), .copyLastAnswer), .copyLastAnswer),
            (bound(DictationReading.name, #selector(dictate), .dictate), .dictate),
        ]
        for (entry, _) in conversationChordItems { menu.addItem(entry) }
        menu.addItem(.separator())
        menu.addItem(item(Localized.text("Save"), #selector(toggleSaved), "d"))
        menu.addItem(item(Localized.text("Archive"), #selector(toggleArchived), "e"))
        menu.addItem(
            item(Localized.text("Mark as Unread"), #selector(toggleUnread), "u", [.command, .shift]))
        menu.addItem(.separator())
        menu.addItem(item(Localized.text("Rename…"), #selector(rename), "r"))
        menu.addItem(item(Localized.text("Fork"), #selector(fork), "N"))
        menu.addItem(.separator())
        menu.addItem(item(Localized.text("Hand to a Master…"), #selector(handToMaster), "e", [.command, .option]))
        menu.addItem(item(Localized.text("Make a Master from This Chat…"), #selector(makeMaster), ""))
        menu.addItem(item(Localized.text("Finish Task"), #selector(finishTask), ""))
        menu.addItem(.separator())
        menu.addItem(item(Localized.text("Copy Session ID"), #selector(copySessionID), ""))
        menu.addItem(item(Localized.text("Copy Project Path"), #selector(copyProjectPath), ""))
        menu.addItem(.separator())
        menu.addItem(
            item(
                Localized.text("Mark / Unmark"), #selector(toggleMarked), "m",
                [.command, .shift]))
        menu.addItem(
            item(Localized.text("Select All Chats"), #selector(markAll), "a", [.command, .shift]))
        menu.addItem(.separator())
        menu.addItem(item(Localized.text("Delete…"), #selector(deleteChat), "\u{08}"))
        return holder(menu)
    }

    /// The dial's verbs in the menu bar, where a person looks for what the keyboard can do: the
    /// chords shown are the ones bound right now, read from the shortcut set rather than written
    /// here, so a rebinding is honest in the menu too. The pinned pairs are re-read every time the
    /// menu opens, because pinning happens in the dial and the menu bar is built once.
    private func makeModelMenu() -> NSMenuItem {
        modelMenu.delegate = self
        modelMenu.autoenablesItems = true
        rebuildModelMenu()
        return holder(modelMenu)
    }

    private func rebuildModelMenu() {
        modelMenu.removeAllItems()
        modelMenu.addItem(item(Localized.text("Open Party"), #selector(openParty), ""))
        modelMenu.addItem(bound(Localized.text("Open Dial"), #selector(openDial), .modelDial))
        modelMenu.addItem(.separator())
        modelMenu.addItem(
            bound(Localized.text("Effort Hotter"), #selector(effortHotter), .effortHotter))
        modelMenu.addItem(
            bound(Localized.text("Effort Colder"), #selector(effortColder), .effortColder))
        modelMenu.addItem(item(Localized.text("Server Decides Effort"), #selector(serverDecides), ""))
        modelMenu.addItem(.separator())
        modelMenu.addItem(
            bound(Localized.text("Next Pinned"), #selector(nextPreset), .presetNext))
        modelMenu.addItem(
            bound(Localized.text("Previous Pinned"), #selector(previousPreset), .presetPrevious))
        modelMenu.addItem(.separator())
        let visible = hub.window?.isVisible == true
        let slots = visible ? hub.transcript.composer.partyMenuRows() : []
        let presets = visible && slots.isEmpty ? hub.transcript.composer.reachablePresets() : []
        if slots.isEmpty, presets.isEmpty {
            let empty = NSMenuItem(title: ComposerView.noPresetsHint, action: nil, keyEquivalent: "")
            empty.isEnabled = false
            modelMenu.addItem(empty)
        }
        for slot in slots {
            let number = slot.slot + 1
            let row = bound(slot.title, #selector(takePreset(_:)), .preset(number))
            row.tag = number
            row.state = slot.isCurrent ? .on : .off
            modelMenu.addItem(row)
        }
        for (index, entry) in presets.enumerated() {
            let number = index + 1
            let row =
                number <= 9
                ? bound(entry.title, #selector(takePreset(_:)), .preset(number))
                : item(entry.title, #selector(takePreset(_:)), "")
            row.tag = number
            row.state = entry.isCurrent ? .on : .off
            modelMenu.addItem(row)
        }
        modelMenu.addItem(.separator())
        modelMenu.addItem(item(Localized.text("All Models…"), #selector(allModels), ""))
    }

    /// An item wearing whatever single chord the shortcut set binds its action to, or none.
    private func bound(_ title: String, _ action: Selector, _ keyAction: KeyAction) -> NSMenuItem {
        let entry = item(title, action, "", [])
        wearChord(entry, for: keyAction)
        return entry
    }

    /// Puts whatever chord the shortcut set binds the action to on the item, or takes the old
    /// one off when the binding is gone.
    private func wearChord(_ entry: NSMenuItem, for keyAction: KeyAction) {
        entry.keyEquivalent = ""
        entry.keyEquivalentModifierMask = []
        guard let chord = hub.boundChord(for: keyAction),
            let key = Self.keyEquivalent(chord.keyval)
        else { return }
        var modifiers: NSEvent.ModifierFlags = []
        if chord.control { modifiers.insert(.control) }
        if chord.alt { modifiers.insert(.option) }
        if chord.shift { modifiers.insert(.shift) }
        entry.keyEquivalent = key
        entry.keyEquivalentModifierMask = modifiers
    }

    /// The menu bar is built once, so a shortcuts reload re-spells the View menu's pane verbs
    /// and chords in place rather than leaving the old keys on them.
    private func refreshPaneChords() {
        let fresh = paneMenuItems()
        for (old, replacement) in zip(paneMenuHolders, fresh) {
            let submenu = replacement.submenu
            replacement.submenu = nil
            old.submenu = submenu
        }
        for (entry, action) in conversationChordItems { wearChord(entry, for: action) }
        if let keepLiveItem { wearChord(keepLiveItem, for: .pinSplit) }
        if let pauseItem { wearChord(pauseItem, for: .parkSplit) }
        if let agentsItem { wearChord(agentsItem, for: .toggleAgents) }
    }

    private func paneMenuItems() -> [NSMenuItem] {
        PaneMenu.items(
            keys: { [hub] in hub.shortcutKeys(for: $0) }, verb: #selector(paneVerb(_:)),
            arrangement: #selector(paneArrangement(_:)), target: self)
    }

    private static func keyEquivalent(_ keyval: UInt32) -> String? {
        switch keyval {
        case Keymap.up: return "\u{F700}"
        case Keymap.down: return "\u{F701}"
        case 0xFF51: return "\u{F702}"
        case 0xFF53: return "\u{F703}"
        case Keymap.enter: return "\r"
        case Keymap.tab: return "\t"
        case Keymap.escape: return "\u{1B}"
        default:
            guard keyval < 0xFF00, let character = Keymap.scalar(keyval) else { return nil }
            return String(character).lowercased()
        }
    }

    private func makeViewMenu() -> NSMenuItem {
        let menu = NSMenu(title: Localized.text("View"))
        menu.addItem(
            item(Localized.text("Toggle Sidebar"), #selector(toggleSidebar), "s", [.command, .control]))
        menu.addItem(
            item(
                Localized.text("Terminal"), #selector(toggleTerminal), "t",
                [.command, .option]))
        menu.addItem(
            item(Localized.text("Archived Chats"), #selector(toggleArchiveView), "e", [.command, .shift]))
        menu.addItem(item(ChatCalendarWords.calendar, #selector(toggleCalendarView), ""))
        menu.addItem(
            item(Localized.text("Only Unread Chats"), #selector(toggleUnreadFilter), "u", [.command, .option]))
        let agents = bound(Localized.text("Open the Colosseum"), #selector(toggleAgents), .toggleAgents)
        agentsItem = agents
        menu.addItem(agents)
        menu.addItem(item(Localized.text("Show Scheduled"), #selector(showScheduled), ""))
        menu.addItem(item(Localized.text("Show Masters"), #selector(showMasters), ""))
        menu.addItem(videoForgeItem())
        menu.addItem(studioItem())
        menu.addItem(delegateItem())
        menu.addItem(.separator())
        menu.addItem(item(Localized.text("Split Right"), #selector(splitRight), "d", [.command, .shift]))
        menu.addItem(
            item(
                Localized.text("Split Down"), #selector(splitDown), "d",
                [.command, .shift, .option]))
        menu.addItem(item(Localized.text("Close Split"), #selector(closeSplit), "w", [.command, .shift]))
        menu.addItem(
            item(Localized.text("Zoom Split"), #selector(zoomSplit), "\r", [.command, .shift]))
        menu.addItem(
            item(
                Localized.text("Focus Split Left"), #selector(focusSplitLeft), "\u{F702}",
                [.command, .option]))
        menu.addItem(
            item(
                Localized.text("Focus Split Right"), #selector(focusSplitRight), "\u{F703}",
                [.command, .option]))
        menu.addItem(
            item(
                Localized.text("Focus Split Above"), #selector(focusSplitUp), "\u{F700}",
                [.command, .option]))
        menu.addItem(
            item(
                Localized.text("Focus Split Below"), #selector(focusSplitDown), "\u{F701}",
                [.command, .option]))
        menu.addItem(item(Localized.text("Swap Split"), #selector(exchangeSplit), ""))
        menu.addItem(item(Localized.text("Even Out Splits"), #selector(equalizeSplits), ""))
        paneMenuHolders = paneMenuItems()
        for holder in paneMenuHolders {
            menu.addItem(holder)
        }
        menu.addItem(item(Localized.text("Next Pane"), #selector(nextPane), "]", [.command, .option]))
        menu.addItem(
            item(Localized.text("Previous Pane"), #selector(previousPane), "[", [.command, .option]))
        let keepLive = bound(Localized.text("Keep Live"), #selector(keepPaneLive), .pinSplit)
        let pause = bound(Localized.text("Pause Pane"), #selector(pausePane), .parkSplit)
        keepLiveItem = keepLive
        pauseItem = pause
        menu.addItem(keepLive)
        menu.addItem(pause)
        menu.addItem(.separator())
        menu.addItem(item(Localized.text("Zoom In"), #selector(zoomIn), "+"))
        let unshifted = item(Localized.text("Zoom In"), #selector(zoomIn), "=")
        unshifted.isHidden = true
        unshifted.allowsKeyEquivalentWhenHidden = true
        menu.addItem(unshifted)
        menu.addItem(item(Localized.text("Zoom Out"), #selector(zoomOut), "-"))
        menu.addItem(item(Localized.text("Actual Size"), #selector(zoomReset), "0"))
        menu.addItem(item(Localized.text("Type Size…"), #selector(typeSize), ""))
        menu.addItem(item(Localized.text("Show Ironwit"), #selector(toggleBrain), ""))
        menu.addItem(
            item(
                Localized.text("Open or Close Ironwit on the Latest Turn"), #selector(toggleNewestBrain), "b",
                [.command, .option]))
        menu.addItem(.separator())
        menu.addItem(item(Localized.text("The month in numbers"), #selector(monthInNumbers), ""))
        menu.addItem(.separator())
        menu.addItem(item(Localized.text("Shortcuts Cheatsheet"), #selector(cheatsheet), "/"))
        menu.addItem(.separator())
        system(
            menu, Localized.text("Enter Full Screen"), #selector(NSWindow.toggleFullScreen(_:)),
            "f", [.command, .control])
        return holder(menu)
    }

    private func makeGoMenu() -> NSMenuItem {
        let menu = NSMenu(title: Localized.text("Go"))
        menu.addItem(item(Localized.text("Next Chat"), #selector(nextChat), "]"))
        menu.addItem(item(Localized.text("Previous Chat"), #selector(previousChat), "["))
        return holder(menu)
    }

    /// The Studio's verbs in the menu bar, where a person looks for what the keyboard can do. They
    /// answer for the Studio that has focus — the sheet's, or a pane that paints — and dim anywhere
    /// else. The chords that are also a conversation's (⌘↩ sends, ⌘. stops a turn, ⌘E archives, ⌘⇧E
    /// lists the archive) read as the Studio's only while it is in front: with the sheet up the
    /// conversation's items are disabled, so the Studio's are the only ones left to answer them. The
    /// keys with no ⌘ in them (the arrows, Space and Delete) cannot be key equivalents without taking
    /// them from every text field, so each item wears its key in its title the way the pane verbs do.
    private func makeStudioMenu() -> NSMenuItem {
        let menu = NSMenu(title: Localized.text("Studio"))
        menu.autoenablesItems = true
        for key in StudioKey.inMenu {
            menu.addItem(studioEntry(for: key))
            if key == .again || key == .videoLane || key == .nextTile {
                menu.addItem(.separator())
            }
        }
        return holder(menu)
    }

    private func studioEntry(for key: StudioKey) -> NSMenuItem {
        let chord = key.chord
        let title = key.title
        guard chord.command else {
            let entry = item(
                title + "   " + StudioMenuWords.keyHint(key), #selector(studioVerb(_:)), "", [])
            entry.tag = StudioKey.allCases.firstIndex(of: key) ?? 0
            return entry
        }
        let entry = item(
            title, #selector(studioVerb(_:)), chord.key,
            chord.shift ? [.command, .shift] : [.command])
        entry.tag = StudioKey.allCases.firstIndex(of: key) ?? 0
        return entry
    }

    private func studioItem() -> NSMenuItem {
        let entry = item(Localized.text("Studio"), #selector(openStudio), "i", [.command, .option])
        entry.toolTip = ImageGenEntryPoint.tooltip(configured: true)
        return entry
    }

    private func makeWindowMenu() -> NSMenuItem {
        let menu = NSMenu(title: Localized.text("Window"))
        menu.addItem(
            withTitle: Localized.text("Minimize"),
            action: #selector(NSWindow.performMiniaturize(_:)), keyEquivalent: "m")
        menu.addItem(
            withTitle: Localized.text("Zoom"), action: #selector(NSWindow.performZoom(_:)),
            keyEquivalent: "")
        menu.addItem(.separator())
        menu.addItem(
            withTitle: Localized.text("Bring All to Front"),
            action: #selector(NSApplication.arrangeInFront(_:)), keyEquivalent: "")
        NSApp.windowsMenu = menu
        return holder(menu)
    }

    /// The bug board adds its own item to this menu, so a copy that has one does not also send people to
    /// GitHub, which wants an account and shows what they write to everyone.
    private func makeHelpMenu() -> NSMenuItem {
        let menu = NSMenu(title: Localized.text("Help"))
        menu.addItem(item(FeatureGuide.title, #selector(guide), ""))
        menu.addItem(item(Localized.text("Keyboard Shortcuts"), #selector(cheatsheet), ""))
        menu.addItem(.separator())
        if TailscodeMidgar.shared.services == nil {
            menu.addItem(item(Localized.text("Report an Issue…"), #selector(reportIssue), ""))
        }
        menu.addItem(item(Localized.text("Privacy Policy"), #selector(privacy), ""))
        menu.addItem(.separator())
        menu.addItem(item(Localized.text("Tailscode on iPhone…"), #selector(phoneCode), ""))
        #if TAILSCODE_MAS
            menu.addItem(item(Localized.text("Rate Tailscode…"), #selector(rate), ""))
        #endif
        menu.addItem(MacStoreDoors.shareMenuItem())
        NSApp.helpMenu = menu
        return holder(menu)
    }

    /// Which shortcut each Command key stands beside, so a button can wear the one that works.
    static let shortcuts: [(String, Selector)] = [
        ("chat.new", #selector(newChat)), ("app.settings", #selector(settings)), ("find.open", #selector(find)),
        ("composer.send", #selector(send)), ("turn.stop", #selector(stop)), ("chat.save", #selector(toggleSaved)),
        ("chat.archive", #selector(toggleArchived)), ("chat.unread", #selector(toggleUnread)),
        ("chat.rename", #selector(rename)), ("chat.fork", #selector(fork)), ("chat.mark", #selector(toggleMarked)),
        ("chat.markAll", #selector(markAll)), ("chat.delete", #selector(deleteChat)),
        ("pane.sidebar", #selector(toggleSidebar)), ("pane.terminal", #selector(toggleTerminal)),
        ("chat.archiveView", #selector(toggleArchiveView)), ("chat.unreadFilter", #selector(toggleUnreadFilter)),
        ("split.right", #selector(splitRight)), ("split.down", #selector(splitDown)),
        ("split.close", #selector(closeSplit)), ("split.zoom", #selector(zoomSplit)),
        ("split.focusLeft", #selector(focusSplitLeft)), ("split.focusRight", #selector(focusSplitRight)),
        ("split.focusUp", #selector(focusSplitUp)), ("split.focusDown", #selector(focusSplitDown)),
        ("split.cycle", #selector(nextPane)), ("split.cycleBack", #selector(previousPane)),
        ("chat.next", #selector(nextChat)), ("chat.previous", #selector(previousChat)),
        ("zoom.in", #selector(zoomIn)), ("zoom.out", #selector(zoomOut)), ("zoom.reset", #selector(zoomReset)),
        ("help.toggle", #selector(cheatsheet)), ("app.fullscreen", #selector(NSWindow.toggleFullScreen(_:))),
    ]

    /// Where a person goes for help, the same pages the phone's settings link to.
    private enum Link {
        static let privacy = URL(string: "https://midgarcorp.cc/tailscode/privacy")!
        static let issue = URL(string: "https://github.com/guitaripod/Tailscode/issues/new")!
    }

    /// The forge's keyboard route, which stays alongside the toolbar control rather than being the
    /// only way in. Named by `ForgeEntryPoint` rather than by this menu, and explained by the one
    /// sentence that cannot go stale: the menu bar is built once at launch, so the tooltip that
    /// changes when a renderer is set up belongs on the control that redraws itself, not here.
    /// The dispatcher's keyboard route, beside the forge's: a packet is a task you start and watch,
    /// so it opens in its own window over the work rather than in a pane.
    private func delegateItem() -> NSMenuItem {
        let entry = item(DelegateEntryPoint.menuTitle, #selector(openDelegate), "d", [.command, .option])
        entry.toolTip = DelegateEntryPoint.subtitle
        return entry
    }

    private func videoForgeItem() -> NSMenuItem {
        let entry = item(ForgeEntryPoint.menuTitle, #selector(videoForge), "v", [.command, .option])
        entry.toolTip = ForgeSurface.subtitle
        return entry
    }

    private func holder(_ menu: NSMenu) -> NSMenuItem {
        let holder = NSMenuItem()
        holder.submenu = menu
        return holder
    }

    private func submenu(_ title: String, _ menu: NSMenu) -> NSMenuItem {
        let holder = NSMenuItem(title: title, action: nil, keyEquivalent: "")
        holder.submenu = menu
        return holder
    }

    /// An item AppKit answers through the responder chain — the text field that is typing, the
    /// window that is key, the application — rather than this menu.
    private func system(
        _ menu: NSMenu, _ title: String, _ action: Selector, _ key: String = "",
        _ modifiers: NSEvent.ModifierFlags = [.command]
    ) {
        let entry = NSMenuItem(title: title, action: action, keyEquivalent: key)
        if !key.isEmpty { entry.keyEquivalentModifierMask = modifiers }
        menu.addItem(entry)
    }

    private func item(
        _ title: String, _ action: Selector, _ key: String,
        _ modifiers: NSEvent.ModifierFlags = [.command]
    ) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: key)
        item.keyEquivalentModifierMask = modifiers
        item.target = self
        return item
    }

    /// A verb about the conversations acts in the window that holds them, so a window that was
    /// closed is brought back first: the menu bar stays when the window goes.
    private func run(_ action: KeyAction) {
        if hub.window?.isVisible != true { hub.showWindow(nil) }
        _ = hub.perform(action)
    }

    @objc private func openDial() { run(.modelDial) }
    @objc private func effortHotter() { run(.effortHotter) }
    @objc private func effortColder() { run(.effortColder) }
    @objc private func nextPreset() { run(.presetNext) }
    @objc private func previousPreset() { run(.presetPrevious) }
    @objc private func takePreset(_ sender: NSMenuItem) { run(.preset(sender.tag)) }
    @objc private func serverDecides() { hub.transcript.composer.setServerDecidesEffort() }
    @objc private func openParty() { hub.transcript.composer.openModelParty() }

    @objc private func allModels() { hub.transcript.composer.openModelChooser() }
    @objc private func quickAsk() { hub.summonQuickAsk() }
    @objc private func findNext() { hub.transcript.stepFind(by: 1) }
    @objc private func findPrevious() { hub.transcript.stepFind(by: -1) }
    @objc private func reportIssue() { NSWorkspace.shared.open(Link.issue) }
    @objc private func privacy() { NSWorkspace.shared.open(Link.privacy) }

    @objc private func phoneCode() { MacPhoneCodeWindow.present() }

    #if TAILSCODE_MAS
        @objc private func rate() { MacStoreDoors.rate() }
    #endif
    @objc private func settings() { hub.presentPreferences() }
    @objc private func typeSize() { hub.presentPreferences(typeSize: true) }
    @objc private func pro() { hub.presentPro(placement: .settings) }
    @objc private func software() { hub.presentUpdates() }
    @objc private func newChat() { run(.newChat) }
    @objc private func find() { run(.findInConversation) }
    @objc private func send() { run(.send) }
    @objc private func stop() { hub.transcript.stopTurn() }
    @objc private func stopLeadOnly() { hub.transcript.stopTurn(keepingPeers: true) }
    @objc private func previousPrompt() { run(.previousPrompt) }
    @objc private func nextPrompt() { run(.nextPrompt) }
    @objc private func showChapters() { run(.showChapters) }
    @objc private func copyLastAnswer() { run(.copyLastAnswer) }
    @objc private func dictate() {
        if let panel = NSApp.keyWindow as? QuickAskPanel {
            panel.dictation.toggle()
        } else {
            hub.transcript.composer.dictation.toggle()
        }
    }
    @objc private func toggleSaved() { run(.toggleSaved) }
    @objc private func toggleArchived() { run(.archiveSelected) }
    @objc private func toggleUnread() { run(.toggleUnreadSelected) }
    @objc private func rename() { run(.renameSelected) }
    @objc private func fork() { run(.forkSelected) }
    @objc private func copySessionID() { run(.copySessionID) }
    @objc private func copyProjectPath() { run(.copyProjectPath) }
    @objc private func deleteChat() {
        if hub.window?.isVisible != true { hub.showWindow(nil) }
        hub.deleteChatInHand()
    }
    @objc private func toggleMarked() { run(.toggleMarked) }
    @objc private func markAll() { run(.toggleMarkAll) }
    @objc private func toggleSidebar() { run(.toggleSidebar) }
    @objc private func toggleTerminal() { run(.toggleTerminal) }
    @objc private func toggleArchiveView() { run(.toggleArchiveView) }
    @objc private func toggleCalendarView() { run(.toggleCalendar) }
    @objc private func toggleUnreadFilter() { run(.toggleUnreadFilter) }
    @objc private func toggleAgents() { hub.toggleAgents() }
    @objc private func showScheduled() { hub.presentScheduled() }
    @objc private func showMasters() { hub.presentMasters() }
    @objc private func handToMaster() {
        if hub.window?.isVisible != true { hub.showWindow(nil) }
        hub.handToMaster()
    }
    @objc private func makeMaster() {
        if hub.window?.isVisible != true { hub.showWindow(nil) }
        hub.makeMasterFromChat()
    }
    @objc private func finishTask() { hub.finishExpertTask() }
    @objc fileprivate func newTaskWith(_ sender: NSMenuItem) {
        guard let id = sender.representedObject as? String, let row = MasterDesk.shared.row(id: id) else { return }
        hub.presentMasterTask(row)
    }
    @objc private func askLater() {
        if hub.window?.isVisible != true { hub.showWindow(nil) }
        hub.presentAskLater()
    }
    @objc private func toggleBrain() {
        ActivityStyleSetting.set(MacBrain.style == .brain ? .lines : .brain)
    }
    @objc private func toggleNewestBrain() { hub.transcript.brains.toggleNewest() }
    @objc private func videoForge() { hub.presentForge() }
    @objc private func openStudio() { hub.presentStudio() }

    /// Close is a sheet's before it is the window's: with a sheet up, the chord Core names for it
    /// closes the top sheet only, and only the next press — or the window's own close button — closes
    /// the one beneath it or the window. The chord is read off this item's own key equivalent, so a rebinding stays honest.
    @objc private func closeFront(_ sender: NSMenuItem) {
        let mask = sender.keyEquivalentModifierMask
        let scalar = sender.keyEquivalent.unicodeScalars.first.map { UInt32($0.value) } ?? 0
        let state =
            (mask.contains(.control) ? KeyChord.controlMask : 0) | (mask.contains(.shift) ? KeyChord.shiftMask : 0)
            | (mask.contains(.option) ? KeyChord.altMask : 0)
        if let chord = KeyChord.canonical(keyval: scalar, state: state),
            SheetStack.shared.closesTop(
                chord: chord, command: mask.contains(.command), keyWindow: NSApp.keyWindow)
        {
            return
        }
        (NSApp.keyWindow ?? NSApp.mainWindow)?.performClose(sender)
    }

    @objc private func studioVerb(_ sender: NSMenuItem) {
        let keys = StudioKey.allCases
        guard keys.indices.contains(sender.tag),
            let workspace = StudioWorkspaceView.current(in: NSApp.keyWindow)
        else { return }
        workspace.perform(keys[sender.tag])
    }

    @objc private func openDelegate() { hub.presentDelegate() }
    @objc private func zoomIn() { run(.zoomIn) }
    @objc private func zoomOut() { run(.zoomOut) }
    @objc private func zoomReset() { run(.zoomReset) }
    @objc private func cheatsheet() { run(.toggleHelp) }
    @objc private func guide() { MacGuide.open() }
    @objc private func deviceChat() { hub.startDeviceChat() }
    @objc private func monthInNumbers() { hub.presentAnalytics() }
    @objc private func nextChat() { run(.selectNext) }
    @objc private func previousChat() { run(.selectPrevious) }
    @objc fileprivate func splitRight() { run(.splitPane(.horizontal)) }
    @objc fileprivate func splitDown() { run(.splitPane(.vertical)) }
    @objc fileprivate func closeSplit() { run(.closeSplit) }
    @objc fileprivate func zoomSplit() { run(.zoomSplit) }
    @objc fileprivate func focusSplitLeft() { run(.focusSplit(.left)) }
    @objc fileprivate func focusSplitRight() { run(.focusSplit(.right)) }
    @objc fileprivate func focusSplitUp() { run(.focusSplit(.up)) }
    @objc fileprivate func focusSplitDown() { run(.focusSplit(.down)) }
    @objc fileprivate func exchangeSplit() { run(.exchangeSplit) }
    @objc fileprivate func equalizeSplits() { run(.equalizeSplits) }

    @objc fileprivate func paneVerb(_ sender: NSMenuItem) {
        guard let action = sender.representedObject as? KeyAction else { return }
        run(action)
    }

    @objc fileprivate func paneArrangement(_ sender: NSMenuItem) {
        guard let shape = sender.representedObject as? SplitArrangement else { return }
        if hub.window?.isVisible != true { hub.showWindow(nil) }
        hub.arrangeSplits(shape)
    }

    @objc fileprivate func nextPane() { run(.cycleSplit(true)) }
    @objc fileprivate func previousPane() { run(.cycleSplit(false)) }
    @objc fileprivate func keepPaneLive() { run(.pinSplit) }
    @objc fileprivate func pausePane() { run(.parkSplit) }
}

extension MainMenu: NSMenuItemValidation {
    /// The chat verbs answer for the chat that is open: absent one, they dim; Save and Mark
    /// Unread also flip their titles to describe the state they would leave behind, and Rename
    /// and Fork answer for what the server can actually do. Held marks outrank the open chat for
    /// the one verb a set changes the meaning of: Delete says how many it would take and stays
    /// reachable without an open chat, so the number is read before the menu is chosen, never
    /// after.
    func validateMenuItem(_ menuItem: NSMenuItem) -> Bool {
        if !SheetStack.shared.conversationChordsEnabled, let action = menuItem.action,
            !Self.answersWhileStudioIsUp(action)
        {
            return false
        }
        let treeVerbs: Set<Selector> = [
            #selector(closeSplit), #selector(zoomSplit), #selector(focusSplitLeft),
            #selector(focusSplitRight), #selector(focusSplitUp), #selector(focusSplitDown),
            #selector(exchangeSplit), #selector(equalizeSplits),
        ]
        if let action = menuItem.action, treeVerbs.contains(action) {
            return hub.splitPanes.paneCount > 1
        }
        if menuItem === deviceChatItem {
            menuItem.isHidden = !ServerDirectory.shared.offersDeviceChat
            return ServerDirectory.shared.answersOnDevice
        }
        if menuItem.action == #selector(studioVerb(_:)) {
            let keys = StudioKey.allCases
            guard keys.indices.contains(menuItem.tag),
                let workspace = StudioWorkspaceView.current(in: NSApp.keyWindow)
            else { return false }
            let key = keys[menuItem.tag]
            if let lane = workspace.lane {
                let hint = StudioMenuWords.keyHint(key)
                menuItem.title =
                    lane.title(of: key) + (key.chord.command || hint.isEmpty ? "" : "   " + hint)
            }
            return workspace.offers(key)
        }
        if menuItem.action == #selector(paneVerb(_:)) || menuItem.action == #selector(paneArrangement(_:))
        {
            if let shape = menuItem.representedObject as? SplitArrangement {
                menuItem.state =
                    SplitEven.shape(of: hub.splitPanes.layout) == shape ? .on : .off
            }
            return hub.splitPanes.paneCount > 1
        }
        if menuItem.action == #selector(keepPaneLive) {
            menuItem.state = hub.splitPanes.activeIsPinned ? .on : .off
            return hub.splitPanes.supportsDensity && hub.splitPanes.paneCount > 1
        }
        if menuItem.action == #selector(pausePane) {
            menuItem.state = hub.splitPanes.activeIsParked ? .on : .off
            return hub.splitPanes.supportsDensity && hub.splitPanes.paneCount > 1
                && hub.currentEntry != nil
        }
        if menuItem.action == #selector(nextPane) || menuItem.action == #selector(previousPane) {
            return hub.splitPanes.paneCount > 1
        }
        let modelVerbs: Set<Selector> = [
            #selector(openParty), #selector(openDial), #selector(effortHotter),
            #selector(effortColder), #selector(nextPreset), #selector(previousPreset),
            #selector(takePreset(_:)), #selector(serverDecides), #selector(allModels),
        ]
        if let action = menuItem.action, modelVerbs.contains(action) {
            return hub.window?.isKeyWindow == true && hub.currentEntry != nil
        }
        if menuItem.action == #selector(handToMaster) { return hub.canHandToMaster }
        if menuItem.action == #selector(makeMaster) { return hub.canMakeMasterFromChat }
        if menuItem.action == #selector(finishTask) { return hub.canFinishMasterTask }
        if menuItem.action == #selector(findNext) || menuItem.action == #selector(findPrevious) {
            return hub.window?.isVisible == true && hub.transcript.canStepFind
        }
        let marked = hub.sidebar.markedCount
        let chatVerbs: Set<Selector> = [
            #selector(send), #selector(stop), #selector(stopLeadOnly), #selector(toggleSaved), #selector(toggleArchived),
            #selector(toggleUnread), #selector(rename), #selector(fork),
            #selector(copySessionID), #selector(copyProjectPath), #selector(deleteChat),
            #selector(find),
        ]
        if menuItem.action == #selector(toggleSidebar) {
            menuItem.state = hub.sidebarShown ? .on : .off
        }
        if menuItem.action == #selector(toggleTerminal) {
            menuItem.state = hub.terminalShown ? .on : .off
        }
        if menuItem.action == #selector(toggleAgents) {
            menuItem.state = hub.colosseum?.isUp == true ? .on : .off
        }
        if menuItem.action == #selector(toggleArchiveView) {
            menuItem.state = hub.sidebar.showingArchive ? .on : .off
        }
        if menuItem.action == #selector(toggleCalendarView) {
            menuItem.state = hub.sidebar.calendarFocus == nil ? .off : .on
        }
        if menuItem.action == #selector(toggleUnreadFilter) {
            menuItem.state = hub.sidebar.listFilter.unreadOnly ? .on : .off
        }
        if menuItem.action == #selector(toggleNewestBrain) {
            let brains = hub.transcript.brains
            menuItem.title =
                brains.openTurnID == nil
                ? Localized.text("Open Ironwit on the Latest Turn") : Localized.text("Close Ironwit")
            return brains.isActive && brains.order.last != nil
        }
        if menuItem.action == #selector(toggleBrain) {
            menuItem.state = MacBrain.style == .brain && MacBrain.isAvailable ? .on : .off
            return MacBrain.isAvailable
        }
        guard let action = menuItem.action, chatVerbs.contains(action) else { return true }
        if action == #selector(deleteChat), NSApp.keyWindow?.firstResponder is NSText {
            return false
        }
        if let id = Self.shortcuts.first(where: { $0.1 == action })?.0,
            let verb = hub.sidebar.offeredVerbs(or: hub.chatInHand).first(where: { $0.shortcut == id })
        {
            menuItem.title = Self.words(for: verb, marked: marked)
            return marked > 0 || hub.chatInHand != nil
        }
        if [#selector(send), #selector(stop), #selector(stopLeadOnly), #selector(find)].contains(action) {
            guard hub.currentEntry != nil else { return false }
            return action != #selector(stop) || hub.transcript.currentState?.status == .running
        }
        switch action {
        case #selector(rename): return hub.backendInHand?.capabilities.supportsRenaming == true
        case #selector(fork): return hub.backendInHand?.capabilities.supportsForking == true
        case #selector(copyProjectPath): return hub.chatInHand?.session.directory != nil
        default: return hub.chatInHand != nil
        }
    }

    /// The words of a verb that says what it would do now, to every marked chat or to the one in hand.
    private static func words(for verb: BulkChatAction, marked: Int) -> String {
        switch verb {
        case .save: Localized.text("Save")
        case .unsave: Localized.text("Unsave")
        case .archive: Localized.text("Archive")
        case .unarchive: Localized.text("Unarchive")
        case .markRead: Localized.text("Mark as Read")
        case .markUnread: Localized.text("Mark as Unread")
        case .delete: marked > 0 ? BulkChatCopy.button(verb, count: marked) + "…" : Localized.text("Delete…")
        case .resume, .status: verb.nudge?.title ?? ""
        }
    }

    /// What this menu still answers while the Studio is up: the allow-list, because a verb that acts
    /// on the conversation or on the window's panes must never reach a chat nobody can see the focus
    /// of. The Studio's own verbs and the ways in to it, Close (which closes the sheet first), and the
    /// help pages are the only ones; Quit, Hide, Minimize, Zoom, Full Screen and the Edit menu's
    /// standard actions are the responder chain's and never come through here.
    static func answersWhileStudioIsUp(_ action: Selector) -> Bool {
        let allowed: Set<Selector> = [
            #selector(studioVerb(_:)), #selector(openStudio), #selector(videoForge),
            #selector(closeFront(_:)), #selector(reportIssue), #selector(privacy),
        ]
        return allowed.contains(action)
    }
}

extension MainMenu: NSMenuDelegate {
    func menuNeedsUpdate(_ menu: NSMenu) {
        if menu === masterTaskMenu {
            rebuildMasterTaskMenu()
            return
        }
        guard menu === modelMenu else { return }
        rebuildModelMenu()
    }

    /// New Task With: every master every machine keeps, by its mark and name.
    private func rebuildMasterTaskMenu() {
        masterTaskMenu.removeAllItems()
        let rows = MasterDesk.shared.board.rows
        guard !rows.isEmpty else {
            let none = NSMenuItem(title: MasterWords.empty, action: nil, keyEquivalent: "")
            none.isEnabled = false
            masterTaskMenu.addItem(none)
            return
        }
        let machines = Set(rows.map(\.profileID)).count
        for row in rows {
            let entry = NSMenuItem(
                title: (machines > 1 ? "\(row.master.name) · \(row.machine)" : row.master.name) + "…",
                action: #selector(newTaskWith(_:)), keyEquivalent: "")
            entry.image = MasterMarkView.image(row, side: 16)
            entry.representedObject = row.id
            entry.target = self
            masterTaskMenu.addItem(entry)
        }
    }
}
