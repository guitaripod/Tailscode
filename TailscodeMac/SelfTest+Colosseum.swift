import AppKit
import TailscodeCore

/// The way in and out, the keys, the style and what a Colosseum nobody can see does.
extension AgentsChecks {
    /// A mark in a window under the Colosseum that counts how often the globe left it and came home.
    private final class Mark: NSView, ColosseumDoorway {
        var left = 0
        var home = 0
        var globeRect: NSRect { bounds.insetBy(dx: 4, dy: 4) }
        func globeLeft() { left += 1 }
        func globeCameHome() { home += 1 }
    }

    private static func key(_ characters: String, _ code: UInt16 = 0, up: Bool = false, in window: NSWindow?) throws -> NSEvent {
        guard
            let event = NSEvent.keyEvent(
                with: up ? .keyUp : .keyDown, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: window?.windowNumber ?? 0,
                context: nil, characters: characters, charactersIgnoringModifiers: characters, isARepeat: false, keyCode: code)
        else { throw SelfTestFailure("agents: a key event") }
        return event
    }

    static func theKeyboardDoesWhatAPointerDoes(_ expect: (Bool, String) throws -> Void) async throws {
        let feed = DemoFeed()
        feed.replyDelay = .milliseconds(30)
        let controller = AgentsFixtures.controller(feed)
        await AgentsFixtures.settle(controller)
        guard let stage = controller.stage, let card = feed.board.needsYou.first else { throw SelfTestFailure("agents: a stage and an ask") }
        let agents = stage.buttons.agents
        stage.keyDown(with: try key("1", in: controller.window))
        try expect(controller.look.key == agents.first?.agent, "1 looks closer at the first agent")
        stage.keyDown(with: try key("2", in: controller.window))
        try expect(controller.look.key == agents[1].agent, "2 at the second, in its place")
        stage.keyDown(with: try key("\u{1B}", 53, in: controller.window))
        try expect(!controller.look.isShown && controller.isUp, "Escape goes back to the world first")
        stage.keyDown(with: try key("d", in: controller.window))
        try expect(stage.world.isResting, "d puts out the light")
        stage.keyDown(with: try key("d", in: controller.window))
        try expect(!stage.world.isResting, "and pressed again brings it back")
        stage.keyDown(with: try key("d", in: controller.window))
        controller.stir()
        try expect(!stage.world.isResting, "as whoever comes by does")
        try theArrowsGoToWhatStandsThatWay(controller, stage, expect)

        var walked: [String] = []
        var next = stage.nextKeyView
        while let button = next as? ColosseumButton, walked.count < 60 {
            walked.append(button.control?.id ?? "")
            next = button.nextKeyView
        }
        try expect(walked == stage.buttons.order.compactMap { $0.control?.id } && next === stage, "Tab goes through all there is to press and round again")

        guard let approve = stage.buttons.button(.approve, of: card.id) else { throw SelfTestFailure("agents: an approval to hold") }
        approve.keyDown(with: try key("\r", 36, in: controller.window))
        try expect(stage.buttons.isHolding, "Return on Approve begins to hold it")
        approve.keyUp(with: try key("\r", 36, up: true, in: controller.window))
        try expect(!stage.buttons.isHolding && controller.feed.news.answers[card.id] == .hint && feed.asked.isEmpty, "let go of too soon it says how, and sends nothing")
        approve.keyDown(with: try key("\r", 36, in: controller.window))
        try expect(KeyLayer.shared.sees(try key("\r", 36, in: controller.window)) && stage.buttons.isHolding, "the key that holds it goes on holding it as it repeats")
        try expect(!KeyLayer.shared.sees(try key("d", 2, in: controller.window)) && !stage.buttons.isHolding, "any other key lets go of it, and goes on to mean what it always does")
        try expect(feed.asked.isEmpty, "with nothing said: \(feed.asked)")
        approve.keyDown(with: try key(" ", 49, in: controller.window))
        let sent = await AgentsFixtures.wait(timeout: 3) { feed.asked == ["approve:true:" + card.id] }
        try expect(sent, "held long enough it approves, once: \(feed.asked)")
        approve.keyUp(with: try key(" ", 49, up: true, in: controller.window))
        try expect(feed.asked.count == 1, "and letting go says nothing more")
        guard var stale = approve.control else { throw SelfTestFailure("agents: what Approve stands for") }
        stale.ask = "one that has given way"
        controller.press(stale)
        stale.kind = .deny
        controller.press(stale)
        await AgentsFixtures.settle(controller)
        try expect(feed.asked.count == 1, "a button for a request that has given way answers nothing: \(feed.asked)")
        approve.keyDown(with: try key(" ", 49, in: controller.window))
        stage.keyDown(with: try key("\u{1B}", 53, in: controller.window))
        try expect(controller.passage.standing == .leaving, "Escape with nothing else to leave goes home")
        try expect(!stage.buttons.isHolding, "and lets go of what was being held")
        controller.closeNow()
    }

