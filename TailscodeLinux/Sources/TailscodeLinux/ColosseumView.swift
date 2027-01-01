import CAdw
import CColosseum
import CGtkShim
import Foundation
import TailscodeCore

/// The Colosseum as one widget: every agent this machine knows of at war with the others, each blow
/// the work it is doing. The world draws all there is to see, its own buttons among it; clear ones
/// lie over those, and a closer look at one agent floats over a corner of it. It holds the tower only
/// while somebody can see it.
final class ColosseumView: @unchecked Sendable {
    /// What it asks of wherever it stands.
    struct House {
        var leave: () -> Void = {}
        var isFullscreen: () -> Bool = { false }
        /// Whether it fills the screen only because that was asked for here.
        var hasFilledScreen: () -> Bool = { false }
        var toggleFullscreen: () -> Void = {}
        var isOwnWindow: () -> Bool = { false }
        /// Into a window of its own, or back over the app's.
        var move: () -> Void = {}
        /// Two fingers have hold of it.
        var pinched: (Double, Hands.Pinch) -> Void = { _, _ in }
    }

    /// How long the pointer lies still over a full screen before it is put away.
    private static let pointerRests: TimeInterval = 3

    let widget: UnsafeMutablePointer<GtkWidget> = tailscode_box_new_with_role(GTK_ORIENTATION_VERTICAL, 0, GTK_ACCESSIBLE_ROLE_DIALOG)!
    let glass: ColosseumGlass
    let buttons = ColosseumButtons()
    let feed: ColosseumFeed
    let actions: AgentsActions
    let look: ColosseumCloserLook
    let awake = ColosseumAwake()
    private let speaker = RaidSpeaker()
    private var heard: NSObjectProtocol?
    var house = House()
    private(set) var style = Preferences.colosseumStyle
    /// An agent to look closer at once the world is there to look into.
    var wanted: String?
    /// A wall to show in the place of what is going on, for a picture or a check.
    var posed: AgentWall? { didSet { show() } }
    private let toasts: UnsafeMutablePointer<GtkWidget> = adw_toast_overlay_new()!
    private let hooks: AgentsHooks
    private var plainWords: PlainWordsModel?
    private let shortcuts = ShortcutSet.load()
    private var isLive = false
    private var stirredAt = Date()
    private var headline = ""

    init(source: any AgentsSource, hooks: AgentsHooks) {
        self.hooks = hooks
        glass = ColosseumGlass(mixer: speaker.mixer, ledger: source is DemoAgentsSource ? RaidLedger() : .device)
        feed = ColosseumFeed(source: source)
        actions = AgentsActions(source: source, hooks: hooks)
        look = ColosseumCloserLook(actions: actions, source: source)
        build()
        wire()
        restyle()
        plainWordsChanged()
    }

    deinit {
        if let heard { NotificationCenter.default.removeObserver(heard) }
        g_object_unref(UnsafeMutableRawPointer(widget))
    }

    private func build() {
        g_object_ref_sink(UnsafeMutableRawPointer(widget))
        let layers = gtk_overlay_new()!
        gtk_overlay_set_child(op(layers), glass.widget)
        gtk_overlay_add_overlay(op(layers), buttons.widget)
        gtk_overlay_add_overlay(op(layers), look.widget)
        adw_toast_overlay_set_child(op(toasts), layers)
        for widget in [widget, toasts, layers] {
            gtk_widget_set_hexpand(widget, 1)
            gtk_widget_set_vexpand(widget, 1)
        }
        gtk_box_append(ptr(widget), toasts)
        Gtk.addClass(widget, "colosseum")
        gtk_widget_set_focusable(buttons.widget, 1)
        tailscode_set_accessible_label(widget, "Colosseum")
        furnish()
    }

