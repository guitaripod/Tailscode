import CAdw
import CColosseum
import CGtkShim
import Foundation
import TailscodeCore

/// The world draws what there is to press, and this answers for it: a pane over the whole of it that
/// takes the pointer and fingers where a control stands, with a clear button over each for a keyboard
/// to walk through and a screen reader to name. Nothing here is ever drawn, so the picture under it
/// can go to the screen as it is.
final class ColosseumButtons: @unchecked Sendable {
    struct Handlers {
        var press: (ColosseumControl) -> Void = { _ in }
        /// An approval was let go of before it was held long enough.
        var hint: (ColosseumControl) -> Void = { _ in }
        /// The control that is being pressed, and whether it is an approval that is being held.
        var touch: (String?, Bool) -> Void = { _, _ in }
        var hover: (String?) -> Void = { _ in }
        /// Somebody pressed where there is nothing.
        var aside: () -> Void = {}
    }

    /// A press under way: on what, and whether it counts only once it has been held.
    private struct Pressing {
        var control: ColosseumControl
        var holds: Bool
        var run: Int
    }

    private static let bandHeight = 64.0

    let widget: UnsafeMutablePointer<GtkWidget> = gtk_fixed_new()!
    var handlers = Handlers()
    /// Whether the window can be taken by the world's top edge, as by a title bar.
    var movesWindow = true { didSet { gtk_widget_set_can_target(band, movesWindow ? 1 : 0) } }
    /// Whether Escape closes something over the world before it closes the world.
    var escapeIsTaken = false {
        didSet {
            guard escapeIsTaken != oldValue else { return }
            for (button, control) in shown.values where control.kind == .close { nameEscape(on: button) }
        }
    }
    /// Whether the pointer is to be seen.
    var hidesPointer = false { didSet { if hidesPointer != oldValue { showPointer() } } }
    private(set) var controls: [ColosseumControl] = []
    private let band: UnsafeMutablePointer<GtkWidget> = gtk_window_handle_new()!
    private var shown: [String: (widget: UnsafeMutablePointer<GtkWidget>, control: ColosseumControl)] = [:]
    private var pressing: Pressing?
    private var presses = 0
    /// When the key that is down was last heard of, for as long as it is.
    private var keyAt: Date?
    private var hovered: String?
    private var cursor: String?
    /// The control the keyboard was on when everything it could go to had left.
    private var gone: ColosseumControl?

    init() {
        gtk_widget_set_hexpand(widget, 1)
        gtk_widget_set_vexpand(widget, 1)
        gtk_fixed_put(ptr(widget), band, 0, 0)
        Hands.lay(
            on: widget,
            Hands(
                moved: { [weak self] x, y in self?.move(x, y) }, left: { [weak self] in self?.hover(nil) },
                pressed: { [weak self] x, y, button in if button == 1 { self?.begin(x, y) } },
                released: { [weak self] x, y in self?.end(at: self?.control(x, y)) }, taken: { [weak self] in self?.end(at: nil, taken: true) }))
    }

    /// Lays a button over each of `controls`, keeping the ones that are already there.
    func show(_ controls: [ColosseumControl], width: Double) {
        let was = held
        self.controls = controls
        let fresh = Set(controls.map(\.id))
        for (id, button) in shown where !fresh.contains(id) {
            gtk_fixed_remove(ptr(widget), button.widget)
            shown[id] = nil
        }
        for control in controls { lay(control) }
        keepFocus(from: was)
        let top = controls.filter { !$0.isTool }.map(\.rect.y).min() ?? Self.bandHeight
        gtk_widget_set_size_request(band, Int32(width), Int32(min(Self.bandHeight, max(0, top))))
        if let pressing, !fresh.contains(pressing.control.id) { end(at: nil, taken: true) }
    }

    private func lay(_ control: ColosseumControl) {
        let was = shown[control.id]
        guard was?.control != control else { return }
        let button = was?.widget ?? make(control)
        shown[control.id] = (button, control)
        if was?.control.rect != control.rect {
            gtk_widget_set_size_request(button, Int32(control.rect.width.rounded()), Int32(control.rect.height.rounded()))
            tailscode_fixed_place(widget, button, control.rect.x.rounded(), control.rect.y.rounded())
        }
        if was?.control.label != control.label { tailscode_set_accessible_label(button, control.label) }
        if was?.control.value != control.value { tailscode_set_accessible_description(button, Self.spoken(control)) }
    }

    /// What a control says of itself, with a model's words named as such where the plate marks them.
    static func spoken(_ control: ColosseumControl) -> String {
        control.value.replacingOccurrences(of: PlainWordsModel.marker, with: ", " + Localized.text("written by a model"))
    }

