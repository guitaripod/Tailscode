import AppKit
import MidgarCore
import TailscodeCore
import TailscodeMetal

/// The way in and out: the globe grows out of the mark that was pressed until its glass is behind the
/// eye, and draws back into it, over the window that mark is in. It is the world's own drawing, on the
/// world's own thread, so it goes on however busy the app is, and it can be turned round or taken in
/// the hand at any moment.
extension ColosseumWindowController {
    /// The way out is taken to be over by then, whatever the display did.
    private static let longestWayOut: Duration = .milliseconds(1300)
    /// Let go of any smaller than this, it goes home.
    private static let comesBack = 0.70
    /// Let go of any faster than this, in opennesses a second, it goes where it was thrown.
    private static let thrown = 1.0

    /// Whether it is up, or on its way there.
    var isUp: Bool { passage.standing == .coming || passage.standing == .open }

    /// The agents a digit looks closer at, each with its digit, while this window has them.
    func numberedAgents(in window: NSWindow) -> [(view: NSView, frame: NSRect, tag: KeyTag)] {
        window === self.window && passage.standing == .open ? stage?.buttons.numbered ?? [] : []
    }

    /// Lets the world in, out of `source`; one that is there already comes forward, and one that is
    /// leaving turns round.
    func present(from source: (any ColosseumDoorway)?, over front: NSWindow?) {
        MidgarSignals.noteScreen("agents", feature: true)
        guard passage.standing == .away else {
            if passage.standing == .leaving { comeBack() }
            comeForward()
            return reconcile()
        }
        door = ColosseumDoor(source)
        self.front = front
        let stage = furnish()
        passage = Passage()
        passage.standing = .coming
        passage.began = Date()
        dress(isAll: false)
        comeForward()
        reconcile()
        stage.world.enter(from: door.place(in: stage), fades: isStill)
    }

    private func comeForward() {
        guard visibilityOverride == nil else { return }
        if window?.isMiniaturized == true { window?.deminiaturize(nil) }
        window?.makeKeyAndOrderFront(nil)
    }

    /// The shortcut's answer: one that is in front leaves, and any other comes there.
    func toggle(from source: (any ColosseumDoorway)?, over front: NSWindow?) {
        if isUp, visibilityOverride ?? (window?.isKeyWindow == true) { leave() } else { present(from: source, over: front) }
    }

    /// Goes back the way it came, and calls `done` once nothing of it is left.
    func leave(then done: (() -> Void)? = nil) {
        guard let stage, passage.standing != .away else { done?(); return }
        if let done { passage.whenGone.append(done) }
        guard passage.standing != .leaving else { return }
        guard !isFullScreen, !passage.isTurning else {
            guard !passage.leavesFullScreen else { return }
            passage.leavesFullScreen = true
            if !passage.isTurning { window?.toggleFullScreen(nil) }
            return
        }
        guard window?.isMiniaturized != true else { return vanish() }
        takeOut()
        setOut()
        stage.world.leave(to: door.place(in: stage), fades: isStill)
    }

    /// Everything about leaving but the globe's own way.
    private func setOut() {
        passage.standing = .leaving
        passage.isHeld = false
        look.close()
        stylePane?.close()
        stage?.buttons.letGo()
        dress(isAll: false)
        reconcile()
        passage.watch?.cancel()
        passage.watch = Task { [weak self] in
            try? await Task.sleep(for: Self.longestWayOut)
            guard !Task.isCancelled else { return }
            self?.vanish()
        }
    }

    /// Asked for again while it is leaving, it turns round where it is.
    private func comeBack() {
        passage.standing = .coming
        passage.whenGone = []
        passage.watch?.cancel()
        stage?.world.release(opening: true, speed: 0)
    }

    func stand(_ standing: ColosseumStanding) {
        switch standing {
        case .underWay:
            takeOut()
        case .open:
            guard isUp, !passage.isHeld else { return }
            passage.standing = .open
            takeOut()
            dress(isAll: true)
            reconcile()
        case .gone:
            if passage.standing == .leaving { vanish() }
        }
    }

    private func vanish() {
        guard passage.standing == .leaving || passage.standing == .open else { return }
        let done = passage.whenGone
        putAway()
        window?.orderOut(nil)
        done.forEach { $0() }
    }

    /// Gone at once, with nothing to be seen of it.
    func closeNow() {
        if passage.standing != .away { putAway() }
    }

    private func putAway() {
        passage.watch?.cancel()
        let wasOut = passage.isOut
        passage = Passage()
        clear()
        dress(isAll: false)
        if wasOut { door.globeCameHome() }
    }

    /// The mark the globe goes home to is not to be seen while the globe is out of it.
    private func takeOut() {
        guard !passage.isOut else { return }
        passage.isOut = true
        door.globeLeft()
    }

    /// Two fingers that close on the world make a globe of it, as small as they are close; let go of
    /// while it is small, or thrown, it goes home.
    func pinched(_ pinch: ColosseumStageView.Pinch) {
        guard let stage, isUp else { return }
        switch pinch {
        case .moved(let scale):
            guard !isFullScreen, !stage.buttons.isHolding, scale < 1 || passage.isHeld else { return }
            if !passage.isHeld {
                passage.isHeld = true
                look.close()
                dress(isAll: false)
            }
            stage.world.hold(Self.openness(scale), from: door.place(in: stage))
        case .ended(let scale, let speed):
            guard passage.isHeld else { return }
            passage.isHeld = false
            let openness = Self.openness(scale), rate = 0.88 * min(4, max(-4, speed))
            let leaves = openness < Self.comesBack ? rate < Self.thrown : rate < -Self.thrown
            if leaves { setOut() } else { passage.standing = .coming }
            stage.world.release(opening: !leaves, speed: rate)
        }
    }

    private static func openness(_ scale: Double) -> Double { 0.12 + 0.88 * min(1, max(0, scale)) }
}
