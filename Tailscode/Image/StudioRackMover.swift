import MidgarCore
import TailscodeCore
import UIKit

/// The hand on a shelf's drawer: one finger pulls it out and pushes it back, two make its tiles larger and
/// smaller.
///
/// Everything on screen follows from one number, how far the drawer is out or how far the tiles are to
/// their next size, whether a finger sets it or a spring does. So a drawer on its way can be caught and
/// taken anywhere, and it leaves the finger at the speed the finger had.
@MainActor
final class StudioRackMover: NSObject {
    /// Where the drawer rests, or is on its way to.
    private(set) var rest = StudioDrawer.Rest.row
    private unowned let rack: StudioRack
    private lazy var pan = UIPanGestureRecognizer(target: self, action: #selector(panned(_:)))
    private lazy var pinch = UIPinchGestureRecognizer(target: self, action: #selector(pinched(_:)))
    /// How tall the drawer would be if it gave nothing away past its ends.
    private var pulled = 0.0
    private var pull: StudioDrawerPull?
    private var pullStart = 0.0
    private var spring: StudioSpring?
    private var zoom: Zoom?
    private var link: CADisplayLink?
    private var lastFrame: CFTimeInterval = 0
    /// How hard the drawer will be felt to arrive, once.
    private var landing: Double?

    private struct Zoom {
        var columns: Int
        var next: Int
        /// The scale the fingers had when the tiles last came to a size.
        var base: CGFloat = 1
        /// The tile under the fingers, and where on the screen it is held.
        let held: Int
        let spot: Double
    }

    /// How fast a drawer may leave a finger. Faster than this is a slip, and it would only overshoot.
    private static let topSpeed = 4200.0

    init(_ rack: StudioRack) {
        self.rack = rack
        super.init()
    }

    func take(_ box: UIView) {
        pan.maximumNumberOfTouches = 1
        pan.delegate = self
        pinch.delegate = self
        box.addGestureRecognizer(pan)
        rack.grid.addGestureRecognizer(pinch)
        rack.grid.panGestureRecognizer.require(toFail: pan)
    }

    /// Whether the tiles are between two places.
    var isMoving: Bool { rack.layout.blend != nil }

    private var count: Int {
        rack.grid.numberOfSections > 0 ? rack.grid.numberOfItems(inSection: 0) : 0
    }

    /// The screen changed around it: at rest it takes the room there is now, on its way it goes where that
    /// has moved to.
    func roomChanged() {
        let drawer = rack.drawer
        if rest == .gallery, !drawer.opens { return stow() }
        guard isMoving, zoom == nil else {
            pulled = drawer.height(at: rest)
            return rack.stand(at: CGFloat(pulled))
        }
        spring?.target = drawer.height(at: rest)
        show()
    }

    func widthChanged() {
        finish()
        rack.layout.invalidateLayout()
    }

    /// Ends whatever is under way where it was going.
    func finish() {
        guard isMoving else { return }
        letGo()
        if zoom != nil { arriveAtSize() } else { arrive() }
    }

    /// The row again, at once.
    func stow() {
        guard isMoving || rest == .gallery else { return }
        letGo()
        zoom = nil
        halt()
        rest = .row
        rack.layout.blend = nil
        rack.grid.isScrollEnabled = true
        rack.grid.contentOffset = .zero
        rack.layout.invalidateLayout()
        pulled = rack.drawer.row
        rack.stand(at: CGFloat(pulled))
        rack.rested()
    }

    func go(to next: StudioDrawer.Rest, animated: Bool) {
        letGo()
        if zoom != nil { arriveAtSize() }
        setOut()
        landing = nil
        leave(for: next, velocity: spring?.velocity ?? 0, animated: animated)
    }

    /// Takes the drawer from the finger that has it, which then moves nothing until it is lifted.
    private func letGo() {
        pull = nil
        for gesture in [pan, pinch] where gesture.state == .began || gesture.state == .changed {
            gesture.isEnabled = false
            gesture.isEnabled = true
        }
    }
}

/// Out and back.
extension StudioRackMover {
    /// Fixes where the tiles come from and where they go before the first of them moves. Going out, the
    /// first picture in the row begins the gallery's first line. Going back, the one on the stage stands in
    /// the middle of the row if it was in sight, else whatever was in the middle of the gallery.
    private func setOut() {
        guard rack.layout.blend == nil else { return }
        let grid = rack.grid
        let width = grid.bounds.width
        let row = rack.tiles(open: false, width: width)
        let gallery = rack.tiles(open: true, width: width)
        let (across, down) = (Double(width), Double(rack.galleryRoom))
        let place = grid.contentOffset
        grid.setContentOffset(place, animated: false)
        grid.isScrollEnabled = false
        let from: Double
        let to: Double
        if rest == .row {
            from = row.clamped(Double(place.x), room: across, count: count)
            let lead = row.indexes(from: from + row.side / 2, length: across, count: count).first ?? 0
            to = gallery.offset(holding: lead, at: gallery.top + gallery.side / 2, room: down, count: count)
        } else {
            to = gallery.clamped(Double(place.y), room: down, count: count)
            let seen = gallery.indexes(from: to, length: down, count: count)
            let marked = rack.marked?()?.item
            let kept = marked.flatMap { seen.contains($0) ? $0 : nil } ?? (seen.lowerBound + seen.upperBound) / 2
            from = row.offset(holding: min(kept, max(count - 1, 0)), at: across / 2, room: across, count: count)
        }
        pulled = rack.drawer.height(at: rest)
        rack.layout.blend = StudioTileBlend(
            from: .init(row, offset: from, room: across), to: .init(gallery, offset: to, room: down),
            progress: rest == .row ? 0 : 1)
    }

    private func show() {
        let drawer = rack.drawer
        let height = drawer.shown(pulled)
        UIView.performWithoutAnimation {
            rack.layout.blend?.progress = drawer.openness(height)
            rack.stand(at: CGFloat(height))
            rack.layout.invalidateLayout()
        }
    }

    @objc private func panned(_ gesture: UIPanGestureRecognizer) {
        switch gesture.state {
        case .began:
            setOut()
            halt()
            pull = StudioDrawerPull(rack.drawer, resting: rest, height: pulled)
            pullStart = pulled
            gesture.setTranslation(.zero, in: rack)
        case .changed:
            guard pull != nil else { return }
            pulled = pullStart - Double(gesture.translation(in: rack).y)
            if pull?.move(to: pulled) == true { decided() }
            show()
        case .ended:
            guard let pull else { return }
            self.pull = nil
            let speed = min(max(-Double(gesture.velocity(in: rack).y), -Self.topSpeed), Self.topSpeed)
            landing = min(1, 0.25 + abs(speed) / 3000)
            leave(for: pull.released(velocity: speed), velocity: speed, animated: true)
        case .cancelled, .failed:
            guard pull != nil else { return }
            pull = nil
            leave(for: rest, velocity: 0, animated: true)
        default: break
        }
    }

    /// The finger went far enough, or came back: from here letting go does the other thing.
    private func decided() {
        guard let going = pull?.rest else { return }
        if going == rest { Theme.Haptics.notch() } else { Theme.Haptics.hold() }
        let face: StudioRackHandle.Face = rest == .gallery ? .down : going == .gallery ? .up : .flat
        rack.handle.wear(face, isDecided: going != rest)
    }

    private func leave(for next: StudioDrawer.Rest, velocity: Double, animated: Bool) {
        rest = next
        guard animated, rack.window != nil else { return arrive() }
        guard !UIAccessibility.isReduceMotionEnabled else {
            return UIView.transition(with: rack, duration: 0.2, options: [.transitionCrossDissolve]) {
                self.arrive()
            }
        }
        spring = StudioSpring(from: pulled, to: rack.drawer.height(at: next), velocity: velocity)
        run()
    }

    /// The tiles stand where they were going, and scroll again from there.
    private func arrive() {
        halt()
        let blend = rack.layout.blend
        rack.layout.blend = nil
        pulled = rack.drawer.height(at: rest)
        let isRow = rest == .row
        settle(at: isRow ? CGPoint(x: blend?.from.offset ?? 0, y: 0) : CGPoint(x: 0, y: blend?.to.offset ?? 0))
        rack.rested()
    }

    private func settle(at offset: CGPoint) {
        UIView.performWithoutAnimation {
            rack.grid.isScrollEnabled = true
            rack.layout.invalidateLayout()
            rack.stand(at: CGFloat(rack.drawer.height(at: rest)))
            rack.grid.contentOffset = offset
            rack.grid.layoutIfNeeded()
        }
    }
}

/// Larger and smaller.
extension StudioRackMover {
    @objc private func pinched(_ gesture: UIPinchGestureRecognizer) {
        switch gesture.state {
        case .began: takeHold(at: gesture.location(in: rack.grid))
        case .changed: size(by: gesture.scale)
        case .ended: leaveSize(speed: gesture.velocity)
        case .cancelled, .failed: leaveSize(speed: 0)
        default: break
        }
    }

    private func takeHold(at point: CGPoint) {
        let grid = rack.grid
        let columns = rack.columns(in: grid.bounds.width)
        let tiles = rack.gallery(of: columns, width: grid.bounds.width)
        let place = grid.contentOffset
        grid.setContentOffset(place, animated: false)
        grid.isScrollEnabled = false
        let pitch = tiles.side + tiles.gap
        let line = max(0, Int((Double(point.y) - tiles.top) / pitch)) * columns
        let column = min(max(0, Int((Double(point.x) - tiles.margin) / pitch)), columns - 1)
        let held = min(line + column, max(count - 1, 0))
        let tile = tiles.tile(held)
        zoom = Zoom(columns: columns, next: columns, held: held, spot: tile.y + tile.side / 2 - Double(place.y))
        let room = Double(rack.galleryRoom)
        let pose = StudioTileBlend.Pose(
            tiles, offset: tiles.clamped(Double(place.y), room: room, count: count), room: room)
        rack.layout.blend = StudioTileBlend(from: pose, to: pose, progress: 0)
        rack.layout.invalidateLayout()
    }

    private func size(by scale: CGFloat) {
        guard var zoom, var blend = rack.layout.blend else { return }
        defer { rack.layout.invalidateLayout() }
        guard let (next, progress) = StudioDensity.pinch(Double(scale / zoom.base), from: zoom.columns) else {
            rack.layout.blend?.progress = 0
            return
        }
        if next != zoom.next {
            zoom.next = next
            let tiles = rack.gallery(of: next, width: rack.grid.bounds.width)
            let offset = tiles.offset(holding: zoom.held, at: zoom.spot, room: blend.from.room, count: count)
            blend.to = .init(tiles, offset: offset, room: blend.from.room)
        }
        blend.progress = progress
        if progress >= 1 {
            Theme.Haptics.notch()
            zoom.columns = next
            zoom.base = scale
            blend = StudioTileBlend(from: blend.to, to: blend.to, progress: 0)
        }
        self.zoom = zoom
        rack.layout.blend = blend
    }

    /// Goes on to the next size when it is nearer than the last one, or the fingers were on their way there.
    private func leaveSize(speed: CGFloat) {
        guard var zoom, let progress = rack.layout.blend?.progress else { return }
        let isGoing = (zoom.next < zoom.columns) == (speed > 0)
        let goes = zoom.next != zoom.columns && (abs(speed) > 0.9 ? isGoing : progress > 0.4)
        if goes { zoom.columns = zoom.next }
        self.zoom = zoom
        guard rack.window != nil, !UIAccessibility.isReduceMotionEnabled, progress > 0 else { return arriveAtSize() }
        spring = StudioSpring(from: progress, to: goes ? 1 : 0, response: 0.28, damping: 0.95)
        run()
    }

    private func arriveAtSize() {
        halt()
        guard let zoom else { return }
        self.zoom = nil
        let blend = rack.layout.blend
        rack.layout.blend = nil
        rack.keep(columns: zoom.columns)
        let isNext = blend.map { $0.to.tiles.form == .columns(zoom.columns) } ?? false
        settle(at: CGPoint(x: 0, y: (isNext ? blend?.to.offset : blend?.from.offset) ?? 0))
    }
}

/// The frames nobody's finger draws.
extension StudioRackMover {
    private func run() {
        guard link == nil else { return }
        let link = CADisplayLink(target: self, selector: #selector(frame(_:)))
        link.preferredFrameRateRange = MidgarFrameRate.motion.range()
        link.add(to: .main, forMode: .common)
        lastFrame = 0
        self.link = link
    }

    private func halt() {
        link?.invalidate()
        link = nil
        spring = nil
    }

    /// Draws the moment this frame will be seen at. A long stall is a pause and never a jump.
    @objc private func frame(_ link: CADisplayLink) {
        guard var spring else { return halt() }
        let since = lastFrame > 0 ? link.targetTimestamp - lastFrame : link.targetTimestamp - link.timestamp
        lastFrame = link.targetTimestamp
        spring.advance(by: min(max(since, 0), 1.0 / 20))
        self.spring = spring
        guard zoom == nil else {
            if spring.isSettled(within: 0.003) { return arriveAtSize() }
            rack.layout.blend?.progress = min(max(spring.value, 0), 1)
            return rack.layout.invalidateLayout()
        }
        pulled = spring.value
        if let strength = landing, abs(spring.value - spring.target) < 6 {
            landing = nil
            Theme.Haptics.land(strength: strength)
        }
        if spring.isSettled(within: 0.4) { arrive() } else { show() }
    }
}

extension StudioRackMover: UIGestureRecognizerDelegate {
    /// The drawer takes what goes up and down and leaves the row what goes sideways. The open gallery
    /// scrolls until it is at its top, and from there a pull down is the drawer's; its heading is always.
    func gestureRecognizerShouldBegin(_ gesture: UIGestureRecognizer) -> Bool {
        guard rack.canPull, zoom == nil else { return false }
        if gesture === pinch { return rest == .gallery && !isMoving && count > 1 }
        guard gesture === pan else { return true }
        let velocity = pan.velocity(in: rack)
        let way = velocity == .zero ? pan.translation(in: rack) : velocity
        guard abs(way.y) > abs(way.x) else { return false }
        if spring != nil { return true }
        if rest == .row { return way.y < 0 }
        guard way.y > 0 else { return false }
        return pan.location(in: pan.view).y < rack.galleryHead || rack.grid.contentOffset.y <= 0
    }
}

#if DEBUG
    /// A hand for a run without one, which draws a frame of the drawer the way a finger's does.
    extension StudioRackMover {
        /// Takes hold of the drawer where it is.
        func stageHold() {
            setOut()
            halt()
            pull = StudioDrawerPull(rack.drawer, resting: rest, height: pulled)
            pullStart = pulled
        }

        /// Has it `distance` further out than it was taken at.
        func stagePull(by distance: Double) {
            pulled = pullStart + distance
            if pull?.move(to: pulled) == true { decided() }
            show()
            rack.grid.layoutIfNeeded()
        }

        func stageRelease(velocity: Double = 0) {
            guard let pull else { return }
            self.pull = nil
            leave(for: pull.released(velocity: velocity), velocity: velocity, animated: true)
        }

        func stagePinch(_ scale: CGFloat) {
            if zoom == nil { takeHold(at: CGPoint(x: rack.grid.bounds.midX, y: rack.grid.bounds.midY)) }
            size(by: scale)
            rack.grid.layoutIfNeeded()
        }

        func stagePinchEnd() { leaveSize(speed: 0) }
    }
#endif
