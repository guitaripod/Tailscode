import AppKit
import TailscodeCore

extension SelfTest {
    /// A transformation is a moment nobody can stop to look at, so what it promises is proved off
    /// the objects: the prompt box wears each form's ring with lightning only where the form
    /// crackles, a climb lays the edge run over the whole window above everything and out of the
    /// way of every click, setting off from the foot, the third form shakes the box, and the run is
    /// gone once it has rung.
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
        try expect(
            aura.laps.count == (moving ? 3 : 0),
            "the second form's ring turns, breathes and crackles with lightning while the desk allows movement")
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
        TransformationStage.play(run, in: window, box: host, aura: aura)
        let stage = content.subviews.last as? TransformationStageView
        try expect((stage != nil) == moving, "a god form lays its run over the window while the desk allows movement")
        if let stage {
            try expect(
                stage.frame == content.bounds && stage.hitTest(NSPoint(x: 320, y: 210)) == nil,
                "over the whole window, and never in the way of a click")
            let streaks = stage.layer?.sublayers?.compactMap { $0 as? CAShapeLayer } ?? []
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
        host.removeFromSuperview()
        return checks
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
