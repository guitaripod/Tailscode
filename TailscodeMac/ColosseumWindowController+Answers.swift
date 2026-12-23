import AppKit
import MidgarCore
import TailscodeCore
import TailscodeMetal

/// What a press and a key in the Colosseum lead to: an approval given by a held button, a refusal, a
/// closer look at one agent, its chat, or what the corner's menu offers.
extension ColosseumWindowController {
    /// How long a chat has to be put in place under the world before it leaves.
    private static let chatSettles: Duration = .milliseconds(160)

    func press(_ control: ColosseumControl) {
        stir()
        switch control.kind {
        case .agent: look(at: control.agent)
        case .approve: approve(control.agent, ask: control.ask)
        case .deny: decide(control.agent, ask: control.ask, allow: false)
        case .answer: openChat(control.agent)
        case .chip: if feed.news.board.row(control.agent) != nil { look(at: control.agent) } else { openChat(control.agent) }
        case .close: leave()
        case .more: showMenu()
        case .room(let room): go(to: room)
        case .sound(let isOn): RaidSoundRows.setting.enabled = !isOn
        }
    }

    /// Goes over to the other room, which is the one the portal opens on from then on.
    func go(to room: ColosseumRoom) {
        guard style.room != room else { return }
        MidgarLog.info("colosseum goes to the \(room.rawValue)", category: .ui)
        stir()
        var chosen = style
        chosen.room = room
        ColosseumStyleStore.save(chosen)
    }

    /// Allows the command an agent waits on, through the steering gate; whatever is not a command goes
    /// to its chat. `shown` is the request the button was for, and the only one it ever answers.
    private func approve(_ id: String, ask shown: String?) {
        guard let ask = feed.news.tile(id)?.ask, ask.id == shown else { return }
        guard ask.isApproval, style.approvals == .hold else { return openChat(id) }
        decide(id, ask: shown, allow: true)
    }

    private func decide(_ id: String, ask shown: String?, allow: Bool) {
        guard let ask = feed.news.tile(id)?.ask, ask.isApproval, ask.id == shown else { return }
        actions.decide(id, ask: ask, allow: allow)
    }

    /// The plate says what came of an answer, from wherever that was given.
    func answered(_ id: String) {
        look.peek.refreshActions()
        guard let ask = feed.news.tile(id)?.ask else { return }
        switch actions.phase(for: id, askID: ask.id) {
        case .idle: answer(nil, for: id, ask: ask.id)
        case .inFlight(let verb): answer(verb == .deny ? .sending(allow: false) : .sending(allow: true), for: id, ask: ask.id)
        case .sent(let verb): answer(.sent(allow: verb != .deny), for: id, ask: ask.id)
        case .failed(let why): answer(.failed(why), for: id, ask: ask.id)
        }
    }

    func answer(_ answer: ColosseumAnswer?, for id: String, ask: String?) {
        feed.news.say(answer, for: id, ask: ask, now: Date())
        show()
    }

    /// The chat is put in place underneath first, so the globe draws back to show it already there. A
    /// world on a screen of its own beside the chats has nothing to make way for.
    func openChat(_ id: String) {
        MidgarLog.info("colosseum opens chat", category: .session)
        look.close()
        guard onOpenChat?(id) == true, standsOver else { return }
        window?.orderFront(nil)
        Task { [weak self] in
            try? await Task.sleep(for: Self.chatSettles)
            self?.leave()
        }
    }

    /// Whether it covers the window its chats open in.
    private var standsOver: Bool {
        guard isUp, let window, let front, front.screen == window.screen else { return false }
        return isFullScreen || window.frame.intersection(front.frame).width > front.frame.width / 3
    }

    /// A closer look at one agent, beside where it stands.
    func look(at id: String) {
        guard let stage, let subject = AgentsSubject.resolve(key: id, in: feed.news.board),
            let button = stage.buttons.button(.agent, of: id) ?? stage.buttons.button(.chip, of: id)
        else { return NSSound.beep() }
        look.show(subject, beside: button.frame, of: stage.buttons)
        follow(id)
    }

