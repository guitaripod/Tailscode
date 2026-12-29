import AppKit
import TailscodeCore

/// Where on the app a controller is, which decides what its buttons mean.
enum PadPlace: Equatable {
    case sidebar
    case chat(PaneID?)
    case terminal
    case colosseum(ColosseumRoom)
    /// A sheet, a menu, a panel or another window of the app's own.
    case over
    case settings
    case elsewhere

    var isArena: Bool { if case .colosseum = self { true } else { false } }

    var context: PadContext {
        switch self {
        case .sidebar, .elsewhere, .settings: return .list
        case .chat: return .chat
        case .terminal: return .terminal
        case .colosseum(let room): return PadArena.context(of: room)
        case .over: return .sheet
        }
    }
}

/// What a controller asks of the main window: which of its parts the ring is in, what there is to do there, and
/// the doing of it, by the same roads the keys take.
extension MainWindowController {
    enum PadTalk {
        case begins
        case ends(PadEnding)
    }

    private var isPadUnderSheet: Bool { SheetStack.shared.keyOwner?.sheet.host === window }

    /// The sheet inside this window that is all there is to press while it is up.
    func padSheet(in front: NSWindow) -> NSView? {
        guard let sheet = SheetStack.shared.keyOwner?.sheet, sheet.host === front else { return nil }
        return sheet
    }

    func padPlace(of thing: PadThing?, in front: NSWindow?) -> PadPlace {
        guard let front else { return .elsewhere }
        if front is ColosseumWindow { return .colosseum(colosseum?.style.room ?? .hunt) }
        guard front === window else { return front.windowController is PreferencesWindow ? .settings : .over }
        if isPadUnderSheet { return .over }
        guard let view = thing?.view else { return .elsewhere }
        if view.isDescendant(of: sidebar.view) { return .sidebar }
        if view.isDescendant(of: terminalPane.view) { return terminalHasFocus ? .terminal : .elsewhere }
        if let pane = padPane(of: thing) { return .chat(splitPanes.id(of: pane)) }
        return transcript.entry == nil ? .elsewhere : .chat(splitPanes.id(of: transcript))
    }

    /// What tells one page of a window from another, for the ring to have a place on each.
    func padPart(in front: NSWindow) -> String {
        if let settings = front.windowController as? PreferencesWindow { return "settings \(settings.shownPage)" }
        guard front === window, isPadUnderSheet else { return "" }
        return "sheet \(SheetStack.shared.live.count)"
    }

    /// Where the ring begins: on the chat that is open, or in its box when the list is away, and in the Colosseum
    /// on what is asked there.
    func padHome(in front: NSWindow) -> NSView? {
        if front is ColosseumWindow {
            let buttons = colosseum?.stage?.buttons.order ?? []
            let home = PadArena.home(of: buttons.compactMap(\.control))
            return buttons.first { $0.control?.id == home?.id }
        }
        guard front === window, !isPadUnderSheet else { return nil }
        return sidebarItem?.isCollapsed == false ? sidebar.padOpenRow : transcript.composer.editor
    }

    /// The part of a window the hints stand at the foot of, down from its top.
    func padFoot(in ground: NSWindow) -> NSRect? {
        guard ground === window, let root = PadFinder.root(of: ground) else { return nil }
        let panes = splitPanes.view.convert(splitPanes.view.bounds, to: nil)
        return NSRect(x: panes.minX, y: root.bounds.height - panes.maxY, width: panes.width, height: panes.height)
    }

    /// Lifts what stands at the foot of the chats by this much.
    func padGiveRoom(_ height: CGFloat) {
        let foot = splitPanes.view.convert(splitPanes.view.bounds, to: nil).minY
        splitPanes.eachPane { pane in
            pane.padRoom = pane.view.convert(pane.view.bounds, to: nil).minY < foot + 40 ? height : 0
        }
    }

    private func padPane(of thing: PadThing?) -> TranscriptViewController? {
        guard let view = thing?.view else { return nil }
        return splitPanes.orderedPanes.first { view.isDescendant(of: $0.view) }
    }

    /// The parts the button that goes to the next one goes through.
    func padRegions(in front: NSWindow) -> [NSView] {
        guard front === window, !isPadUnderSheet else { return [] }
        var regions = splitPanes.orderedPanes.map(\.view)
        if sidebarItem?.isCollapsed == false { regions.insert(sidebar.view, at: 0) }
        if terminalItem?.isCollapsed == false { regions.append(terminalPane.view) }
        return regions
    }

    /// Where the ring begins in one of them.
    func padStart(in region: NSView, _ things: [PadThing]) -> PadName? {
        let home = region === sidebar.view ? sidebar.padOpenRow : splitPanes.orderedPanes.first { $0.view === region }?.composer.editor
        return home.flatMap { home in things.first { $0.view.isDescendant(of: home) } }?.name
    }

    /// The chat the ring has come into is the one every button and key is about.
    func padStands(on thing: PadThing, in place: PadPlace) {
        guard case .chat = place, let pane = padPane(of: thing), pane !== transcript else { return }
        splitPanes.focus(pane, grabKeyboard: false)
    }

