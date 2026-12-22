import AppKit
import TailscodeCore

extension SelfTest {
    /// A transformation is a moment nobody can stop to look at, so what it promises is proved off
    /// the objects: the prompt box wears each form's ring with bolts of lightning only where the form
    /// crackles, a climb throws a burst of bolts round the box, lays the edge run over the whole
    /// window above everything and out of the way of every click, setting off from the foot, the
    /// third form shakes the box, the window's content takes the blow while the run's light stays
    /// on the edge, the run is gone once it has rung, and the agent is lifted out of the title to
    /// power up over the window and flown home.
    static func checkTransformation() async throws -> Int {
        var checks = 0
        func expect(_ condition: Bool, _ label: String) throws {
            guard condition else { throw SelfTestFailure("transformation case failed: \(label)") }
            checks += 1
        }
        let moving = ActivityPulse.motionAllowed
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 640, height: 420),
            styleMask: [.titled, .fullSizeContentView], backing: .buffered, defer: false)
        guard let content = window.contentView else { throw SelfTestFailure("transformation: no content view") }
        let host = NSView(frame: NSRect(x: 20, y: 20, width: 400, height: 44))
        content.addSubview(host)
        let aura = ComposerAura(around: host, cornerRadius: 10)

        aura.wear(.charged)
        let crackling = ComposerAuraLook.of(.charged)?.crackling.count ?? 0
        try expect(
            crackling > 2 && aura.laps.count == (moving ? 2 + crackling : 0),
            "the second form's ring turns, breathes and crackles with bolts of lightning while the desk allows movement")
        aura.wear(.crimson)
        try expect(
            aura.laps.count == (moving ? 2 : 0) && host.layer?.borderColor == NSColor.clear.cgColor,
            "a god form burns without lightning, and the ring owns the edge while it does")
        aura.wear(.plain)
        try expect(aura.laps.isEmpty && !aura.isActive, "plain wears nothing")

        try expect(
            AuraTransformation.climb(from: .azure, to: .gold) == nil,
            "coming down a level is no transformation")
        guard let quake = AuraTransformation.climb(from: .charged, to: .towering) else {
            throw SelfTestFailure("transformation: the third form has no transformation")
        }
        aura.wear(.towering)
        TransformationStage.play(quake, in: window, box: host, aura: aura)
        try expect(
            (host.layer?.animation(forKey: "quake") != nil) == moving,
            "the third form shakes the prompt box, and holds it still under reduced motion")
        try expect(
            !content.subviews.contains { $0 is TransformationStageView },
            "and runs nothing round the window's edge")

        guard let run = AuraTransformation.climb(from: .towering, to: .azure), let edge = run.edge else {
            throw SelfTestFailure("transformation: the last form runs no edge")
        }
        aura.wear(.azure)
        let thrown = aura.burstBolts
        TransformationStage.play(run, in: window, box: host, aura: aura)
        try expect(
            aura.burstBolts - thrown == (moving ? ComposerAuraLook.of(.azure)?.burst.count ?? -1 : 0),
            "the impact throws a burst of bolts round the box rather than flashing its whole ring")
        let stage = content.subviews.last as? TransformationStageView
        try expect((stage != nil) == moving, "a god form lays its run over the window while the desk allows movement")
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
        if moving { try await checkLift(in: window, expect: expect) }
        host.removeFromSuperview()
        return checks
    }

    /// A level picked strikes the window as well as the box, without waiting for a message: the god
    /// form's run round the edge and the knock, and the next pick takes the run's place.
    private static func checkPick(
        _ aura: ComposerAura, on host: NSView, in content: NSView, moving: Bool,
        expect: (Bool, String) throws -> Void
    ) throws {
        let runs = { content.subviews.filter { $0 is TransformationStageView }.count }
        host.layer?.removeAnimation(forKey: "jolt")
        aura.wear(.gold)
        aura.shifting(level: { nil }) { aura.wear(.azure) }
        try expect(
            aura.lastShift?.form == .azure && runs() == (moving ? 1 : 0)
                && (host.layer?.animation(forKey: "jolt") != nil) == moving,
            "picking the last form runs its metal round the window and the window takes the blow")
        aura.shifting(level: { nil }) { aura.wear(.gold) }
        try expect(runs() == 0, "and a fall picked after it takes the run away")
    }

    /// The title's face lifted out for a climb: on glass over the window that never takes a click,
    /// the title's own face hidden meanwhile, the double transforming from the form it wore, rising
    /// out of the title, and home again with the title's face back once the form has settled.
    private static func checkLift(in window: NSWindow, expect: (Bool, String) throws -> Void) async throws {
        guard let content = window.contentView, let climb = AuraTransformation.climb(from: .gold, to: .charged) else {
            throw SelfTestFailure("transformation: no lift to play")
        }
        let whole = AgentFaceView.Size.header.whole
        let source = AgentFaceView(size: .header)
        source.translatesAutoresizingMaskIntoConstraints = true
        source.frame = NSRect(
            x: 300, y: content.isFlipped ? 8 : content.bounds.height - whole - 8, width: whole, height: whole)
        content.addSubview(source)
        let crest = AgentCrest(agent: .claudeCode, name: "Claude Code", maker: nil, form: .charged)
        source.show(crest, icon: nil, seed: "lift")
        TransformationLift.play(
            TransformationLift.Face(
                view: source, before: AgentCrest(agent: .claudeCode, name: "Claude Code", maker: nil, form: .gold),
                after: crest, icon: nil, seed: "lift", pane: content),
            move: climb, in: window)
        let glass = content.subviews.last
        try expect(
            TransformationLift.isLifted && glass.map(TransformationLift.isStage) == true
                && glass?.hitTest(NSPoint(x: 320, y: 210)) == nil,
            "a climb lifts the agent out of the title onto glass over the window, never in the way of a click")
        try expect(source.alphaValue == 0, "the title's own face hides while its double is out")
        let stage = glass?.subviews.first
        let lifted = stage?.subviews.first as? AgentFaceView
        try expect(lifted?.evolving == true, "the double transforms from the form the title wore into the one it climbed to")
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
        try await Task.sleep(for: .seconds(climb.duration + 0.2))
        try expect(
            !TransformationLift.isLifted && glass.superview == nil && source.alphaValue == 1,
            "and home again, the title's face back, once the form has settled")
        source.removeFromSuperview()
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