    /// Escape goes back one step at a time: from a closer look, from full screen, and then out. A digit
    /// looks closer at the agent that stands there, the arrows and `h`, `j`, `k` and `l` go to what stands
    /// that way, `r` goes to the other room, the full stop opens the corner's menu, and `d`, `f` and the comma are
    /// what is in it. In the raid `m` is its sound, and the space bar calls the army on unless it presses what the
    /// keyboard is on.
    func handleKey(_ event: NSEvent) -> Bool {
        guard event.modifierFlags.isDisjoint(with: [.command, .control, .option]) else { return false }
        if event.keyCode == 53 {
            goBack()
            return true
        }
        guard let key = event.charactersIgnoringModifiers?.lowercased() else { return false }
        switch key {
        case "d": dim()
        case ",": showStyle()
        case "f": window?.toggleFullScreen(nil)
        case ".": showMenu()
        case "r": go(to: style.room.other)
        case "m" where style.room == .raid: RaidSoundRows.setting.enabled.toggle()
        case " " where style.room == .raid: rally()
        case "h", Self.left: stage?.buttons.walk(.left)
        case "j", Self.down: stage?.buttons.walk(.down)
        case "k", Self.up: stage?.buttons.walk(.up)
        case "l", Self.right: stage?.buttons.walk(.right)
        default:
            guard let digit = Int(key), let agents = stage?.buttons.agents, agents.indices.contains(digit - 1) else { return false }
            look(at: agents[digit - 1].agent)
        }
        return true
    }

    private static let right = Character(UnicodeScalar(NSRightArrowFunctionKey)!).description
    private static let down = Character(UnicodeScalar(NSDownArrowFunctionKey)!).description
    private static let left = Character(UnicodeScalar(NSLeftArrowFunctionKey)!).description
    private static let up = Character(UnicodeScalar(NSUpArrowFunctionKey)!).description

    /// Calls the raid's army on. False in the other room, where nobody would come.
    @discardableResult
    func rally() -> Bool {
        guard style.room == .raid, let world = stage?.world else { return false }
        world.rally()
        return true
    }

    func goBack() {
        if look.isShown { look.close() } else if isFullScreen { window?.toggleFullScreen(nil) } else { leave() }
    }

    @objc func dim() {
        guard let world = stage?.world else { return }
        if world.isResting { world.stir() } else { world.rest() }
    }

    @objc private func toggleFullScreen() { window?.toggleFullScreen(nil) }

    func menu() -> NSMenu {
        let menu = NSMenu()
        for (title, action, key, symbol) in [
            (Localized.text("Style"), #selector(showStyle), ",", "slider.horizontal.3"),
            stage?.world.isResting == true ? (Localized.text("Undim"), #selector(dim), "d", "sun.max") : (Localized.text("Dim"), #selector(dim), "d", "moon"),
            isFullScreen
                ? (Localized.text("Exit Full Screen"), #selector(toggleFullScreen), "f", "arrow.down.right.and.arrow.up.left")
                : (Localized.text("Enter Full Screen"), #selector(toggleFullScreen), "f", "arrow.up.left.and.arrow.down.right"),
        ] {
            let item = NSMenuItem(title: title, action: action, keyEquivalent: key)
            item.keyEquivalentModifierMask = []
            item.image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)
            item.target = self
            menu.addItem(item)
        }
        return menu
    }

    private func showMenu() {
        guard let stage, let rect = stage.buttons.button(.more)?.frame else { return }
        let menu = menu()
        menu.popUp(positioning: nil, at: NSPoint(x: rect.maxX - menu.size.width, y: rect.maxY + 6), in: stage.buttons)
    }

    @objc func showStyle() {
        guard let stage else { return }
        if let stylePane, stylePane.isShown { return stylePane.close() }
        let pane = NSPopover()
        pane.behavior = .transient
        pane.appearance = NSAppearance(named: .darkAqua)
        pane.ground(ColosseumStylePane())
        stylePane = pane
        let corner = CGRect(x: stage.bounds.maxX - 60, y: 16, width: 32, height: 32)
        pane.show(relativeTo: stage.buttons.button(.more)?.frame ?? corner, of: stage.buttons, preferredEdge: .maxY)
    }

    /// Stop always asks first, naming the chat, and only ever means the agent being looked at.
    func stopLookedAt() {
        guard let key = look.key, let subject = AgentsSubject.resolve(key: key, in: feed.news.board), subject.isRunning,
            !ServerDirectory.shared.watchesOnly(AgentsActions.profile(of: key))
        else { return NSSound.beep() }
        actions.requestStop(key, title: subject.title)
    }

    func confirmStop(_ title: String, proceed: @escaping () -> Void) {
        if let confirmStopOverride { return confirmStopOverride(title, proceed) }
        let alert = NSAlert()
        alert.messageText = AgentsWords.stopQuestion(title)
        alert.informativeText = Localized.text("The turn it is on ends where it stands.")
        alert.alertStyle = .warning
        alert.addButton(withTitle: Localized.text("Stop")).hasDestructiveAction = true
        alert.addButton(withTitle: Localized.text("Cancel"))
        guard let window else { return }
        alert.beginSheetModal(for: window) { if $0 == .alertFirstButtonReturn { proceed() } }
    }
}
