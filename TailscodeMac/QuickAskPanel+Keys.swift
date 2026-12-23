import AppKit
import CodingAgentKit
import CodingAgentKitApple
import TailscodeCore

extension QuickAskPanel {
    /// Where the keyboard is, as far as the table of keys is concerned: in a shell while the drawer is
    /// up, and in a box of words the rest of the time.
    var keyContext: KeyContext { terminalDrawerActive ? .terminal : .insert }

    /// Whether one of the panel's own keys gets through from where the keyboard is now. Tab is the
    /// command list's while that offers something, and has nowhere to go with a single server.
    func hears(_ key: SurfaceKey) -> Bool {
        guard !terminalDrawerActive, !asking else { return false }
        return key.chord.keyval != Keymap.tab || (completionMatches.isEmpty && servers.count > 1)
    }

    /// The keys the box itself owes an answer to. Return is the send unless the settings say
    /// otherwise and shift always writes the line break — the same bargain the chat's own box
    /// makes — and vim, when it is on, is the same engine wearing the same modes, so escape
    /// leaves insert before it closes the panel.
    ///
    /// The list, while it is up, answers first, and escape closes it before it closes the panel, since
    /// a question is lost the moment nobody thought to keep it. Nothing is taken while the list is down.
    ///
    /// Tab, with no list to walk, moves the aim to the next server and shift-Tab to the one
    /// before, the way the Linux window spends the key: a question has no use for a tab character
    /// and the field is the only thing on the panel worth focusing, so the key is free to be the
    /// fastest way from one machine to the next.
    ///
    /// The dial's chords are the panel's own rather than the registry's, because the panel is
    /// not the window the registry serves: ⌃⌥↑↓ step the level the way the composer's do, and
    /// ⌥M or ⌥E — the key the effort menu used to answer to — open the dial. While the dial is
    /// open its keys arrive at the popover's own window, so nothing here sees them. The party's
    /// slot chords and the ring are the registry's, asked of the shortcut set rather than spelled
    /// here, so a chord a person rebound is the chord that works.
    func installMonitor() {
        keyMonitor = EventLine.add(.keyDown) { [weak self] event in
            guard let self, event.window === self, !self.asking, !self.editor.isComposing else {
                return event
            }
            if self.terminalDrawerActive {
                if self.handleTerminalKey(event, context: .terminal) { return nil }
                return event
            }
            if self.comesBackToTheBox(), event.keyCode == 53 { return nil }
            if self.handleTerminalKey(event, context: .insert) { return nil }
            if self.handleAttachKey(event) { return nil }
            let flags = event.modifierFlags
            let control = flags.contains(.control)
            let shift = flags.contains(.shift)
            let option = flags.contains(.option)
            let isReturn = event.keyCode == 36 || event.keyCode == 76
            if self.handleDictationKey(event, isReturn: isReturn, option: option) { return nil }
            if self.completion.isShowing, self.handleCompletionKey(event) { return nil }
            if self.handleListKey(event) { return nil }
            if self.handleDialKey(event) { return nil }
            if self.handlePartyKey(event) { return nil }
            if event.keyCode == 48, !control, !flags.contains(.command), !option,
                self.servers.count > 1
            {
                self.cycleServer(by: shift ? -1 : 1)
                return nil
            }
            if isReturn, option, !control, !flags.contains(.command) {
                self.submitToParty()
                return nil
            }
            if self.vimTakes(event) { return nil }
            if isReturn, !shift, PromptEditor.sendOnReturn || control {
                self.submit()
                return nil
            }
            return event
        }
        releaseMonitor = NSEvent.addLocalMonitorForEvents(matching: [.keyUp, .flagsChanged]) { [weak self] event in
            guard let self, event.window === self else { return event }
            if self.terminalDrawerActive { return event }
            self.dictation.keyReleased(keyCode: event.type == .keyUp ? event.keyCode : nil, flags: event.modifierFlags)
            return event
        }
    }