    private func wire() {
        glass.onControls = { [weak self] in self?.offer($0) }
        buttons.handlers = ColosseumButtons.Handlers(
            press: { [weak self] in self?.press($0) }, hint: { [weak self] in self?.say(.hint, for: $0.agent, ask: $0.ask) },
            touch: { [weak self] in self?.glass.press($0, holds: $1) }, hover: { [weak self] in self?.glass.hover($0) },
            aside: { [weak self] in self?.look.close() })
        actions.changed = { [weak self] in self?.answered($0) }
        feed.onNews = { [weak self] in self?.read() }
        look.onClose = { [weak self] in self?.lookClosed($0) }
        heard = NotificationCenter.default.addObserver(forName: RaidSoundSetting.changed, object: nil, queue: nil) { [weak self] _ in
            Gtk.onMain { [weak self] in
                self?.furnish()
                self?.show()
            }
        }
        Hands.lay(
            on: widget,
            Hands(
                moved: { [weak self] in self?.pointed($0, $1) }, left: { [weak self] in self?.glass.lean(0, 0) },
                pressed: { [weak self] in self?.pressed($0, $1, $2) }, pinched: { [weak self] in self?.pinched($0, $1) }))
    }

    /// Reads and draws for as long as somebody can see it.
    func resume() {
        guard !isLive else { return }
        isLive = true
        AppLog.write(.lifecycle, "colosseum shown")
        glass.isUnseen = false
        feed.resume()
        look.listen()
        awake.isShown = true
        listen()
    }

    func suspend() {
        guard isLive else { return }
        isLive = false
        AppLog.write(.lifecycle, "colosseum hidden")
        feed.suspend()
        buttons.letGo()
        look.rest()
        plainWords?.halt()
        awake.isShown = false
        speaker.close()
        glass.isInHand = false
        glass.isUnseen = true
    }

    /// The raid is heard, and has a controller's stick, for as long as somebody looks into it.
    private func listen() {
        let isIn = isLive && style.room == .raid
        glass.isInHand = isIn
        if isIn { speaker.open() } else { speaker.close() }
    }

    /// What stands in the corner of the room that is looked into.
    private func furnish() { glass.tools = ColosseumControl.Kind.corner(of: style.room, sound: RaidSpeaker.setting, own: [.more, .close]) }

    /// Lets go of everything it holds. It does not start again.
    func stop() {
        suspend()
        glass.stop()
    }

    func restyle() {
        let was = style.room
        style = Preferences.colosseumStyle
        awake.style = style.keepAwake
        furnish()
        if style.room != was { listen() }
        show()
    }

    /// The person's own model for words, built again from the settings: none while that is off or its
    /// address is not on this machine or the person's network. One on another machine is never asked about
    /// a chat this computer only watches, which was promised to stay on it.
    func plainWordsChanged(transport: any PlainWordsTransport = PlainWordsURLTransport()) {
        plainWords?.halt()
        plainWords =
            Preferences.plainWords
            ? PlainWordsModel.make(
                address: Preferences.plainWordsAddress, model: Preferences.plainWordsModel, transport: transport,
                isReady: Self.plainWordsReady) : nil
        plainWords?.onReady = { [weak self] in Gtk.onMain { [weak self] in self?.read() } }
        feed.news.says = plainWords.map { model -> @Sendable (String, String) -> String? in
            { raw, machine in
                if let said = model.said(for: raw) { return said + PlainWordsModel.marker }
                if !LinuxLocalChats.isFolder(machine) || model.isHere { model.ask(raw) }
                return nil
            }
        }
        read()
    }

    /// Whether the model for words may be asked without its server stopping another for it. A server the
    /// person typed in themselves is taken at their word.
    private static let plainWordsReady: @Sendable () async -> Bool = {
        guard Preferences.plainWordsFound else { return true }
        let address = Preferences.plainWordsAddress
        return await NeuralGistDesk.inMemory(
            ImageGenHelper(
                address: address.hasSuffix("/v1") ? String(address.dropLast(3)) : address, model: Preferences.plainWordsModel))
    }

