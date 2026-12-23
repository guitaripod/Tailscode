import GameController
import MidgarCore
import TailscodeCore
import UIKit

/// Drives the app with a controller: it looks at what is on screen, keeps the ring on one thing of it, and
/// has everything a hand does on the pad done the way a finger would do it.
///
/// Nothing of it runs until a button is pressed, and the first touch or key puts it all away again.
@MainActor
final class PadDriver: NSObject {
    static let shared = PadDriver()

    let hub = PadHub.shared
    let ring = PadRingView()
    let hints = PadHintBar()
    var flight = PadFlight<PadName>(pilot: PadPilot())
    var sight = PadSight()
    var moment = PadScene(.list)
    private(set) weak var window: UIWindow?
    private(set) var isShown = false

    private var ear: PadHub.Listening?
    private var mark: UInt64 = 0
    private var link: CADisplayLink?
    private var frameAt: TimeInterval = 0
    private var lookedAt: TimeInterval = 0
    private var restedFrames = 0
    private var glides: [ObjectIdentifier: Glide] = [:]
    private var pan = PadScroll()
    private weak var panned: UIScrollView?
    /// What is to be done once the page has come to rest.
    private var afterwards: (() -> Void)?
    private var pressedAt: TimeInterval = 0

    private struct Place {
        weak var screen: UIViewController?
        var name: PadName
    }

    private struct Glide {
        weak var view: UIScrollView?
        var target: CGPoint
    }

    private var places: [ObjectIdentifier: Place] = [:]
    private weak var screen: UIViewController?
    private var screens: [ObjectIdentifier] = []
    private weak var cover: UIView?
    /// The box that had the keyboard when the screen was last looked at.
    private weak var written: UIView?
    /// The screens that have been given room for the hints at their foot, and how much.
    private let room = PadRoom()

    /// How far short of its end a page counts as there.
    private static let near: CGFloat = 0.6
    /// How often the screen is looked at while nothing is pressed.
    private static let looks: TimeInterval = 0.1

    /// What the ring is on.
    var standing: PadThing? { sight.thing(flight.name) }

    /// Begins to listen. Called once the app may read what it saved.
    func start() {
        guard ear == nil else { return }
        flight.pilot.map = PadMapFile.load()
        mark = hub.now
        ear = hub.listen { _ in
            DispatchQueue.main.async { PadDriver.shared.hear() }
        }
        PadSource.shared.start(PadPreferences.current)
        let center = NotificationCenter.default
        center.addObserver(self, selector: #selector(cameForward), name: UIApplication.didBecomeActiveNotification, object: nil)
        center.addObserver(self, selector: #selector(wentBack), name: UIApplication.willResignActiveNotification, object: nil)
        keepFromSystem()
        #if DEBUG
            PadRig.runIfAsked { PadDriver.shared.report }
        #endif
    }

    /// Takes over what the person has changed in Settings.
    func adopt() {
        flight.pilot.map = PadMapFile.load()
        hub.adopt(PadPreferences.current)
        keepFromSystem()
        if !PadPreferences.current.isOn { hide() }
    }

    /// A finger, a key or a pointer was used, so nothing about the pad shows until a button is.
    func putDown() {
        guard isShown || hub.isInHand else { return }
        hub.putDown()
        hide()
    }

    @objc private func cameForward() {
        PadSource.shared.setAway(false)
        keepFromSystem()
    }

    /// Has the system leave a pad's buttons to the app, so nothing is pressed or scrolled a second time by its
    /// own way of moving about. While controllers are switched off it has them back.
    private func keepFromSystem() {
        let isOn = PadPreferences.current.isOn
        for window in UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene }).flatMap(\.windows) {
            let own = window.interactions.first { $0 is GCEventInteraction }
            if isOn, own == nil {
                let keeps = GCEventInteraction()
                keeps.handledEventTypes = .gamepad
                window.addInteraction(keeps)
            } else if !isOn, let own {
                window.removeInteraction(own)
            }
        }
    }