    /// The corner's two are pressed as any button is; the rest leave the pointer to the pane, and are
    /// clicked only by whoever cannot see what there is to hold.
    private func make(_ control: ColosseumControl) -> UnsafeMutablePointer<GtkWidget> {
        let button = gtk_button_new()!, id = control.id
        Gtk.addClass(button, "colosseum-control")
        gtk_widget_set_focus_on_click(button, 0)
        if control.isTool {
            Tip.set(button, control.label)
        } else {
            gtk_widget_set_can_target(button, 0)
            button.isKeyPart(TAILSCODE_KEY_STAND_IN)
        }
        button.answers(to: control.key)
        switch control.kind {
        case .close: nameEscape(on: button)
        case .approve:
            KeyLayer.shared.holding(
                button, down: { [weak self] in if let control = self?.shown[id]?.control { self?.begin(control) } },
                up: { [weak self] in self?.keyUp() })
        default: break
        }
        Gtk.connect(UnsafeMutableRawPointer(button), "clicked") { [weak self] in
            Gtk.onMain { [weak self] in if let control = self?.shown[id]?.control { self?.handlers.press(control) } }
        }
        Gtk.onNotify(UnsafeMutableRawPointer(button), property: "has-focus") { [weak self] in
            Gtk.onMain { [weak self] in self?.focusMoved() }
        }
        gtk_fixed_put(ptr(widget), button, 0, 0)
        tailscode_pad_reach(button)
        if control.kind == .approve { tailscode_pad_set_ground(button, TAILSCODE_PAD_GROUND_HOLDS_ITSELF) }
        return button
    }

    private func nameEscape(on button: UnsafeMutablePointer<GtkWidget>) {
        button.answers(to: escapeIsTaken ? nil : "escape", .always)
    }

    /// What stands at a point: a button on an agent before the agent.
    private func control(_ x: Double, _ y: Double) -> ColosseumControl? {
        let there = controls.filter { $0.rect.contains(ColosseumPoint(x: x, y: y)) }
        return there.first { $0.kind != .agent } ?? there.first
    }

    private func move(_ x: Double, _ y: Double) {
        let there = control(x, y)
        hover(there?.id)
        if let pressing, there?.id != pressing.control.id { end(at: nil, taken: true) }
    }

    private func hover(_ id: String?) {
        guard id != hovered else { return }
        hovered = id
        handlers.hover(id ?? focused?.id)
        showPointer()
    }

    private func showPointer() {
        let name = hidesPointer ? "none" : (hovered == nil ? nil : "pointer")
        guard name != cursor else { return }
        cursor = name
        gtk_widget_set_cursor_from_name(widget, name)
    }

    private func begin(_ x: Double, _ y: Double) {
        guard let there = control(x, y) else { return handlers.aside() }
        begin(there)
    }

    private func begin(_ control: ColosseumControl) {
        presses += 1
        let holds = control.kind == .approve, run = presses
        pressing = Pressing(control: control, holds: holds, run: run)
        handlers.touch(control.id, holds)
        guard holds else { return }
        Gtk.after(UInt32(ColosseumWorld.holds * 1000)) { [weak self] in self?.held(run) }
    }

    private func held(_ run: Int) {
        guard let pressing, pressing.run == run else { return }
        self.pressing = nil
        handlers.touch(nil, false)
        handlers.press(pressing.control)
    }

    /// The hand is off it: `there` is where it was let go of.
    private func end(at there: ColosseumControl?, taken: Bool = false) {
        guard let pressing else { return }
        self.pressing = nil
        handlers.touch(nil, false)
        guard !taken, there?.id == pressing.control.id else { return }
        if pressing.holds { handlers.hint(pressing.control) } else if !pressing.control.isTool { handlers.press(pressing.control) }
    }

    /// Ends whatever is being pressed, for nothing: nobody is there to let go of it any more.
    func letGo() {
        keyAt = nil
        end(at: nil, taken: true)
    }

    /// What one of the buttons stands for.
    func control(of button: UnsafeMutablePointer<GtkWidget>) -> ColosseumControl? { shown.values.first { $0.widget == button }?.control }
    func widget(for control: ColosseumControl) -> UnsafeMutablePointer<GtkWidget>? { shown[control.id]?.widget }

    /// Whether an approval is being held.
    var isHolding: Bool { pressing?.holds == true }
}

/// The keyboard's side of it.
extension ColosseumButtons {
    /// The control that has the keyboard.
    var focused: ColosseumControl? { shown.values.first { gtk_widget_has_focus($0.widget) != 0 }?.control }

    private func focusMoved() { handlers.hover(focused?.id ?? hovered) }

    /// The agents from the top left on, the way a digit counts them.
    var agents: [ColosseumControl] { ColosseumWalk.agents(controls) }

    /// The first nine agents, each named after the digit that looks closer at it. One whose corner lies
    /// under a closer look at another has nowhere to show its own.
    func numbered(on native: UnsafeMutablePointer<GtkWidget>) -> [KeyTarget.Tag] {
        agents.prefix(9).enumerated().compactMap { index, agent in
            guard let name = SurfaceKey("\(index + 1)")?.name, let button = shown[agent.id]?.widget,
                let tag = KeyTarget.Tag(row: button, as: name, on: native), isInSight(tag, on: native)
            else { return nil }
            return tag
        }
    }