    /// Each arrow, and the letter that stands for it, gives the keyboard to the control Core says stands
    /// that way, whatever has it now.
    private static func theArrowsGoToWhatStandsThatWay(
        _ controller: ColosseumWindowController, _ stage: ColosseumStageView, _ expect: (Bool, String) throws -> Void
    ) throws {
        func standing() -> ColosseumControl? { (controller.window?.firstResponder as? ColosseumButton)?.control }
        let controls = stage.buttons.order.compactMap(\.control)
        let keys: [(String, UInt16, ColosseumWalk.Way)] = [
            ("\u{F703}", 124, .right), ("\u{F701}", 125, .down), ("l", 37, .right), ("\u{F700}", 126, .up),
            ("\u{F702}", 123, .left), ("j", 38, .down), ("h", 4, .left), ("k", 40, .up),
        ]
        var moved = 0
        for (sign, code, way) in keys {
            let from = standing()
            let aim = ColosseumWalk.beside(from?.id, way, in: controls) ?? from
            (controller.window?.firstResponder ?? stage).keyDown(with: try key(sign, code, in: controller.window))
            try expect(standing()?.id == aim?.id, "\(way) from \(from?.id ?? "nothing") goes to \(aim?.id ?? "nothing"), not \(standing()?.id ?? "nothing")")
            if aim?.id != from?.id { moved += 1 }
        }
        try expect(moved > 3, "and there was somewhere to go: \(moved)")
        controller.window?.makeFirstResponder(stage)
    }

    static func theGlobeComesOutOfItsMarkAndGoesHome(_ expect: (Bool, String) throws -> Void) async throws {
        let feed = DemoFeed()
        let controller = AgentsFixtures.controller(feed)
        controller.closeNow()
        let mark = Mark(frame: NSRect(x: 20, y: 20, width: 40, height: 40))
        try expect(controller.stage == nil && !feed.isOpen, "a closed window holds no world and no tower")
        controller.present(from: mark, over: nil)
        guard let window = controller.window, let stage = controller.stage else { throw SelfTestFailure("agents: a window") }
        try expect(!window.isOpaque && !window.hasShadow, "on its way in the window lets the desk show through")
        try expect(controller.door.place(in: stage) == nil, "a mark that is in no window is not where the globe goes")
        controller.stand(.underWay)
        controller.stand(.open)
        try expect(window.isOpaque && window.hasShadow, "a world that is all there is lets nothing through")
        try expect(mark.left == 1 && mark.home == 0, "the mark is out of sight for as long as the globe is out")
        try expect(controller.windowShouldClose(window) == false && controller.passage.standing == .leaving, "the close button sends it home rather than cutting it off")
        try expect(!window.isOpaque, "with the desk behind it again")
        controller.present(from: mark, over: nil)
        try expect(controller.passage.standing == .coming && controller.stage === stage, "asked for again on its way out it turns round")
        controller.stand(.open)
        controller.onOpenChat = { _ in false }
        controller.openChat("nobody/here")
        try expect(controller.passage.standing == .open, "a chat that is not there to open leaves the world where it is")
        var isGone = false
        controller.leave { isGone = true }
        try expect(!isGone, "what waits for it to be gone waits")
        controller.stand(.gone)
        try expect(isGone && controller.stage == nil && mark.home == 1, "and is told once it is, with the globe back in its mark")
        controller.present(from: mark, over: nil)
        controller.stand(.open)
        controller.leave()
        let over = await AgentsFixtures.wait(timeout: 3) { controller.passage.standing == .away }
        try expect(over && controller.stage == nil, "a way out no display draws is over all the same")
    }