    private func read() {
        guard isLive else { return }
        let now = Date()
        for tile in feed.news.read(now: now) where glass.standing != nil {
            tailscode_accessible_announce(widget, Localized.text("%@ needs you", tile.title), 1)
        }
        let board = feed.news.board
        actions.reconcile(
            live: Set(board.needsYou.map(\.id) + board.working.map(\.id) + board.background.map(\.id)),
            asked: Dictionary(board.needsYou.map { ($0.id, $0.ask.id) }, uniquingKeysWith: { first, _ in first }), now: now)
        show()
        look.update(board, now: now)
        if let wanted, glass.standing == .open, AgentPeekSubject.find(wanted, in: board) != nil { look(at: wanted) }
        awake.settle()
        if house.isFullscreen(), now.timeIntervalSince(stirredAt) > Self.pointerRests { buttons.hidesPointer = true }
    }

    /// Hands the world what is known now. A desk that asked for less motion, and one with no GPU, has
    /// everybody stand still.
    func show() {
        guard isLive else { return }
        let news = feed.news, wall = posed ?? news.wall
        var shown = style
        if isStill { shown.fight = .still }
        glass.show(wall: wall, hour: news.hour, theme: Preferences.theme, style: shown, answers: news.answers)
        let said = ["Colosseum", wall.headline, wall.watchLine].filter { !$0.isEmpty }.joined(separator: ", ")
        guard said != headline else { return }
        headline = said
        tailscode_set_accessible_label(widget, said)
    }

    var isStill: Bool { !RepeatingMotion.deskAllows || glass.isSoftware }

    private func offer(_ controls: [ColosseumControl]) {
        buttons.show(controls, width: glass.screen.width)
        if look.isUp { look.fit(size) }
    }

    private var size: (width: Int32, height: Int32) { (gtk_widget_get_width(widget), gtk_widget_get_height(widget)) }

    /// Says something in a corner of it, where what it stands over would not be seen.
    func toast(_ text: String) {
        guard let toast = adw_toast_new(text) else { return }
        adw_toast_set_timeout(toast, 2)
        adw_toast_overlay_add_toast(op(toasts), toast)
    }
}

/// What a press leads to.
extension ColosseumView {
    func press(_ control: ColosseumControl) {
        switch control.kind {
        case .agent: look(at: control.agent)
        case .approve: decide(.approve, control)
        case .deny: decide(.deny, control)
        case .answer: actions.openChat(control.agent)
        case .chip: if feed.news.board.row(control.agent) != nil { look(at: control.agent) } else { actions.openChat(control.agent) }
        case .close: house.leave()
        case .more: presentMenu()
        case .room(let room): go(to: room)
        case .sound: toggleSound()
        }
    }

    /// Goes over to another room, which is the one the portal opens on from then on.
    func go(to room: ColosseumRoom) {
        guard style.room != room else { return }
        AppLog.write(.ui, "colosseum goes to the \(room.rawValue)")
        stir()
        var chosen = style
        chosen.room = room
        Preferences.setColosseumStyle(chosen)
        ColosseumDoor.shared?.restyle()
        if style.room != room { restyle() }
        tailscode_accessible_announce(widget, room.title, 0)
    }

    /// Calls the raid's army on. False in any other room, where nobody would come.
    @discardableResult
    func rally() -> Bool {
        guard style.room == .raid else { return false }
        glass.rally()
        return true
    }

    private func toggleSound() {
        var setting = RaidSpeaker.setting
        setting.enabled.toggle()
        RaidSpeaker.save(setting)
    }

    /// Answers the command an agent waits on; whatever is not a command is answered in its chat. The
    /// request the button was for is the only one it ever answers.
    private func decide(_ action: AgentsAction, _ control: ColosseumControl) {
        let id = control.agent
        guard isLive, let tile = feed.news.tile(id), let ask = tile.ask, ask.id == control.ask else { return }
        guard ask.isApproval, action == .deny || style.approvals == .hold else { return actions.openChat(id) }
        actions.perform(action, key: id, title: tile.title, ask: ask.id)
    }