    /// Whether the world itself is on top where a number would stand, and not a panel over it.
    private func isInSight(_ tag: KeyTarget.Tag, on native: UnsafeMutablePointer<GtkWidget>) -> Bool {
        guard let top = gtk_widget_pick(native, tag.frame.x + 8, tag.frame.y + 8, GTK_PICK_DEFAULT) else { return false }
        return top == widget || gtk_widget_is_ancestor(top, widget) != 0
    }

    /// Has the keyboard at an agent, or nowhere in particular.
    func takeFocus(at agent: String?) {
        gone = nil
        let there = controls.first { $0.kind == .agent && $0.agent == agent }
        gtk_widget_grab_focus(there.flatMap { shown[$0.id]?.widget } ?? widget)
    }

    /// Takes the keyboard one control on or back, round and round.
    func walk(_ step: Int) { stand(on: ColosseumWalk.next(after: focused?.id, by: step, in: controls)) }

    /// Takes the keyboard to what stands that way, and leaves it where it is when nothing does.
    func walk(_ way: ColosseumWalk.Way) { stand(on: ColosseumWalk.beside(focused?.id, way, in: controls)) }

    private func stand(on control: ColosseumControl?) {
        if let button = control.flatMap({ shown[$0.id]?.widget }) { gtk_widget_grab_focus(button) }
    }

    /// The control that has the keyboard, or had it when it left the world and nothing has it since.
    private var held: ColosseumControl? { focused ?? (gtk_widget_is_focus(widget) != 0 ? gone : nil) }

    /// Gives the keyboard back once the controls have been laid again without the one it was on.
    private func keepFocus(from was: ColosseumControl?) {
        gone = nil
        guard let was, focused == nil else { return }
        if let next = ColosseumWalk.instead(of: was, in: controls) { return stand(on: next) }
        gtk_widget_grab_focus(widget)
        gone = was
    }

    /// The longest a key that is held is silent before it repeats.
    private static let repeats: TimeInterval = 1.2

    /// Enter or Space went down on the control that has the keyboard, or a controller's button, which is
    /// no key: an approval is held for as long as the key is and no other goes down, anything else is
    /// pressed. The key repeats while it is held, which is no press.
    func keyDown(_ keyval: UInt32? = nil) -> Bool {
        let now = Date(), isRepeat = keyAt.map { now.timeIntervalSince($0) < Self.repeats } ?? false
        if focused != nil || pressing != nil { keyAt = now }
        guard pressing == nil, !isRepeat else { return true }
        guard let focused else { return false }
        guard focused.kind == .approve else {
            handlers.press(focused)
            return true
        }
        begin(focused)
        if let keyval { KeyLayer.shared.grip(by: keyval) { [weak self] in self?.keyUp() } }
        return true
    }

    func keyUp() {
        keyAt = nil
        if isHolding { end(at: pressing?.control) }
    }

    /// Where a control is, for a menu that opens at it.
    func rect(of kind: ColosseumControl.Kind) -> ColosseumRect? { controls.first { $0.kind == kind }?.rect }
}

/// What a hand does over a widget, in the widget's own points. Nothing is claimed, so whatever is
/// under the hand keeps working.
struct Hands {
    var moved: ((Double, Double) -> Void)?
    var left: () -> Void = {}
    /// A button or a finger went down: 1 for the primary button and for a finger.
    var pressed: ((Double, Double, UInt32) -> Void)?
    var released: (Double, Double) -> Void = { _, _ in }
    /// Something else took the press for itself.
    var taken: () -> Void = {}
    /// Two fingers have spread to `share` of how far apart they began.
    var pinched: ((Double, Pinch) -> Void)?

    enum Pinch { case moves, letGo, taken }

    private final class Box {
        let hands: Hands
        init(_ hands: Hands) { self.hands = hands }
        static func of(_ raw: UnsafeMutableRawPointer?) -> Hands? { raw.map { Unmanaged<Box>.fromOpaque($0).takeUnretainedValue().hands } }
    }

    /// Listens for as long as the widget lives.
    static func lay(on widget: UnsafeMutablePointer<GtkWidget>, _ hands: Hands) {
        var listeners = TailscodeHands()
        if hands.moved != nil {
            listeners.moved = { x, y, raw in Box.of(raw)?.moved?(x, y) }
            listeners.left = { raw in Box.of(raw)?.left() }
        }
        if hands.pressed != nil {
            listeners.pressed = { x, y, button, raw in Box.of(raw)?.pressed?(x, y, button) }
            listeners.released = { x, y, raw in Box.of(raw)?.released(x, y) }
            listeners.taken = { raw in Box.of(raw)?.taken() }
        }
        if hands.pinched != nil {
            listeners.pinched = { share, ended, raw in Box.of(raw)?.pinched?(share, ended == 0 ? .moves : (ended == 1 ? .letGo : .taken)) }
        }
        tailscode_hands_lay(
            widget, listeners, Unmanaged.passRetained(Box(hands)).toOpaque(),
            { raw in if let raw { Unmanaged<Box>.fromOpaque(raw).release() } })
    }
}
