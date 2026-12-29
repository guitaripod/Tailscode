import CAdw
import CGtkShim
import Foundation
import TailscodeCore

/// Where on the app a controller is, which decides what its buttons mean.
enum PadRoom: Equatable {
    case sidebar
    case chat(PaneID)
    case terminal
    case colosseum(ColosseumRoom)
    /// A sheet, a menu, a dialog or another window of the app's own.
    case over
    case settings
    case elsewhere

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
extension MainWindow {
    enum PadTalk {
        case begins
        case ends(PadEnding)
    }

    func padPlace(of thing: PadThing?, on surface: UnsafeMutablePointer<GtkWidget>?, in front: UnsafeMutablePointer<GtkWidget>?) -> PadRoom {
        guard let front, let surface else { return .elsewhere }
        guard surface == front, tailscode_pad_dialog_in(front) == nil else { return .over }
        if ColosseumDoor.shared?.window == front || (front == window && ColosseumDoor.shared?.isOver == true) { return .colosseum(ColosseumDoor.shared?.view?.style.room ?? .board) }
        guard front == window else { return SettingsWindow.openShell?.isIn(front) == true ? .settings : .over }
        if SheetStack.shared?.isUp == true { return .over }
        if thing?.isIn(sidebarPane) == true { return .sidebar }
        if thing?.isIn(terminal.widget) == true { return terminal.ownsFocus(in: front) ? .terminal : .elsewhere }
        return padPane(of: thing).map { .chat($0.id) } ?? .elsewhere
    }

    /// What tells one page of the window from another, for the ring to have a place on each.
    func padPart(in front: UnsafeMutablePointer<GtkWidget>) -> String {
        if front != window { return SettingsWindow.openShell.flatMap { $0.isIn(front) ? "settings \($0.current)" : nil } ?? "" }
        if ColosseumDoor.shared?.isOver == true { return "colosseum" }
        guard let sheets = SheetStack.shared, sheets.isUp else { return "chats" }
        return "sheet" + (sheets.layers.lastIndex { $0.isUp }.map(String.init) ?? "")
    }

    /// Where the ring begins: on the chat that is open, or in its box when the list is away.
    func padHome(in front: UnsafeMutablePointer<GtkWidget>) -> UnsafeMutablePointer<GtkWidget>? {
        if let view = ColosseumDoor.shared?.view, ColosseumDoor.shared?.isOver == true || ColosseumDoor.shared?.window == front {
            return PadArena.home(of: view.buttons.controls).flatMap { view.buttons.widget(for: $0) }
        }
        guard front == window, SheetStack.shared?.isUp != true else { return nil }
        if let sidebarPane, gtk_widget_get_mapped(sidebarPane) != 0, let row = padOpenRow { return row }
        return activePane.editor.widget
    }

    /// The row of the chat in front.
    private var padOpenRow: UnsafeMutablePointer<GtkWidget>? {
        guard let entry = activePane.entry, let index = visible.firstIndex(where: { $0.entries.contains { $0.session.id == entry.session.id } })
        else { return sidebarRows.first?.widget }
        return sidebarRows.first { $0.key == visible[index].key }?.widget
    }

    func padFilling(of front: UnsafeMutablePointer<GtkWidget>) -> UnsafeMutablePointer<GtkWidget>? { front == window ? toastOverlay : nil }

    private func padPane(of thing: PadThing?) -> ChatPane? {
        guard let thing else { return nil }
        return splitHost.orderedPanes.first { thing.isIn($0.root) }
    }

    /// The parts the button that goes to the next one goes through.
    func padRegions(in front: UnsafeMutablePointer<GtkWidget>) -> [UnsafeMutablePointer<GtkWidget>] {
        guard front == window, ColosseumDoor.shared?.isOver != true, SheetStack.shared?.isUp != true else { return [] }
        let all = [sidebarPane] + splitHost.orderedPanes.map(\.root) + [terminal.widget]
        return all.compactMap { $0 }.filter { gtk_widget_get_mapped($0) != 0 }
    }

    /// Where the ring begins in one of them.
    func padStart(in region: UnsafeMutablePointer<GtkWidget>, _ things: [PadThing]) -> PadName? {
        let home = region == sidebarPane ? padOpenRow : splitHost.orderedPanes.first { $0.root == region }?.editor.widget
        return home.flatMap { PadSight.main(of: things, in: $0) }.map { things[$0].name }
    }

    /// The chat the ring has come into is the one every button and key is about.
    func padStands(on thing: PadThing, in place: PadRoom) {
        guard case .chat = place, let pane = padPane(of: thing), pane !== activePane else { return }
        splitHost.focus(pane, grabKeyboard: false)
    }