    func padCan(in place: PadPlace, on thing: PadThing?) -> Set<PadAction> {
        let composer = transcript.composer
        switch place {
        case .over: return [.colosseum]
        case .settings: return [.colosseum, .previous, .next]
        case .colosseum(let room):
            var can = PadArena.can(in: room).union([.colosseum])
            if padControl(of: thing)?.agent.isEmpty == false { can.insert(.openChat) }
            if padDenial(for: thing) != nil { can.insert(.deny) }
            return can
        case .terminal: return [.enter, .interrupt, .tab, .escape, .write, .colosseum, .sidebar, .settings]
        case .sidebar, .chat, .elsewhere:
            var can: Set<PadAction> = [.colosseum, .sidebar, .settings, .newChat, .search, .quickAsk, .model, .moreEffort, .lessEffort, .write, .newest]
            if sidebar.rows.count > 1 { can.formUnion([.previous, .next]) }
            if composer.dictation.canTalk { can.insert(.talk) }
            if composer.running { can.insert(.stop) }
            if case .chat = place, !composer.editor.text.isEmpty { can.insert(.send) }
            return can
        }
    }

    func padRun(_ action: PadAction, in place: PadPlace, on thing: PadThing?) -> Bool {
        switch (action, place) {
        case (.colosseum, _): return perform(.toggleAgents)
        case (.settings, _): return perform(.openSettings)
        case (.previous, .settings), (.next, .settings):
            return (PadDriver.shared.window?.windowController as? PreferencesWindow)?.step(by: action == .next ? 1 : -1) ?? false
        case (.previous, .colosseum(let room)): colosseum?.go(to: room.previous)
        case (.next, .colosseum(let room)): colosseum?.go(to: room.next)
        case (.rally, _): return colosseum?.rally() ?? false
        case (.resetView, _): colosseum?.stage?.world.resetView()
        case (.openChat, .colosseum):
            guard let control = padControl(of: thing) else { return false }
            colosseum?.openChat(control.agent)
        case (.deny, .colosseum):
            guard let control = padDenial(for: thing) else { return false }
            colosseum?.press(control)
        case (.enter, _): terminalPane.pad(.enter)
        case (.interrupt, _): terminalPane.padInterrupt()
        case (.tab, _): terminalPane.pad(.tab)
        case (.escape, _): terminalPane.pad(.escape)
        case (.sidebar, _): return perform(.toggleSidebar)
        case (.newChat, _): return perform(.newChat)
        case (.search, _): return perform(.search)
        case (.quickAsk, _): return perform(.quickAsk)
        case (.model, _): return perform(.modelDial)
        case (.moreEffort, _): return perform(.effortHotter)
        case (.lessEffort, _): return perform(.effortColder)
        case (.previous, _): return perform(.selectPrevious)
        case (.next, _): return perform(.selectNext)
        case (.send, _): return perform(.send)
        case (.newest, _): return perform(.scrollBottom)
        case (.stop, _): transcript.stopTurn()
        case (.write, _):
            guard perform(.insert) else { return false }
            PadDriver.shared.stand(in: transcript.composer.editor)
        default: return false
        }
        return true
    }

    /// The cross is the shell's while the terminal has the keyboard.
    func padSteer(_ way: PadDirection, at thing: PadThing?, in place: PadPlace) -> Bool {
        guard place == .terminal else { return false }
        switch way {
        case .up: terminalPane.pad(.arrowUp)
        case .down: terminalPane.pad(.arrowDown)
        case .left: terminalPane.pad(.arrowLeft)
        case .right: terminalPane.pad(.arrowRight)
        }
        return true
    }

    func padTalks(_ talk: PadTalk) {
        let dictation = transcript.composer.dictation
        switch talk {
        case .begins:
            dictation.padBegan()
            PadDriver.shared.stand(in: transcript.composer.editor)
        case .ends(let ending): dictation.padEnded(ending)
        }
    }

    /// Whether the way back had something to take back: words that are being heard.
    func padTakesBack() -> Bool {
        guard let pane = splitPanes.orderedPanes.first(where: { $0.composer.dictation.isOpen }) else { return false }
        pane.composer.dictation.padEnded(.takenBack)
        return true
    }

    func padCanGoBack(from place: PadPlace) -> Bool {
        switch place {
        case .over, .colosseum, .terminal: return true
        case .chat: return !transcript.findBar.isHidden || sidebarItem?.isCollapsed == false
        case .sidebar, .settings, .elsewhere: return false
        }
    }

    func padGoBack(from place: PadPlace) -> Bool {
        switch place {
        case .colosseum: colosseum?.goBack()
        case .over: SheetStack.shared.keyOwner?.dismiss()
        case .terminal: window?.makeFirstResponder(nil)
        case .chat:
            if !transcript.findBar.isHidden { transcript.setFindShown(false) } else if let row = sidebar.padOpenRow { PadDriver.shared.stand(in: row) }
        case .sidebar, .settings, .elsewhere: return false
        }
        return true
    }

    private func padControl(of thing: PadThing?) -> ColosseumControl? { (thing?.view as? ColosseumButton)?.control }

    /// The refusal of the agent the ring is with, and never of another one.
    private func padDenial(for thing: PadThing?) -> ColosseumControl? {
        guard let agent = padControl(of: thing)?.agent else { return nil }
        return colosseum?.stage?.buttons.order.compactMap(\.control).first { $0.kind == .deny && $0.agent == agent }
    }
}