    static func aPinchCarriesTheGlobe(_ expect: (Bool, String) throws -> Void) async throws {
        let feed = DemoFeed()
        let controller = AgentsFixtures.controller(feed)
        await AgentsFixtures.settle(controller)
        controller.stand(.open)
        controller.pinched(.moved(scale: 1.2))
        try expect(!controller.passage.isHeld, "fingers that spread do nothing to a world that is all there is")
        controller.pinched(.moved(scale: 0.8))
        try expect(controller.passage.isHeld && controller.window?.isOpaque == false, "fingers that close take the globe in hand")
        controller.pinched(.ended(scale: 0.9, speed: 0))
        try expect(controller.passage.standing == .coming && !controller.passage.isHeld, "let go of while it is large it comes back")
        controller.stand(.open)
        controller.pinched(.moved(scale: 0.4))
        controller.pinched(.ended(scale: 0.4, speed: 0))
        try expect(controller.passage.standing == .leaving, "let go of while it is small it goes home")
        controller.closeNow()

        let held = AgentsFixtures.controller(DemoFeed())
        await AgentsFixtures.settle(held)
        held.stand(.open)
        guard let approve = held.stage?.buttons.order.first(where: { $0.control?.kind == .approve }) else { throw SelfTestFailure("agents: an approval beside a pinch") }
        held.pinched(.moved(scale: 0.8))
        approve.keyDown(with: try key(" ", 49, in: held.window))
        held.pinched(.ended(scale: 0.9, speed: 0))
        try expect(!held.passage.isHeld, "fingers that let go have let go, whatever a key is doing")
        NotificationCenter.default.post(name: NSWindow.didResignKeyNotification, object: held.window)
        try expect(held.stage?.buttons.isHolding == false, "a hold ends when the keyboard goes to another window")
        held.closeNow()
    }

    static func nothingRunsUnseen(_ expect: (Bool, String) throws -> Void) async throws {
        let feed = DemoFeed()
        let controller = AgentsFixtures.controller(feed)
        controller.stand(.open)
        guard let stage = controller.stage else { throw SelfTestFailure("agents: a stage") }
        try expect(controller.isWatching && feed.isOpen && !stage.world.isUnseen, "while it is seen it reads and draws")
        controller.visibilityOverride = false
        controller.reconcile()
        try expect(!controller.isWatching && !feed.isOpen && stage.world.isUnseen && !controller.awake.isHeld, "and covered it does neither, and lets the screen sleep")
        controller.visibilityOverride = true
        controller.reconcile()
        try expect(feed.isOpen && !stage.world.isUnseen, "uncovered it goes on")
        DisplayGate.assumesVisible = false
        let covered = DisplayGate.allowsColosseum(stage)
        DisplayGate.assumesVisible = true
        try expect(!covered, "a window that is on no screen is not seen")
        controller.closeNow()
        try expect(!controller.awake.isHeld, "a closed one holds nothing")

        try expect(!ColosseumAwake.allows(ColosseumStyle(keepAwake: .never)), "never keeps the screen on for no one")
        try expect(ColosseumAwake.allows(ColosseumStyle(keepAwake: .always), onMains: false), "always keeps it on")
        try expect(!ColosseumAwake.allows(ColosseumStyle(keepAwake: .whileCharging), onMains: false), "and while charging only then")
        let awake = ColosseumAwake()
        awake.hold(true)
        try expect(awake.isHeld, "the display is held awake")
        awake.hold(false)
        try expect(!awake.isHeld, "and let go")
    }

    static func theStyleIsKeptAndFollowed(_ expect: (Bool, String) throws -> Void) async throws {
        let feed = DemoFeed()
        let controller = AgentsFixtures.controller(feed)
        let pane = ColosseumStylePane()
        pane.view.setFrameSize(pane.view.fittingSize)
        pane.view.layoutSubtreeIfNeeded()
        let faults = AgentsFixtures.problems(in: pane.view, label: "style")
        try expect(faults.isEmpty, "the style is whole: \(faults.prefix(3))")
        try expect(Set(pane.controls.keys) == Set(ColosseumSetting.allCases), "and has everything there is to choose")
        for setting in ColosseumSetting.allCases {
            let choices = max(2, setting.choices.count), start = setting.chosen(in: ColosseumStyleStore.current)
            for step in 1...choices {
                let index = (start + step) % choices
                guard let control = pane.controls[setting] else { throw SelfTestFailure("agents: \(setting) has a control") }
                if let popup = control as? NSPopUpButton { popup.selectItem(at: index) } else { (control as? NSSwitch)?.state = index == 1 ? .on : .off }
                control.sendAction(control.action, to: control.target)
                try expect(setting.chosen(in: ColosseumStyleStore.current) == index, "\(setting.title): choice \(index) is kept")
                try expect(controller.style == ColosseumStyleStore.current, "\(setting.title): and the world follows")
            }
        }
        try expect(ColosseumStyleStore.current == .standard, "round again it is as it was")
        ColosseumStyleStore.save(ColosseumSetting.dim.choosing(ColosseumSetting.dim.choices.count - 1, in: ColosseumStyleStore.current))
        let dim = pane.controls[.dim] as? NSPopUpButton
        try expect(dim?.indexOfSelectedItem == ColosseumSetting.dim.choices.count - 1, "a choice made anywhere else shows in the pane")
        UserDefaults.standard.set("{not json", forKey: ColosseumStyleStore.key)
        try expect(ColosseumStyleStore.current == .standard, "and garbage is the standard style")
        ColosseumStyleStore.save(.standard)
        controller.closeNow()
    }
}