    /// A key that neither moves the ring around the panel's buttons nor presses the one it is on is for
    /// the question: the box has the keyboard again before the key reaches it. Escape does only that.
    private func comesBackToTheBox() -> Bool {
        guard KeyLayer.shared.walk?.window === self else { return false }
        KeyLayer.shared.stopWalking()
        makeFirstResponder(editor.textView)
        return true
    }

    /// The microphone's keys come before every other: while a take is open Esc throws it away
    /// rather than closing the panel, Return settles it and asks, and ⌥Return keeps what is shown
    /// and asks the party. The dictation chord is the registry's, so a rebound chord is the one
    /// that listens here too.
    func handleDictationKey(_ event: NSEvent, isReturn: Bool, option: Bool) -> Bool {
        if dictation.isOpen, isReturn, option {
            dictation.stopKeepingShown()
            submitToParty()
            return true
        }
        if dictation.handleKey(event) { return true }
        guard let chord = MacKeys.chord(for: event),
            case .run(.dictate) = shortcuts.resolve(chord, context: .insert, pending: [], awaitingApproval: false)
        else { return false }
        dictation.chordDown(keyCode: event.keyCode)
        return true
    }

    /// The key that attaches files in a chat attaches them here too.
    private func handleAttachKey(_ event: NSEvent) -> Bool {
        guard let chord = MacKeys.chord(for: event),
            case .run(.attach) = shortcuts.resolve(chord, context: .insert, pending: [], awaitingApproval: false)
        else { return false }
        attachButton.performClick(nil)
        return true
    }

    /// The list's keys: ↓ and ↑ (or ⌃N and ⌃P) walk it — with words typed, only from where
    /// `walksList` says the box is done with the arrow — and Return runs the line the keyboard
    /// stands on, which with words typed hands them to that verb.
    private func handleListKey(_ event: NSEvent) -> Bool {
        let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
            .subtracting([.capsLock, .numericPad, .function])
        let letter = event.charactersIgnoringModifiers?.lowercased()
        let down = (flags.isEmpty && event.keyCode == 125) || (flags == .control && letter == "n")
        let up = (flags.isEmpty && event.keyCode == 126) || (flags == .control && letter == "p")
        if down || up, walksList(down: down) {
            moveSelection(by: down ? 1 : -1)
            return true
        }
        if flags.isEmpty, event.keyCode == 36 || event.keyCode == 76, menuCursor.index != nil {
            runSelected()
            return true
        }
        return false
    }

    /// ⌃⌥↑ hotter, ⌃⌥↓ colder, ⌥M or ⌥E the dial. A ⌘ chord is the menu bar's and a bare arrow
    /// the field's, so both modifiers are demanded of the arrows and exactly option of the letters.
    private func handleDialKey(_ event: NSEvent) -> Bool {
        let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        guard !flags.contains(.command) else { return false }
        let modifiers = flags.subtracting([.shift, .capsLock, .numericPad, .function])
        if modifiers == [.control, .option] {
            switch event.keyCode {
            case 126:
                stepEffort(by: 1)
                return true
            case 125:
                stepEffort(by: -1)
                return true
            default:
                return false
            }
        }
        guard modifiers == [.option], let letter = event.charactersIgnoringModifiers?.lowercased(),
            letter == "m" || letter == "e"
        else { return false }
        chooseModel()
        return true
    }

