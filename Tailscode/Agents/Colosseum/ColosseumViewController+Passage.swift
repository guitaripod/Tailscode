import MidgarCore
import TailscodeCore
import TailscodeMetal
import UIKit

/// The way in and out: the globe grows out of the button that was pressed until its glass is behind
/// the eye, and draws back into it; out of a small window onto the world, the window itself grows until it is
/// the whole screen, and shrinks back to what it was. It is the world's own drawing, on the world's own thread, so it
/// goes on however busy the app is, and it can be turned round or taken in the hand at any moment.
extension ColosseumViewController: UIGestureRecognizerDelegate {
    /// How long after setting out the globe has the status bar under it.
    private static let overTheBar: Duration = .milliseconds(400)
    /// The way out is taken to be over by then, whatever the display did.
    private static let longestWayOut: Duration = .milliseconds(1300)
    /// Let go of any smaller than this, it goes home.
    private static let comesBack = 0.70
    /// Let go of any faster than this, in opennesses a second, it goes where it was thrown.
    private static let thrown = 1.0
    /// How far a finger has to carry it before it is as small as it gets, in points.
    private static let farthest: CGFloat = 700

    func enter() {
        guard !passage.hasEntered, !passage.isHeld else { return }
        passage.hasEntered = true
        guard !standalone, let step = door.wayIn(view), step.window != nil else { return setIn(from: standalone ? nil : door.wayIn(view), showing: nil) }
        door.look(over: view) { [weak self] seen in
            guard let self, !self.passage.isLeaving, !self.passage.isHeld else { return }
            self.setIn(from: self.door.wayIn(self.view), showing: seen)
        }
    }

    private func setIn(from step: ColosseumDoorstep?, showing seen: CGImage?) {
        begin()
        world.enter(from: step?.rect, of: step?.window, showing: seen, fades: UIAccessibility.isReduceMotionEnabled)
    }

    /// The globe is on its way, by itself or in a hand.
    private func begin() {
        passage.hasEntered = true
        buttons.isUserInteractionEnabled = true
        post(covered: true)
        passage.status?.cancel()
        passage.status = Task { [weak self] in
            try? await Task.sleep(for: MidgarFilmPace.stretched(Self.overTheBar))
            guard !Task.isCancelled, let self, !self.passage.isLeaving, !self.passage.isHeld else { return }
            self.hideStatus(true)
        }
    }

    /// Drawn out of the screen's edge by a finger, as far as `openness`.
    func draw(out openness: Double, of edge: CGRect) {
        if !passage.isHeld {
            passage.isHeld = true
            passage.hasEntered = true
            post(covered: true)
        }
        world.hold(openness, from: edge)
    }

    /// A finger lets go of it: it goes home, or on to being all there is.
    func letGo(leaving: Bool, speed: Double, flung: CGPoint = .zero) {
        guard passage.isHeld else { return }
        passage.isHeld = false
        if leaving {
            setOut()
            showWindow(door.wayOut(view))
        } else {
            begin()
        }
        world.release(opening: !leaving, speed: speed, flung: flung)
    }

    /// Goes back the way it came, and calls `done` once nothing of it is left.
    func leave(then done: (() -> Void)? = nil) {
        if let done { passage.whenGone.append(done) }
        guard !passage.isLeaving else { return }
        takeOut()
        setOut()
        let step = door.wayOut(view), fades = UIAccessibility.isReduceMotionEnabled
        world.leave(to: step?.rect, of: step?.window, fades: fades)
        showWindow(step)
    }

    /// Has the world end with what the window it goes back into shows.
    private func showWindow(_ step: ColosseumDoorstep?) {
        guard step?.window != nil else { return }
        door.look(over: view) { [weak self] in self?.world.glance($0) }
    }

    /// Everything about leaving but the globe's own way. A hand that still has hold of it has let go.
    private func setOut() {
        passage.isLeaving = true
        passage.isHeld = false
        buttons.isUserInteractionEnabled = false
        buttons.letGo()
        cover(false)
        hideStatus(false)
        post(covered: false)
        passage.watch?.cancel()
        passage.watch = Task { [weak self] in
            try? await Task.sleep(for: MidgarFilmPace.stretched(Self.longestWayOut))
            guard !Task.isCancelled else { return }
            self?.vanish()
        }
    }

    /// Asked for again while it is leaving, it turns round where it is.
    func comeBack() {
        guard passage.isLeaving, !passage.isGone else { return }
        passage.isLeaving = false
        passage.whenGone = []
        passage.watch?.cancel()
        begin()
        if door.isDoorway { takeOut() }
        world.release(opening: true, speed: 0)
    }

    func stand(_ standing: ColosseumStanding) {
        switch standing {
        case .underWay:
            if door.isDoorway { takeOut() }
        case .open:
            guard !passage.isLeaving, !passage.isHeld else { return }
            takeOut()
            cover(true)
        case .gone:
            vanish()
        }
    }

    /// The pane lies on the window it came out of: that is there again under it, before the pane goes.
    func land() {
        guard passage.isLeaving, !passage.isGone, passage.isOut else { return }
        passage.isOut = false
        door.set(isOut: false, over: view)
    }

