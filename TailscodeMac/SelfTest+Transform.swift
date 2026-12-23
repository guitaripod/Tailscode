import AppKit
import TailscodeCore

extension SelfTest {
    /// A transformation is a moment nobody can stop to look at, so what it promises is proved off
    /// the objects, each held to what the setting says rather than to any one design: the prompt box
    /// wears each level's ring with its marks where the level has them, a climb throws a burst of them
    /// round the box, lays the edge run over the whole window above everything and out of the way of
    /// every click, setting off from the foot, shakes the box where the level does, the window's content
    /// takes the blow while the run's light stays on the edge, the run is gone once it has rung, the
    /// agent is lifted out of the title to power up over the window and flown home, and an area that is
    /// turned off does none of it.
    static func checkTransformation() async throws -> Int {
        var checks = 0
        func expect(_ condition: Bool, _ label: String) throws {
            guard condition else { throw SelfTestFailure("transformation case failed: \(label)") }
            checks += 1
        }
        let moving = ActivityPulse.motionAllowed
        let asSet = Power.current.setting
        defer { PowerStore.update { $0 = asSet } }
        PowerStore.update { $0 = .standard }
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 640, height: 420),
            styleMask: [.titled, .fullSizeContentView], backing: .buffered, defer: false)
        guard let content = window.contentView else { throw SelfTestFailure("transformation: no content view") }
        let host = NSView(frame: NSRect(x: 20, y: 20, width: 400, height: 44))
        content.addSubview(host)
        let aura = ComposerAura(around: host, cornerRadius: 10)

        aura.wear(.two)
        let crackling = Power.current.ring(.two)?.crackling.count ?? 0
        try expect(
            crackling > 2 && aura.laps.count == (moving ? 2 + crackling : 0),
            "a ring with marks of its own turns, breathes and lights them while the desk allows movement")
        aura.wear(.four)
        try expect(
            aura.laps.count == (moving ? 2 : 0) && host.layer?.borderColor == NSColor.clear.cgColor,
            "one without any burns without them, and the ring owns the edge while it does")
        aura.wear(.rest)
        try expect(aura.laps.isEmpty && !aura.isActive, "plain wears nothing")

        try expect(
            Power.current.moment(from: .five, to: .one) == nil,
            "coming down a level is no transformation")
        guard let quake = Power.current.moment(from: .two, to: .three) else {
            throw SelfTestFailure("transformation: the third level has no transformation")
        }
        aura.wear(.three)
        let surface = TransformationStage.Surface(window: window)
        TransformationStage.play(quake, on: surface, box: host, aura: aura)
        try expect(
            (host.layer?.animation(forKey: "quake") != nil) == moving,
            "the third level shakes the prompt box, and holds it still under reduced motion")
        try expect(
            !content.subviews.contains { $0 is TransformationStageView },
            "and runs nothing round the window's edge")

        guard let run = Power.current.moment(from: .three, to: .five), let edge = run.edge else {
            throw SelfTestFailure("transformation: the last level runs no edge")
        }
        aura.wear(.five)
        let thrown = aura.burstMarks
        TransformationStage.play(run, on: surface, box: host, aura: aura)
        try expect(
            aura.burstMarks - thrown == (moving ? Power.current.ring(.five)?.burst.count ?? -1 : 0),
            "the impact throws a burst of marks round the box rather than flashing its whole ring")
        let stage = content.subviews.last as? TransformationStageView
        try expect((stage != nil) == moving, "a level with a run lays it over the window while the desk allows movement")
        try expect(
            (host.layer?.animation(forKey: "jolt") != nil) == moving
                && stage?.layer?.animation(forKey: "jolt") == nil,
            "the window's content takes the blow and the edge's light stays on the corners")
        if let stage {
            try expect(
                stage.frame == content.bounds && stage.hitTest(NSPoint(x: 320, y: 210)) == nil,
                "over the whole window, and never in the way of a click")
            let streaks = stage.layer?.sublayers?.flatMap { $0.sublayers ?? [] }.compactMap { $0 as? CAShapeLayer } ?? []
            try expect(
                streaks.count >= 4 && streaks.allSatisfy { $0.animation(forKey: "strokeEnd") != nil || $0.strokeEnd == 1 },
                "both streaks move along the edge on the render server's clock")
            let start = streaks.first?.path.flatMap(Self.firstPoint)
            let inset = CGFloat(edge.glowLine / 2)
            try expect(
                start.map { abs($0.x - content.bounds.midX) < 1 && abs($0.y - inset) < 1 } ?? false,
                "setting off from the middle of the window's foot, as on every other platform")
            try await Task.sleep(for: .seconds(run.duration + 0.4))
            try expect(stage.superview == nil, "and gone once the ring has rung")
        }
        try checkPick(aura, on: host, in: content, moving: moving, expect: expect)
        try checkOff(aura, on: host, in: window, expect: expect)
        if moving { try await checkLift(in: window, expect: expect) }
        host.removeFromSuperview()
        return checks
    }

    /// A level picked strikes the window as well as the box, without waiting for a message: the last
    /// level's run round the edge and the knock, and the next pick takes the run's place.
    private static func checkPick(
        _ aura: ComposerAura, on host: NSView, in content: NSView, moving: Bool,
        expect: (Bool, String) throws -> Void
    ) throws {
        let runs = { content.subviews.filter { $0 is TransformationStageView }.count }
        host.layer?.removeAnimation(forKey: "jolt")
        aura.wear(.one)
        aura.shifting(level: { nil }) { aura.wear(.five) }
        try expect(
            aura.lastShift?.tier == .five && runs() == (moving ? 1 : 0)
                && (host.layer?.animation(forKey: "jolt") != nil) == moving,
            "picking the last level runs its metal round the window and the window takes the blow")
        aura.shifting(level: { nil }) { aura.wear(.one) }
        try expect(runs() == 0, "and a fall picked after it takes the run away")
    }

    /// Each area turned off takes its own part away and leaves the rest: the box goes dark while its
    /// pick still strikes the window, the window keeps still while the box answers, and with all of it
    /// off a message sent is no moment at all.
    private static func checkOff(
        _ aura: ComposerAura, on host: NSView, in window: NSWindow, expect: (Bool, String) throws -> Void
    ) throws {
        PowerStore.update { $0[.box].isOn = false }
        aura.dress()
        try expect(!aura.isActive && aura.laps.isEmpty && aura.tier == .one, "a box turned off goes dark and keeps its level")
        PowerStore.update {
            $0[.box].isOn = true
            $0[.window].isOn = false
        }
        aura.dress()
        let struck = Power.current.moment(from: .rest, to: .five)
        try expect(
            aura.isActive && struck?.edge == nil && struck?.jolt == nil && struck?.lifts == true,
            "a window turned off keeps still while the agent and the box go on")
        PowerStore.update { $0.isOn = false }
        aura.dress()
        try expect(
            !aura.isActive && Power.current.moment(from: .rest, to: .five) == nil && Power.current.title(.five) == nil,
            "and with power turned off nothing is lit, played or named")
        PowerStore.update { $0 = .standard }
        aura.dress()
    }

    /// The title's face lifted out for a climb: on glass over the window that never takes a click,
    /// the title's own face hidden meanwhile, the double transforming from the level it wore, rising
    /// out of the title, and home again with the title's face back once the level has settled.
    private static func checkLift(in window: NSWindow, expect: (Bool, String) throws -> Void) async throws {
        guard let content = window.contentView, let climb = Power.current.moment(from: .one, to: .two) else {
            throw SelfTestFailure("transformation: no lift to play")
        }
        let whole = AgentFaceView.Size.header.whole
        let source = AgentFaceView(size: .header)
        source.translatesAutoresizingMaskIntoConstraints = true
        source.frame = NSRect(
            x: 300, y: content.isFlipped ? 8 : content.bounds.height - whole - 8, width: whole, height: whole)
        content.addSubview(source)
        let crest = AgentCrest(agent: .claudeCode, name: "Claude Code", maker: nil, tier: .two)
        source.show(crest, icon: nil, seed: "lift")
        TransformationLift.play(
            TransformationLift.Face(
                view: source, before: AgentCrest(agent: .claudeCode, name: "Claude Code", maker: nil, tier: .one),
                after: crest, icon: nil, seed: "lift", pane: content),
            move: climb, in: content)
        let glass = content.subviews.last
        try expect(
            TransformationLift.isLifted && glass.map(TransformationLift.isStage) == true
                && glass?.hitTest(NSPoint(x: 320, y: 210)) == nil,
            "a climb lifts the agent out of the title onto glass over the window, never in the way of a click")
        try expect(source.alphaValue == 0, "the title's own face hides while its double is out")
        let stage = glass?.subviews.first
        let lifted = stage?.subviews.first as? AgentFaceView
        try expect(lifted?.evolving == true, "the double transforms from the level the title wore into the one it climbed to")
        guard let stage, let glass, let lifted,
            let first = ((stage.layer?.animation(forKey: "lift") as? CAKeyframeAnimation)?.values?.first as? NSValue)?
                .caTransform3DValue
        else { throw SelfTestFailure("transformation case failed: the lifted face has no flight on the render server") }
        let middle = CGPoint(x: stage.bounds.midX, y: stage.bounds.midY)
        let setsOut = CGPoint(
            x: stage.frame.minX + middle.x * first.m11 + first.m41,
            y: stage.frame.minY + middle.y * first.m22 + first.m42)
        let title = glass.convert(source.bounds, from: source)
        try expect(
            hypot(setsOut.x - title.midX, setsOut.y - title.midY) < 2
                && abs(first.m11 - source.frame.width / lifted.frame.width) < 0.01,
            "springing out of the title at the title's size, on the render server's clock")
        try await Task.sleep(for: .seconds(climb.duration + FaceJourney.settle + 0.2))
        try expect(
            !TransformationLift.isLifted && glass.superview == nil && source.alphaValue == 1,
            "and home again, the title's face back, once the level has settled")
        try await checkArrival(of: source, in: content, expect: expect)
        source.removeFromSuperview()
    }

    /// A chat that begins calls its agent up out of the box to the middle of the empty page and home by a
    /// way of its own, at rest as at any level, landing where the title's face is by then.
    private static func checkArrival(
        of source: AgentFaceView, in content: NSView, expect: (Bool, String) throws -> Void
    ) async throws {
        let box = NSView(frame: NSRect(x: 120, y: content.isFlipped ? content.bounds.height - 70 : 20, width: 400, height: 50))
        content.addSubview(box)
        defer { box.removeFromSuperview() }
        func crest(_ tier: PowerTier) -> AgentCrest {
            AgentCrest(agent: .claudeCode, name: "Claude Code", maker: nil, tier: tier)
        }
        guard let move = Power.current.arrival(at: .rest) else {
            throw SelfTestFailure("transformation: a chat that begins at rest has no arrival")
        }
        TransformationLift.play(
            TransformationLift.Face(
                view: source, before: crest(.rest), after: crest(.rest), icon: nil, seed: "arrival", pane: content, box: box,
                begins: true, calledUp: true),
            move: move, in: content)
        guard let journey = TransformationLift.journey, let glass = content.subviews.last else {
            throw SelfTestFailure("transformation: a chat that begins calls no agent up")
        }
        let foot = glass.convert(box.bounds, from: box)
        try expect(
            abs(journey.from.x - foot.midX) < 1 && abs(journey.from.y - foot.midY) < 1 && journey.from.y > journey.stand.y
                && journey.stand.y > journey.home.y,
            "a chat that begins calls its agent up out of the box to the page over it")
        try expect(
            glass.layer?.sublayers?.contains { !($0.sublayers ?? []).isEmpty && $0.delegate == nil } == true,
            "with its light on the page under it")
        let moved = source.frame.offsetBy(dx: -90, dy: 0)
        source.frame = moved
        try await Task.sleep(for: .seconds(journey.leavesAt + 0.1))
        let title = glass.convert(source.bounds, from: source)
        try expect(
            TransformationLift.journey.map { abs($0.home.x - title.midX) < 1 && abs($0.home.y - title.midY) < 1 } == true,
            "and a title that moved meanwhile is where it lands")
        try await Task.sleep(for: .seconds(journey.landsAt - journey.leavesAt))
        try expect(source.alphaValue == 1, "and the title's own face takes the landing, over the glass it stands on")
        try await Task.sleep(for: .seconds(FaceJourney.settle + 0.2))
        try expect(!TransformationLift.isLifted && glass.superview == nil, "home again")
    }

    private static func firstPoint(of path: CGPath) -> CGPoint? {
        var first: CGPoint?
        path.applyWithBlock { element in
            guard first == nil, element.pointee.type == .moveToPoint else { return }
            first = element.pointee.points[0]
        }
        return first
    }
}