    /// What was asked of an agent has got somewhere, which its plate says.
    private func answered(_ id: String) {
        look.answered(id)
        let ask = actions.ask(id)
        switch actions.state(id) {
        case .idle: if feed.news.answers[id]?.isBusy == true { say(nil, for: id, ask: ask) }
        case .inFlight(.approve): say(.sending(allow: true), for: id, ask: ask)
        case .inFlight(.deny): say(.sending(allow: false), for: id, ask: ask)
        case .sent(.approve, _): say(.sent(allow: true), for: id, ask: ask)
        case .sent(.deny, _): say(.sent(allow: false), for: id, ask: ask)
        case .failed(.approve, let why), .failed(.deny, let why): say(.failed(why), for: id, ask: ask)
        default: break
        }
    }

    private func say(_ answer: ColosseumAnswer?, for id: String, ask: String?) {
        feed.news.say(answer, for: id, ask: ask, now: Date())
        show()
    }

    /// A closer look at one agent, from the side of the world it does not stand on; asked for again,
    /// it goes. Whoever came by keyboard has the keyboard in it.
    func look(at id: String, byKey: Bool = false) {
        wanted = nil
        guard look.key != id else { return look.close() }
        let place = buttons.controls.first { $0.agent == id }?.rect
        let isRight = place.map { $0.midX > glass.screen.width / 2 } ?? false
        look.show(id, on: feed.news.board, atLeft: isRight, in: size)
        buttons.escapeIsTaken = look.isUp
        if byKey || buttons.focused != nil { look.takeFocus() }
    }

    private func lookClosed(_ id: String) {
        buttons.escapeIsTaken = false
        if look.hasFocus { buttons.takeFocus(at: id) }
    }

    /// What there is to do about the world itself, at the button that says there is more.
    func presentMenu() {
        guard let at = buttons.rect(of: .more) else { return }
        let run: (@escaping @Sendable (ColosseumView) -> Void) -> (@Sendable () -> Void) = { [weak self] act in
            { [weak self] in Gtk.onMain { [weak self] in self.map(act) } }
        }
        let isFull = house.isFullscreen()
        Gtk.contextMenu(
            on: buttons.widget, x: at.midX, y: at.maxY,
            sections: [
                [(Localized.text("Style"), ",", run { $0.hooks.openStyle() })],
                [
                    (glass.isResting ? Localized.text("Undim") : Localized.text("Dim"), "d", run { $0.dim() }),
                    (isFull ? Localized.text("Leave fullscreen") : Localized.text("Fullscreen"), "f", run { $0.house.toggleFullscreen() }),
                    (awake.isOn ? Localized.text("Let the screen sleep") : Localized.text("Keep the screen awake"), "w", run { $0.awake.toggle() }),
                ],
                [
                    (
                        house.isOwnWindow() ? Localized.text("Open in the main window") : Localized.text("Open in New Window"), nil,
                        run { $0.house.move() }
                    )
                ],
            ], onClosed: { [weak self] in Gtk.onMain { [weak self] in self?.stir() } })
    }

    func dim() { if glass.isResting { glass.stir() } else { glass.rest() } }
}

/// The hand and the keys.
extension ColosseumView {
    /// Somebody is there, which brings the light and the pointer back.
    func stir() {
        stirredAt = Date()
        buttons.hidesPointer = false
        glass.stir()
    }

    private func pointed(_ x: Double, _ y: Double) {
        stir()
        let size = size
        guard !isStill, size.width > 1, size.height > 1 else { return glass.lean(0, 0) }
        glass.lean(x / Double(size.width) * 2 - 1, y / Double(size.height) * 2 - 1)
    }