    /// The walk, and only the walk: a key is taken while there are rows to move through, so past
    /// the command's name — where the list is showing one signature rather than a choice — enter
    /// still sends and tab still belongs to the panel. Escape closes whatever the list is showing,
    /// because the panel's own escape is the one that throws the question away, and with vim on it
    /// leaves INSERT in the same press, the way vim closes a menu of its own.
    private func handleCompletionKey(_ event: NSEvent) -> Bool {
        let flags = event.modifierFlags
        guard !flags.contains(.command), !flags.contains(.option) else { return false }
        if event.keyCode == 53 {
            dismissCompletion()
            return !editor.hasVim
        }
        guard !completionMatches.isEmpty else { return false }
        switch event.keyCode {
        case 48:
            if flags.contains(.shift) { moveCompletion(by: -1) } else { acceptCompletion() }
            return true
        case 36, 76:
            acceptCompletion()
            return true
        case 125:
            moveCompletion(by: 1)
            return true
        case 126:
            moveCompletion(by: -1)
            return true
        default:
            break
        }
        guard flags.contains(.control), let letter = event.charactersIgnoringModifiers?.lowercased()
        else { return false }
        if letter == "n" {
            moveCompletion(by: 1)
            return true
        }
        if letter == "p" {
            moveCompletion(by: -1)
            return true
        }
        return false
    }

    /// The catalog this ask can offer: what the aimed machine last published, read from memory so
    /// the first keystroke is never blank, minus the commands that read a transcript — the chat
    /// this send mints has none — and nothing at all from a server whose agent has no commands.
    /// The fetch carries no directory, because a quick ask has no project.
    func refreshCommands() {
        let server = targetServer
        commandFetch?.cancel()
        guard let backend = ServerDirectory.shared.backend(for: server),
            backend.capabilities.supportsCommands
        else {
            commands = []
            updateSlashCompletion()
            return
        }
        commands = CommandCatalogStore.forQuickAsk(CommandCatalogStore.cached(server.id))
        updateSlashCompletion()
        commandFetch = Task { [weak self] in
            let fetched = await CommandCatalogStore.refresh(profileID: server.id, backend: backend)
            guard let self, !Task.isCancelled, self.targetServer.id == server.id else { return }
            self.commands = CommandCatalogStore.forQuickAsk(fetched)
            self.updateSlashCompletion()
        }
    }

    /// Which row is highlighted is kept by which command it is, never by where it sat: a narrowing
    /// keystroke re-ranks and shortens the list, and an index would quietly move the highlight onto
    /// a different command — which is then the one Tab takes.
    func updateSlashCompletion() {
        let typing = !editor.hasVim || editor.vim.mode.types
        guard typing, !asking else {
            dismissCompletion()
            return
        }
        let presentation = SlashPresentation.of(
            text: editor.text, commands: commands,
            recents: SlashRecents.surviving(in: commands))
        switch presentation {
        case .hidden:
            dismissCompletion()
        case .naming(let matches):
            let previous =
                completionMatches.indices.contains(completionCursor)
                ? completionMatches[completionCursor].command.id : nil
            completionMatches = matches
            completionCursor =
                previous.flatMap { id in matches.firstIndex { $0.command.id == id } } ?? 0
            completion.renderCompletion(presentation, cursor: completionCursor)
            makeRoom()
        case .arguments, .noMatch:
            completionMatches = []
            completionCursor = 0
            completion.renderCompletion(presentation)
            makeRoom()
        }
    }

    private func moveCompletion(by delta: Int) {
        let count = completionMatches.count
        guard count > 0 else { return }
        completionCursor = ((completionCursor + delta) % count + count) % count
        completion.renderCompletion(.naming(matches: completionMatches), cursor: completionCursor)
    }

    private func acceptCompletion() {
        guard completionMatches.indices.contains(completionCursor) else { return }
        accept(completionMatches[completionCursor].command)
    }

    /// A command that takes arguments leaves the caret past its trailing space, ready for them;
    /// one that takes none is written whole, and the list gives way rather than offering the word
    /// it just wrote.
    func accept(_ command: AgentCommand) {
        SlashRecents.record(command.name)
        write(command.takesArguments ? "/\(command.name) " : "/\(command.name)")
        editor.focus()
    }

    func dismissCompletion() {
        completionMatches = []
        completionCursor = 0
        guard completion.isShowing else { return }
        completion.hide()
        makeRoom()
    }
}