    @objc private func wentBack() {
        PadSource.shared.setAway(true)
        hide()
    }

    private func hear() {
        let events = hub.untaken(since: &mark)
        guard hub.isInHand, let front = Self.frontWindow() else {
            if isShown { hide() }
            return
        }
        for event in events {
            switch event.kind {
            case .arrived, .left: continue
            default: break
            }
            take(front)
            if event.kind != .pushed {
                pressedAt = PadClock.now
                look()
                if isChanging, case .moved = event.kind { continue }
                if case .moved(let way, _) = event.kind, hosts.first?.padSteer(way) == true { continue }
                carryOut(flight.take(event, sight.look, moment))
                if isShown { describe() }
            }
        }
        if isShown, !events.isEmpty { wake() }
    }

    /// Comes up in this window, over everything in it.
    private func take(_ front: UIWindow) {
        if window !== front {
            hide()
            window = front
            for view in [ring, hints] as [UIView] { front.addSubview(view) }
        }
        ring.frame = front.bounds
        guard !isShown else { return }
        isShown = true
        frameAt = 0
        look()
        ring.show(flight.name != nil)
    }

    func hide() {
        guard isShown else { return }
        isShown = false
        carryOut(flight.leave())
        remember()
        glides = [:]
        pan.stop()
        afterwards = nil
        written = nil
        ring.show(false)
        hints.show(false)
        room.giveBack()
        link?.invalidate()
        link = nil
    }

    private static func frontWindow() -> UIWindow? {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.filter { $0.activationState == .foregroundActive }
        let windows = scenes.flatMap(\.windows).filter { $0 is TouchReportingWindow && !$0.isHidden }
        return windows.first(where: \.isKeyWindow) ?? windows.first
    }