    func padCan(in place: PadRoom, on thing: PadThing?) -> Set<PadAction> {
        let pane = activePane
        switch place {
        case .over: return [.colosseum]
        case .settings: return [.colosseum, .previous, .next]
        case .colosseum(let room):
            var can = PadArena.can(in: room).union([.colosseum])
            if let control = padControl(of: thing), !control.agent.isEmpty { can.insert(.openChat) }
            if padDenial(for: thing) != nil { can.insert(.deny) }
            return can
        case .terminal: return [.enter, .interrupt, .tab, .escape, .write, .colosseum, .sidebar, .settings, .nextPane]
        case .sidebar, .chat, .elsewhere:
            var can: Set<PadAction> = [.colosseum, .sidebar, .settings, .newChat, .search, .quickAsk, .model, .moreEffort, .lessEffort, .write, .newest]
            if visible.count > 1 { can.formUnion([.previous, .next]) }
            if pane.dictation.canTalk { can.insert(.talk) }
            if pane.padIsWorking { can.insert(.stop) }
            if case .chat = place, !pane.editor.text.isEmpty { can.insert(.send) }
            return can
        }
    }

    func padRun(_ action: PadAction, in place: PadRoom, on thing: PadThing?) -> Bool {
        switch (action, place) {
        case (.colosseum, _): return perform(.toggleAgents)
        case (.settings, _): return perform(.openSettings)
        case (.previous, .settings), (.next, .settings):
            return SettingsWindow.openShell?.step(by: action == .next ? 1 : -1) ?? false
        case (.previous, .colosseum(let room)): ColosseumDoor.shared?.view?.go(to: room.previous)
        case (.next, .colosseum(let room)): ColosseumDoor.shared?.view?.go(to: room.next)
        case (.rally, _): return ColosseumDoor.shared?.view?.rally() ?? false
        case (.resetView, _): ColosseumDoor.shared?.view?.glass.resetView()
        case (.openChat, .colosseum):
            guard let control = padControl(of: thing), let view = ColosseumDoor.shared?.view else { return false }
            view.actions.openChat(control.agent)
        case (.deny, .colosseum):
            guard let control = padDenial(for: thing), let view = ColosseumDoor.shared?.view else { return false }
            view.press(control)
        case (.enter, _): terminal.pad(.enter)
        case (.interrupt, _): terminal.padInterrupt()
        case (.tab, _): terminal.pad(.tab)
        case (.escape, _): terminal.pad(.escape)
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
        case (.stop, _): activePane.stopTurn()
        case (.write, _):
            guard perform(.insert) else { return false }
            PadDriver.shared.stand(in: activePane.editor.widget)
            SteamKeyboard.raise()
        default: return false
        }
        return true
    }

    /// The cross is the shell's while the terminal has the keyboard.
    func padSteer(_ way: PadDirection, at thing: PadThing?, in place: PadRoom) -> Bool {
        guard place == .terminal else { return false }
        switch way {
        case .up: terminal.pad(.arrowUp)
        case .down: terminal.pad(.arrowDown)
        case .left: terminal.pad(.arrowLeft)
        case .right: terminal.pad(.arrowRight)
        }
        return true
    }

    func padTalks(_ talk: PadTalk, in place: PadRoom) {
        let dictation = activePane.dictation
        switch talk {
        case .begins:
            dictation.padBegan()
            PadDriver.shared.stand(in: activePane.editor.widget)
        case .ends(let ending): dictation.padEnded(ending)
        }
    }

    /// Whether the way back had something to take back: words that are being heard.
    func padTakesBack() -> Bool {
        guard let pane = splitHost.orderedPanes.first(where: { $0.dictation.isOpen }) else { return false }
        pane.dictation.cancel()
        return true
    }

    func padCanGoBack(from place: PadRoom) -> Bool {
        switch place {
        case .over, .colosseum, .terminal: return true
        case .chat: return activePane.findShown || sidebarPane.map { gtk_widget_get_mapped($0) != 0 } == true
        case .sidebar, .settings, .elsewhere: return false
        }
    }

    func padGoBack(from place: PadRoom) -> Bool {
        guard let window else { return false }
        switch place {
        case .colosseum:
            guard let view = ColosseumDoor.shared?.view else { return false }
            return view.handleKey(Keymap.escape, 0, in: ColosseumDoor.shared?.window ?? window)
        case .over: return SheetStack.shared?.handleKey(keyval: Keymap.escape, state: 0) ?? false
        case .terminal: gtk_window_set_focus(ptr(window), nil)
        case .chat:
            if activePane.findShown { activePane.setFindShown(false) } else if let row = padOpenRow { PadDriver.shared.stand(in: row) }
        case .sidebar, .settings, .elsewhere: return false
        }
        return true
    }

    private func padControl(of thing: PadThing?) -> ColosseumControl? {
        thing.flatMap { ColosseumDoor.shared?.view?.buttons.control(of: $0.widget) }
    }

    /// The refusal of the agent the ring is with, and never of another one.
    private func padDenial(for thing: PadThing?) -> ColosseumControl? {
        guard let agent = padControl(of: thing)?.agent else { return nil }
        return ColosseumDoor.shared?.view?.buttons.controls.first { $0.kind == .deny && $0.agent == agent }
    }
}

extension ChatPane {
    /// Whether there is a turn to stop.
    var padIsWorking: Bool { gtk_widget_get_visible(stopButton) != 0 }
}

extension ColosseumButtons {
    func padDown(on widget: UnsafeMutablePointer<GtkWidget>) {
        gtk_widget_grab_focus(widget)
        _ = keyDown()
    }

    func padUp(isCut: Bool) { if isCut { letGo() } else { keyUp() } }
}