    /// A press on the fight itself, and not on anything that stands over it.
    private func pressed(_ x: Double, _ y: Double, _ button: UInt32) {
        let wasLooking = look.isUp
        stir()
        guard button == 1, !wasLooking, !buttons.controls.contains(where: { $0.rect.contains(ColosseumPoint(x: x, y: y)) }) else { return }
        rally()
    }

    private func pinched(_ share: Double, _ pinch: Hands.Pinch) {
        stir()
        if !buttons.isHolding { house.pinched(share, pinch) }
    }

    /// Every key while it is in front: its own are answered, and what is typed or walked through in the
    /// closer look is left to GTK. Any of them brings the light back, which is all the one that dims the
    /// world does in the dark.
    func handleKey(_ keyval: UInt32, _ state: UInt32, in window: UnsafeMutablePointer<GtkWidget>) -> Bool {
        let wasDark = glass.isResting
        stir()
        let types = Gtk.focusTakesText(window)
        if keyval == Keymap.escape {
            escape(types: types)
            return true
        }
        if let chord = KeyChord.canonical(keyval: keyval, state: state), perform(chord) { return true }
        guard state & (KeyChord.controlMask | KeyChord.altMask) == 0 else { return false }
        if keyval == Keymap.functionKey(11) {
            house.toggleFullscreen()
            return true
        }
        guard !types else { return false }
        return handlePlainKey(keyval, wasDark: wasDark)
    }

    private func escape(types: Bool) {
        if types {
            buttons.takeFocus(at: look.key)
        } else if look.isUp {
            look.close()
        } else if house.hasFilledScreen() {
            house.toggleFullscreen()
        } else {
            house.leave()
        }
    }

    private func perform(_ chord: KeyChord) -> Bool {
        guard case .run(let action) = shortcuts.resolve(chord, context: .insert, pending: [], awaitingApproval: false) else { return false }
        switch action {
        case .toggleAgents: house.leave()
        case .zoomIn: UIScale.step(0.1)
        case .zoomOut: UIScale.step(-0.1)
        case .zoomReset: UIScale.reset()
        default: return false
        }
        show()
        return true
    }

    private func handlePlainKey(_ keyval: UInt32, wasDark: Bool) -> Bool {
        switch keyval {
        case Keymap.tab, Keymap.shiftTab:
            guard !look.hasFocus else { return false }
            buttons.walk(keyval == Keymap.tab ? 1 : -1)
        case Keymap.right, Keymap.left, Keymap.down, Keymap.up:
            guard !look.hasFocus else { return false }
            buttons.walk(keyval == Keymap.right ? .right : keyval == Keymap.left ? .left : keyval == Keymap.down ? .down : .up)
        case Keymap.enter, Keymap.keypadEnter, 0x20:
            guard !look.hasFocus else { return false }
            return buttons.keyDown(keyval) || (keyval == 0x20 && rally())
        default:
            if let digit = Keymap.digit(keyval) {
                let agents = buttons.agents
                guard agents.indices.contains(digit - 1) else { return false }
                look(at: agents[digit - 1].agent, byKey: true)
                return true
            }
            switch Keymap.scalar(keyval).map({ $0.lowercased() }) {
            case "d": if !wasDark { dim() }
            case "f": house.toggleFullscreen()
            case "w": awake.toggle()
            case ".": presentMenu()
            case ",": hooks.openStyle()
            case "m" where style.room == .raid: toggleSound()
            case "r": go(to: style.room.next)
            case "h" where !look.hasFocus: buttons.walk(.left)
            case "j" where !look.hasFocus: buttons.walk(.down)
            case "k" where !look.hasFocus: buttons.walk(.up)
            case "l" where !look.hasFocus: buttons.walk(.right)
            default: return false
            }
        }
        return true
    }

    func handleRelease(_ keyval: UInt32) {
        if [Keymap.enter, Keymap.keypadEnter, 0x20].contains(keyval) { buttons.keyUp() }
    }
}