    private func wake() {
        restedFrames = 0
        guard link == nil else {
            link?.preferredFrameRateRange = Self.busy
            return
        }
        let link = CADisplayLink(target: self, selector: #selector(frame(_:)))
        link.preferredFrameRateRange = Self.busy
        link.add(to: .main, forMode: .common)
        self.link = link
    }

    private static let busy = CAFrameRateRange(minimum: 60, maximum: 120, preferred: 120)
    private static let quiet = CAFrameRateRange(minimum: 8, maximum: 15, preferred: 10)

    /// What was pressed is heard before the time is told, so that a button let go while the app was busy never
    /// counts as one that was held.
    @objc private func frame(_ link: CADisplayLink) {
        hear()
        guard isShown else { return }
        let now = PadClock.now
        let seconds = frameAt == 0 ? link.duration : min(0.05, link.timestamp - frameAt)
        frameAt = link.timestamp
        let isScrolled = scroll(over: seconds)
        let isGliding = glide(over: seconds)
        carryOut(flight.tick(at: now, sight.look))
        if !isGliding, let next = afterwards {
            afterwards = nil
            look()
            next()
        } else if now - lookedAt >= Self.looks {
            look()
        }
        follow(isCarried: isScrolled || isGliding)
        ring.step(over: seconds)
        ring.fill(flight.pilot.grip?.share(at: now) ?? 0)
        let isBusy = isScrolled || isGliding || ring.isMoving || flight.pilot.grip != nil || afterwards != nil
        restedFrames = isBusy ? 0 : restedFrames + 1
        link.preferredFrameRateRange = restedFrames > 30 ? Self.quiet : Self.busy
    }

    /// Looks at the screen, sees to it that the ring stands on something of the page in front, and says what
    /// there is to do.
    func look() {
        guard let window, isShown else { return }
        lookedAt = PadClock.now
        sight = PadFinder.look(in: window, under: app?.padCover)
        settle()
        goWriting()
        if !isChanging { carryOut(flight.follow(sight.look, at: lookedAt)) }
        describe()
    }

    /// Where the ring stands when the page has changed under it: on what it stood on there before, or where
    /// that page begins.
    private func settle() {
        guard !isChanging else {
            ring.show(false)
            return
        }
        let isCovered = sight.cover != nil, wasCovered = cover != nil
        cover = sight.cover
        if isCovered, !wasCovered {
            _ = flight.leave()
            begin(on: nil)
            return
        }
        guard !isCovered else {
            if flight.name == nil { begin(on: nil) }
            return
        }
        let leaves = PadScreens.leaves(of: sight.front)
        let ids = leaves.map(ObjectIdentifier.init)
        defer { screens = ids }
        if wasCovered { _ = flight.leave() }
        if let name = flight.name, let thing = sight.thing(name), let at = PadScreens.leaf(of: thing.view, among: leaves) {
            screen = at
            places[ObjectIdentifier(at)] = Place(screen: at, name: name)
            return
        }
        if let screen, ids.contains(ObjectIdentifier(screen)), flight.name != nil { return }
        guard !sight.things.isEmpty else { return }
        let next = leaves.last { !screens.contains(ObjectIdentifier($0)) } ?? leaves.last
        screen = next
        _ = flight.leave()
        begin(on: next)
    }

    /// The ring goes to a box that has just been given the keyboard, whatever gave it.
    private func goWriting() {
        let box = sight.writing
        defer { written = box }
        guard let box, box !== written, !isChanging, let thing = sight.things.first(where: { $0.view.isDescendant(of: box) || box.isDescendant(of: $0.view) }) else { return }
        flight.stand(on: thing.name, sight.look)
        carryOut([.stand(thing.name, isMove: false)])
    }

    /// Puts the ring on something that has just come up and is what the person is most likely to want.
    func stand(on view: UIView) {
        guard isShown else { return }
        look()
        guard let thing = sight.things.first(where: { $0.view === view }) else { return }
        flight.stand(on: thing.name, sight.look)
        carryOut([.stand(thing.name, isMove: false)])
        describe()
        wake()
    }

    private func begin(on screen: UIViewController?) {
        guard let start = start(of: screen) else { return }
        flight.stand(on: start, sight.look)
        ring.jump()
        carryOut([.stand(start, isMove: false)])
    }

    /// Whether one screen is on its way to another, when nothing is where it is going to be.
    private var isChanging: Bool {
        guard let front = sight.front else { return false }
        if front.isBeingPresented || front.isBeingDismissed || front.presentedViewController?.isBeingDismissed == true { return true }
        return PadScreens.leaves(of: front).contains { $0.transitionCoordinator != nil }
    }

    private func remember() { places = places.filter { $0.value.screen != nil } }

    /// Where the ring begins on a page: where it was, on what an agent asks there, where the page says, or on the
    /// first thing of its largest part that scrolls.
    func start(of screen: UIViewController?) -> PadName? {
        if let screen, let place = places[ObjectIdentifier(screen)], place.screen != nil, sight.thing(place.name) != nil { return place.name }
        if let home = sight.look.home { return sight.look.names[home] }
        if let ask = sight.look.asks.first(where: { index in screen?.viewIfLoaded.map(sight.things[index].view.isDescendant(of:)) ?? true }) {
            return sight.look.names[ask]
        }
        if let chosen = chosen(of: screen) { return chosen }
        if let home = (screen as? any PadHost)?.padHome, let thing = sight.things.first(where: { $0.view.isDescendant(of: home) }) { return thing.name }
        let own = sight.things.indices.filter { index in screen?.viewIfLoaded.map(sight.things[index].view.isDescendant(of:)) ?? true }
        let page = sight.areas.indices.filter { area in own.contains { sight.look.spots[$0].area == area } }
            .max { sight.look.areas[$0].frame.width * sight.look.areas[$0].frame.height < sight.look.areas[$1].frame.width * sight.look.areas[$1].frame.height }
        let first = own.filter { page == nil || sight.look.spots[$0].area == page }.min {
            let one = sight.look.spots[$0].frame, other = sight.look.spots[$1].frame
            return (one.y, one.x) < (other.y, other.x)
        }
        return (first ?? own.first ?? sight.things.indices.first).map { sight.look.names[$0] }
    }

    /// The row that is chosen already, in a list that keeps one so.
    private func chosen(of screen: UIViewController?) -> PadName? {
        sight.things.first { thing in
            guard case .cell(let list, let path) = thing.kind, screen?.viewIfLoaded.map(list.isDescendant(of:)) ?? true else { return false }
            return list.indexPathsForSelectedItems?.contains(path) == true
        }?.name
    }

    /// Keeps the ring on what it stands on while that moves.
    private func follow(isCarried: Bool) {
        guard let window, !isChanging, !hub.taken.isWhole, let thing = sight.thing(flight.name), thing.view.window === window else {
            if flight.name == nil || hub.taken.isWhole { ring.show(false) }
            return
        }
        let frame = thing.frame(in: window)
        if isCarried, let last = ringed, last.name == thing.name {
            ring.carry(by: CGPoint(x: frame.minX - last.frame.minX, y: frame.minY - last.frame.minY))
        }
        ringed = (thing.name, frame)
        let outline = thing.part == nil ? thing.view.padOutline : (frame: thing.view.bounds, radius: 10)
        let drawn = thing.part == nil ? thing.view.convert(outline.frame, to: window) : frame
        ring.aim(at: clipped(drawn, thing), radius: outline.radius, jumps: false)
        ring.show(true)
    }

    private var ringed: (name: PadName, frame: CGRect)?

    /// What of it is in sight, so a ring round something as long as a page is seen at all.
    private func clipped(_ frame: CGRect, _ thing: PadThing) -> CGRect {
        guard let index = sight.look.names.firstIndex(of: thing.name), let area = sight.look.spots[index].area,
            sight.look.areas.indices.contains(area)
        else { return frame }
        let shown = frame.intersection(sight.look.areas[area].frame.cgRect)
        return shown.isNull || shown.height < 8 ? frame : shown
    }

    /// Scrolls a page there, and does something more once it is.
    func glide(_ view: UIScrollView, to target: CGPoint, then next: (() -> Void)? = nil) {
        let limits = view.padLimits
        let target = CGPoint(x: min(max(target.x, limits.low.x), limits.high.x), y: min(max(target.y, limits.low.y), limits.high.y))
        host(over: view)?.padWillScroll(view, up: target.y < view.contentOffset.y)
        glides[ObjectIdentifier(view)] = Glide(view: view, target: target)
        afterwards = next ?? afterwards
        wake()
    }

    func gliding(_ view: UIScrollView) -> CGPoint { glides[ObjectIdentifier(view)]?.target ?? view.contentOffset }

    private func glide(over seconds: Double) -> Bool {
        for (id, glide) in glides {
            guard let view = glide.view, !view.isTracking else {
                glides[id] = nil
                continue
            }
            let share = UIAccessibility.isReduceMotionEnabled ? 1 : 1 - exp(-20 * seconds)
            let from = view.contentOffset
            let away = CGPoint(x: glide.target.x - from.x, y: glide.target.y - from.y)
            let isThere = abs(away.x) < Self.near && abs(away.y) < Self.near
            view.contentOffset = isThere ? glide.target : CGPoint(x: from.x + away.x * share, y: from.y + away.y * share)
            if isThere { glides[id] = nil }
        }
        return !glides.isEmpty
    }

    /// The right stick as a hand on the page.
    private func scroll(over seconds: Double) -> Bool {
        let stick = hub.taken.sticks.contains(.right) ? .rest : hub.latest.right
        if stick.isResting, !pan.isMoving {
            panned = nil
            return false
        }
        if panned == nil { panned = sight.page(of: flight.name, along: abs(stick.y) >= abs(stick.x)) }
        let way = pan.step(stick, over: seconds)
        guard let view = panned, !view.isTracking else { return false }
        glides[ObjectIdentifier(view)] = nil
        let limits = view.padLimits, from = view.contentOffset
        let to = CGPoint(
            x: view.padRuns(false) ? min(max(from.x + way.x, limits.low.x), limits.high.x) : from.x,
            y: view.padRuns(true) ? min(max(from.y + way.y, limits.low.y), limits.high.y) : from.y)
        guard to != from else { return false }
        host(over: view)?.padWillScroll(view, up: to.y < from.y)
        view.contentOffset = to
        return true
    }

    func host(over view: UIView) -> (any PadHost)? {
        var next: UIResponder? = view
        while let here = next {
            if let host = here as? any PadHost { return host }
            next = here.next
        }
        return nil
    }

    /// Says what the buttons do here.
    private func describe() {
        moment = scene()
        let taken = hub.taken.buttons
        let kind = hub.pad?.kind ?? .generic
        guard let window else { return }
        hints.say(PadHint.line(for: moment, map: flight.pilot.map, taken: taken), on: kind, width: window.bounds.width - 24)
        let isStage = moment.context == .colosseum || moment.context == .raid
        let isAsked = !isStage || PadClock.now - pressedAt < 6
        let under = window.safeAreaInsets.bottom > 0 ? PadHintBar.indicator : PadHintBar.air
        if !isStage { room.make(PadHintBar.height + PadHintBar.air + under, in: window, front: sight.front) }
        let foot = keyboard(in: window).flatMap { _ in floor(in: window) } ?? window.bounds.maxY - under
        let place = CGPoint(x: window.bounds.midX, y: foot - PadHintBar.height / 2)
        if hints.center != place { hints.center = place }
        hints.show(isAsked)
    }

    /// How high the keyboard stands, when it stands over the foot of the window.
    private func keyboard(in window: UIWindow) -> CGFloat? {
        guard sight.writing != nil else { return nil }
        let top = window.keyboardLayoutGuide.layoutFrame.minY
        return top < window.bounds.maxY - 120 ? top : nil
    }

    /// Where the hints stand while there is a keyboard: over whatever the page has standing on it.
    private func floor(in window: UIWindow) -> CGFloat {
        let screens = PadScreens.leaves(of: sight.front).compactMap { $0 as? any PadHost }
        let tops = screens.compactMap(\.padFloor).filter { $0.window === window && !$0.isHidden && $0.alpha > 0.1 }.map { $0.convert($0.bounds, to: window).minY }
        let keys = window.keyboardLayoutGuide.layoutFrame.minY
        return min(tops.min() ?? keys, keys) - PadHintBar.air
    }
}

/// Room at the foot of the screens for the line of hints, so that it stands under the page and not on it. What
/// the system keeps free there is used first, and what was taken is given back once the pad is put down.
@MainActor
final class PadRoom {
    private struct Given {
        weak var screen: UIViewController?
        var height: CGFloat
    }

    private var given: [ObjectIdentifier: Given] = [:]

    func make(_ height: CGFloat, in window: UIWindow, front: UIViewController?) {
        let extra = max(0, height - window.safeAreaInsets.bottom)
        for screen in [window.rootViewController, front].compactMap({ $0 }) where screen.modalPresentationStyle != .popover {
            let had = given[ObjectIdentifier(screen)]?.height ?? 0
            guard had != extra, !(screen is UIAlertController), !(screen is PadMenuViewController) else { continue }
            screen.additionalSafeAreaInsets.bottom += extra - had
            given[ObjectIdentifier(screen)] = Given(screen: screen, height: extra)
        }
    }

    func giveBack() {
        for each in given.values { each.screen?.additionalSafeAreaInsets.bottom -= each.height }
        given = [:]
    }
}
