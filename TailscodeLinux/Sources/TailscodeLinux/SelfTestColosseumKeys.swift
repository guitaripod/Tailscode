import CAdw
import CGtkShim
import Foundation
import TailscodeCore

extension SelfTest {
    /// The Colosseum with no pointer: letters on everything a hand could press, arrows that go to what
    /// stands that way, and a keyboard that is never left on something that has gone.
    static func checkColosseumKeys(_ check: ColosseumCheck) throws {
        let view = try check.open()
        let pressable = view.buttons.controls.map(\.label)
        let found = KeyAudit.look(at: check.window)
        try check.expect(found.misses.isEmpty && found.answering >= pressable.count, "nothing in it is missed by the letters: \(found.misses)")
        let named = KeyTarget.all(on: check.window).compactMap { $0.widget.widget.flatMap(Tip.text) }
        try check.expect(pressable.allSatisfy(named.contains), "each control has one of its own: \(named) of \(pressable)")

        let agents = view.buttons.agents
        guard agents.count > 1, let first = agents.first, let approve = view.buttons.controls.first(where: { $0.kind == .approve }) else {
            throw SelfTestFailure("colosseum: nobody to walk to")
        }
        view.buttons.takeFocus(at: first.agent)
        _ = view.handleKey(Keymap.right, 0, in: check.window)
        try check.expect(view.buttons.focused?.id == agents[1].id, "Right goes to the one beside it: \(view.buttons.focused?.label ?? "nothing")")
        _ = view.handleKey(0x68, 0, in: check.window)
        try check.expect(view.buttons.focused?.id == first.id, "and h back: \(view.buttons.focused?.label ?? "nothing")")
        view.buttons.takeFocus(at: approve.agent)
        _ = view.handleKey(0x6a, 0, in: check.window)
        try check.expect(view.buttons.focused?.id == approve.id, "j goes down to what an agent asks: \(view.buttons.focused?.label ?? "nothing")")
        _ = view.handleKey(Keymap.left, 0, in: check.window)
        try check.expect(view.buttons.focused?.kind == .deny, "where Deny is beside it: \(view.buttons.focused?.label ?? "nothing")")
        _ = view.handleKey(0x6b, 0, in: check.window)
        try check.expect(view.buttons.focused?.agent == approve.agent && view.buttons.focused?.kind == .agent, "and k goes back up to who asks")

        try checkHold(check, view, approve)

        _ = view.handleKey(0x64, 0, in: check.window)
        try check.expect(view.glass.isResting, "d sends it dark")
        _ = view.handleKey(0x64, 0, in: check.window)
        try check.expect(!view.glass.isResting, "and d again brings the light back")

        let controls = view.buttons.controls, width = view.glass.screen.width
        view.buttons.show(controls.filter { $0.agent != agents[1].agent }, width: width)
        let near = view.buttons.focused
        try check.expect(near?.kind == .agent && near?.agent != agents[1].agent, "one that leaves hands the keyboard to its neighbour")
        view.buttons.takeFocus(at: first.agent)
        view.buttons.show([], width: width)
        try check.expect(view.buttons.focused == nil, "with nobody there it is on nobody")
        view.buttons.show(controls, width: width)
        try check.expect(view.buttons.focused?.id == first.id, "and goes back to the one it was on when they come back")
        try checkNumbers(check, view)
        try check.leave()
    }

    /// An approval is held by the key that is down and by nothing else: the same key coming again is still
    /// that key, and any other ends it for nothing. The keys go in the way a window hands them on.
    private static func checkHold(_ check: ColosseumCheck, _ view: ColosseumView, _ approve: ColosseumControl) throws {
        func key(_ keyval: UInt32) {
            guard KeyLayer.shared.reads(keyval: keyval, state: 0, in: check.window, asking: true) == nil else { return }
            _ = view.handleKey(keyval, 0, in: check.window)
        }
        let before = check.source.approves.count
        view.buttons.takeFocus(at: approve.agent)
        key(Keymap.down)
        key(Keymap.enter)
        key(Keymap.enter)
        try check.expect(
            view.buttons.focused?.id == approve.id && view.buttons.isHolding, "Enter takes hold of Approve and keeps it as the key repeats")
        key(0x64)
        try check.expect(!view.buttons.isHolding && view.glass.isResting, "any other key lets go of it, and means what it always does")
        key(0x64)
        check.pump(ColosseumWorld.holds + 0.2)
        try check.expect(check.source.approves.count == before, "so that nothing is approved")
        KeyLayer.shared.keyReleased(Keymap.enter)
        view.buttons.takeFocus(at: approve.agent)
    }

    /// Each agent wears the digit that looks closer at it, in a window so small that a closer look at the
    /// first of them lies over the second.
    private static func checkNumbers(_ check: ColosseumCheck, _ view: ColosseumView) throws {
        func numbers() -> [Double] { view.buttons.numbered(on: check.window).map(\.frame.x) }
        gtk_window_set_default_size(ptr(check.window), 700, 620)
        try check.expect(check.wait { view.glass.screen.width < 720 && numbers().count == 2 }, "both agents wear a number: \(numbers())")
        let both = numbers()
        _ = view.handleKey(0x31, 0, in: check.window)
        try check.expect(
            check.wait { numbers().count == 1 && numbers()[0] < both[1] - 100 },
            "a closer look at one covers the other's: \(numbers()) of \(both)")
        _ = view.handleKey(0x31, 0, in: check.window)
        try check.expect(check.wait { numbers().count == 2 }, "which is back once it is over: \(numbers())")
        gtk_window_set_default_size(ptr(check.window), 1200, 800)
        check.wait { view.glass.screen.width > 1100 }
    }
}
