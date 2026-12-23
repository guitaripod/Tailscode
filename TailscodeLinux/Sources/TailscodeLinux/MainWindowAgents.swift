import CAdw
import CGtkShim
import CodingAgentKit
import Foundation
import TailscodeCore

extension MainWindow {
    /// The sidebar's Colosseum card, built once and put at the head of the sidebar. A pointer that
    /// comes to rest on it has the world made ready, so a press finds it there.
    func makeAgentsEntry() -> UnsafeMutablePointer<GtkWidget> {
        let entry = AgentsSidebarEntry(memory: agentsShimmer) { [weak self] in self?.presentAgents() }
        entry.onRest = { ColosseumDoor.shared?.prepare() }
        agentsEntry = entry
        entry.widget.wears("view.agents")
        return entry.widget
    }

    /// What the Colosseum stands over: the window's whole content, header bars and all.
    func makeColosseum(over content: UnsafeMutablePointer<GtkWidget>, in root: UnsafeMutablePointer<GtkWidget>, of window: UnsafeMutablePointer<GtkWidget>) {
        ColosseumDoor.shared = ColosseumDoor(
            desk: ColosseumDoor.Desk(
                window: window, root: root, content: content, hooks: agentsHooks(), source: { AgentsRuntime.shared.source },
                orb: { [weak self] in self?.agentsEntry.flatMap { $0.isOrbShown ? $0.orb.widget : $0.button } },
                onBoard: { [weak self] in self?.refreshAgentsEntry() }, onBack: { [weak self] in self?.chatsCameBack() },
                say: { [weak self] in self?.toast($0) }))
        Gtk.after(ColosseumGlass.kindlesAfter) { ColosseumGlass.kindle() }
    }

    /// Whether the chats are what is in front of the person, and not the world over them.
    var showsChats: Bool { windowIsActive && ColosseumDoor.shared?.isUp != true }

    /// The chat in front was covered while its answer grew; it is read now.
    private func chatsCameBack() {
        guard let pane = splitHost?.activePane, let state = pane.lastState else { return }
        pane.keepRead(state)
    }

    /// What the card says, from one reading: the demo's fiction in demo mode, the board while it
    /// is open, and what the chat list can tell while it is not — a turn open and a turn waiting
    /// on an approval.
    func refreshAgentsEntry(rows: [SessionRowModel]? = nil) {
        if let rows { agentsListReading = AgentsReading(list: rows) }
        let reading: AgentsReading
        if let agentsFace {
            reading = agentsFace
        } else if let board = AgentsRuntime.shared.openBoard {
            reading = AgentsReading(board: board)
        } else if DemoMode.isActive {
            reading = AgentsReading(board: AgentsRuntime.shared.demoBoard)
        } else {
            reading = agentsListReading
        }
        agentsEntry?.apply(reading)
    }

    /// The chat list refreshed: tell the tower, but only while a board is watching — a closed
    /// board holds nothing, and nothing is built for it.
    func feedAgents(force: Bool = false) {
        guard force || AgentsRuntime.shared.watching else { return }
        AgentsRuntime.shared.feed(
            AgentsRuntime.listing(
                entries: entries, unreachable: unreachable, lastHeard: lastHeard,
                listedFromNetwork: listedFromNetwork))
    }

    /// The Colosseum, out of `source` or the card's orb, looking closer at one chat's agent when one
    /// is named.
    func presentAgents(lookingAt key: String? = nil, from source: UnsafeMutablePointer<GtkWidget>? = nil) {
        feedAgents(force: true)
        ColosseumDoor.shared?.open(from: source, lookingAt: key)
    }

    /// What a row's agents chip asks for: the world, looking at that chat's agent.
    func presentAgentPeek(of entry: SessionEntry) {
        presentAgents(lookingAt: entry.profileID + "/" + entry.session.id)
    }

    func toggleAgents() {
        feedAgents(force: true)
        ColosseumDoor.shared?.toggle()
    }

    /// Where a press on the orb goes: the chat it has always opened, and the Colosseum behind the
    /// secondary press — a right click, or control held — looking at that chat's agent.
    enum OrbDestination: Equatable {
        case chat
        case board
    }

    static func orbDestination(secondary: Bool, control: Bool) -> OrbDestination {
        secondary || control ? .board : .chat
    }

    func orbPressed(secondary: Bool) {
        guard let window else { return }
        switch Self.orbDestination(secondary: secondary, control: Gtk.ctrlHeld(window)) {
        case .chat:
            if let entry = orbTarget { open(entry) }
        case .board:
            presentAgents(lookingAt: orbTarget.map { $0.profileID + "/" + $0.session.id }, from: orb.widget)
        }
    }

    func agentsHooks() -> AgentsHooks {
        AgentsHooks(
            openChat: { [weak self] key, draft in
                Gtk.onMain { [weak self] in self?.openAgentChat(key: key, draft: draft) }
            },
            confirmStop: { [weak self] title, proceed in
                Gtk.onMain { [weak self] in self?.confirmAgentStop(title: title, proceed: proceed) }
            },
            openStyle: { [weak self] in
                Gtk.onMain { [weak self] in
                    self?.presentSettings(page: .advanced)
                    SettingsColosseum.reveal()
                }
            })
    }

    func openAgentChat(key: String, draft: String?) {
        let demo = key.split(separator: "/").last.flatMap { AgentDemo.chat(behind: String($0)) }
        guard let entry = entries.first(where: { $0.session.id == demo || $0.profileID + "/" + $0.session.id == key }) else {
            toast(Localized.text("That chat is not in the list right now."))
            return
        }
        if let window { gtk_window_present(ptr(window)) }
        open(entry)
        guard let draft, !draft.isEmpty else { return }
        Gtk.after(400) { [weak self] in
            guard let self else { return }
            self.activePane.insertIntoComposer(draft)
            self.activePane.focusComposer()
        }
    }

    private func confirmAgentStop(title: String, proceed: @escaping @Sendable () -> Void) {
        Dialogs.confirm(
            title: Localized.text("Stop “%@”?", title),
            body: Localized.text("The turn ends where it is. What it already did stays done."),
            confirmLabel: Localized.text("Stop"), parent: ColosseumDoor.shared?.window ?? window,
            onConfirm: proceed)
    }
}
