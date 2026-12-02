import AppKit
import CodingAgentKit
import TailscodeCore

extension QuickAskPanel {
    /// Whether the shell has the keyboard, which is what the panel's own chords stand aside for.
    var terminalDrawerActive: Bool {
        terminalUp && terminalDrawer?.ownsFocus(in: self) == true
    }

    /// The app's Show / hide the terminal chord, asked of the shortcut set so a rebound chord is
    /// the one that works here too. The shell answers its own keys first; this is only the way in
    /// and the way out.
    func handleTerminalKey(_ event: NSEvent, context: KeyContext) -> Bool {
        guard let chord = MacKeys.chord(for: event),
            case .run(.toggleTerminal) = shortcuts.resolve(
                chord, context: context, pending: [], awaitingApproval: false)
        else { return false }
        toggleTerminal()
        return true
    }

    func toggleTerminal() {
        if terminalUp {
            lowerTerminal()
        } else {
            raiseTerminal()
        }
    }

    /// The drawer comes up over the list from the foot of the card, at a share of the list the
    /// question leaves. It is made the first time it is asked for: a summon that never opens it
    /// pays nothing for it.
    func raiseTerminal() {
        guard !terminalUp else { return }
        guard targetServer.backend != .openCode else {
            setStatus(
                Localized.text("%@ does not hold a terminal.", targetServer.name), tone: .failure)
            return
        }
        guard let backend = ServerDirectory.shared.backend(for: targetServer) else {
            setStatus(
                Localized.text("%@ is not connected.", targetServer.name), tone: .failure)
            return
        }
        let drawer = ensureTerminalDrawer()
        let height = terminalHeight()
        guard height > 0 else { return }
        terminalVisit += 1
        terminalUp = true
        terminalChip.accented = true
        renderFooter()
        dismissCompletion()
        dialPopover?.close()
        partyPopover?.close()
        makeRoomPopover?.close()
        drawer.raise(height: height)
        drawer.applyTypeScale()
        drawer.show(profileID: targetServer.id, server: targetServer.name, backend: backend)
        animateTerminal(to: height, open: true)
        drawer.takeFocus()
    }

    /// The question gets the keyboard back at once, while the drawer slides away; the shell is
    /// let go once the slide is over, so a raise that lands in between keeps what it opened.
    func lowerTerminal() {
        guard terminalUp else { return }
        terminalUp = false
        terminalChip.accented = false
        renderFooter()
        editor.focus()
        animateTerminal(to: 0, open: false)
    }

    /// The aim moved while the shell was up: the drawer walks to the machine now aimed at, and a
    /// machine that holds no shell puts it away rather than leaving another machine's shell in
    /// front of a question aimed elsewhere.
    func refreshTerminalAim() {
        terminalChip.isHidden = targetServer.backend == .openCode
        guard terminalUp else { return }
        guard targetServer.backend != .openCode else {
            lowerTerminal()
            return
        }
        guard let backend = ServerDirectory.shared.backend(for: targetServer) else { return }
        terminalDrawer?.show(
            profileID: targetServer.id, server: targetServer.name, backend: backend)
    }

    /// A card resized by hand takes its drawer with it, without a slide: the shell is already up.
    func resizeTerminalForCard() {
        guard terminalUp, let constraint = terminalHeightConstraint else { return }
        let height = terminalHeight()
        guard height > 0 else { return }
        terminalDrawer?.resize(height: height)
        constraint.constant = height
    }

    private func ensureTerminalDrawer() -> QuickAskTerminalDrawer {
        if let terminalDrawer { return terminalDrawer }
        let drawer = QuickAskTerminalDrawer()
        drawer.onClose = { [weak self] in self?.lowerTerminal() }
        listWell.addSubview(drawer)
        let height = drawer.heightAnchor.constraint(equalToConstant: 0)
        NSLayoutConstraint.activate([
            drawer.leadingAnchor.constraint(equalTo: listWell.leadingAnchor),
            drawer.trailingAnchor.constraint(equalTo: listWell.trailingAnchor),
            drawer.bottomAnchor.constraint(equalTo: listWell.bottomAnchor),
            height,
        ])
        terminalHeightConstraint = height
        terminalDrawer = drawer
        return drawer
    }

    /// The list the drawer stands in, measured after the card has laid out what the question
    /// asks of it — the height the drawer is a share of.
    private func terminalHeight() -> CGFloat {
        contentView?.layoutSubtreeIfNeeded()
        let room = listWell.bounds.height
        guard room > 0 else { return 0 }
        return CGFloat(QuickAskTerminal.height(room: Double(room)))
    }

    private func animateTerminal(to height: CGFloat, open: Bool) {
        guard let constraint = terminalHeightConstraint else { return }
        if NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
            constraint.constant = height
            contentView?.layoutSubtreeIfNeeded()
            if !open { terminalDrawer?.lowerIfStillDown() }
            return
        }
        NSAnimationContext.runAnimationGroup { context in
            context.duration = open ? 0.16 : 0.12
            context.timingFunction = CAMediaTimingFunction(name: open ? .easeOut : .easeIn)
            context.allowsImplicitAnimation = true
            constraint.constant = height
            self.listWell.layoutSubtreeIfNeeded()
        }
        guard !open else { return }
        let visit = terminalVisit
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.13) { [weak self] in
            guard let self, self.terminalVisit == visit, !self.terminalUp else { return }
            self.terminalDrawer?.lowerIfStillDown()
        }
    }
}