    private func vanish() {
        guard passage.isLeaving, !passage.isGone else { return }
        if let above = presentedViewController {
            guard above.isBeingDismissed, let turn = above.transitionCoordinator else { return above.dismiss(animated: false) { self.vanish() } }
            turn.animate(alongsideTransition: nil) { _ in self.vanish() }
            return
        }
        passage.isGone = true
        passage.watch?.cancel()
        suspend()
        let done = passage.whenGone
        passage.whenGone = []
        if standalone {
            if let session = view.window?.windowScene?.session {
                UIApplication.shared.requestSceneSessionDestruction(session, options: nil, errorHandler: nil)
            }
            return done.forEach { $0() }
        }
        if passage.isOut { door.set(isOut: false, over: view) }
        guard let host = presentingViewController else { return done.forEach { $0() } }
        host.dismiss(animated: false) { done.forEach { $0() } }
    }

    /// The button the globe goes home to is not to be seen while the globe is out of it.
    private func takeOut() {
        guard !passage.isOut, !standalone else { return }
        passage.isOut = true
        door.set(isOut: true, over: view)
    }

    /// What it stands over is out of sight while the world is all there is, so nothing there is drawn
    /// or moves for nobody.
    func cover(_ covers: Bool) {
        guard covers == passage.covered.isEmpty, !standalone else { return }
        view.backgroundColor = covers ? .black : .clear
        if covers {
            let under = sequence(first: presentingViewController, next: { $0?.presentingViewController })
            passage.covered = under.compactMap { $0?.viewIfLoaded }.filter { !$0.isHidden }
        }
        for screen in passage.covered { screen.isHidden = covers }
        if !covers { passage.covered = [] }
    }

    /// What it stands over is there again from the moment a finger is down on the way out, so the way back has the display
    /// to itself; and out of sight once more when that finger lets go of nothing.
    func uncover(for id: String?) {
        if let id, world.controls.first(where: { $0.kind == .close })?.id == id { return cover(false) }
        guard passage.covered.isEmpty, world.standing == .open else { return }
        DispatchQueue.main.async { [weak self] in
            guard let self, self.world.standing == .open, !self.passage.isLeaving, !self.passage.isHeld, !self.buttons.isPressed else { return }
            self.cover(true)
        }
    }

    private func hideStatus(_ hides: Bool) {
        passage.status?.cancel()
        guard passage.hidesStatus != hides else { return }
        passage.hidesStatus = hides
        UIView.animate(withDuration: 0.25) { self.setNeedsStatusBarAppearanceUpdate() }
    }

    private func post(covered: Bool) {
        guard !standalone, let scene = view.window?.windowScene else { return }
        NotificationCenter.default.post(name: AgentsPresenter.boardCoverDidChange, object: scene, userInfo: ["covered": covered])
    }

    func installPulls() {
        let pan = UIPanGestureRecognizer(target: self, action: #selector(pulled(_:)))
        pan.maximumNumberOfTouches = 1
        let pinch = UIPinchGestureRecognizer(target: self, action: #selector(pinched(_:)))
        let spy = TouchSpy { [weak self] in self?.stir() }
        let tap = UITapGestureRecognizer(target: self, action: #selector(tapped))
        for gesture in [pan, pinch, spy, tap] {
            gesture.delegate = self
            view.addGestureRecognizer(gesture)
        }
    }

    /// Somebody is there, which brings the light back.
    func stir() {
        touchedAt = Date()
        world.stir()
    }

    /// A tap on the fight itself.
    @objc private func tapped() { rally() }

    func gestureRecognizer(_ gesture: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
        !(gesture is UITapGestureRecognizer) || !(touch.view is UIControl)
    }

    func gestureRecognizerShouldBegin(_ gesture: UIGestureRecognizer) -> Bool {
        if gesture is UITapGestureRecognizer { return style.room == .raid && passage.hasEntered && !passage.isLeaving }
        return gesture is TouchSpy || (!standalone && !passage.isLeaving && passage.hasEntered && !buttons.isHolding)
    }

    func gestureRecognizer(_ gesture: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool {
        gesture is TouchSpy || other is TouchSpy
    }

    /// A finger that pulls the world away makes a globe of it, the smaller the further it is carried.
    @objc private func pulled(_ pan: UIPanGestureRecognizer) {
        let moved = pan.translation(in: view), speed = pan.velocity(in: view)
        let away = hypot(moved.x, moved.y), reach = 0.75 * min(view.bounds.height, Self.farthest)
        let outward = away > 0 ? (moved.x * speed.x + moved.y * speed.y) / away : 0
        carry(
            pan, openness: Self.openness(carried: Double(away / reach)), aside: moved, speed: -Self.pull * Double(outward / reach),
            flung: speed)
    }

    @objc private func pinched(_ pinch: UIPinchGestureRecognizer) {
        let small = Double(min(1, max(0, pinch.scale)))
        carry(pinch, openness: 0.12 + 0.88 * small, aside: .zero, speed: 0.88 * Double(min(4, max(-4, pinch.velocity))), flung: .zero)
    }

    private static let pull = 1.3
    private static func openness(carried share: Double) -> Double { 1 - 0.88 * (1 - exp(-pull * share)) }

    private func carry(_ gesture: UIGestureRecognizer, openness: Double, aside: CGPoint, speed: Double, flung: CGPoint) {
        switch gesture.state {
        case .began, .changed:
            guard !passage.isLeaving else { return }
            if !passage.isHeld {
                passage.isHeld = true
                buttons.isUserInteractionEnabled = false
                cover(false)
                hideStatus(false)
            }
            let step = door.wayOut(view)
            world.hold(openness, aside: aside, from: step?.rect, of: step?.window)
        case .ended, .cancelled, .failed:
            let leaves = gesture.state == .ended && (openness < Self.comesBack ? speed < Self.thrown : speed < -Self.thrown)
            letGo(leaving: leaves, speed: speed, flung: flung)
        default:
            break
        }
    }
}
