import AppKit
import TailscodeCore

/// Drives the app with a controller: it looks at what is on the window in front, keeps the ring on one thing
/// of it, and has everything a hand does on the pad done the way a pointer or a key would do it.
///
/// Nothing of it runs until a button is pressed, and the first click or key puts it all away again.
@MainActor
final class PadDriver: NSObject {
    static let shared = PadDriver()

    let hub = PadHub.shared
    var flight = PadFlight<PadName>(pilot: PadPilot())
    private(set) var sight = PadSight()
    private(set) var moment = PadScene(.list)
    weak var desk: MainWindowController?
    private(set) var isShown = false
    /// Whether a menu of the system's own is open, which only keys can move about in.
    private(set) var isInMenu = false

    /// The window the ring is in, and the one that carries the hints under it.
    private(set) weak var window: NSWindow?
    private weak var ground: NSWindow?
    private var ear: PadHub.Listening?
    private var mark: UInt64 = 0
    private var link: CADisplayLink?
    private var frameAt: TimeInterval = 0
    private var lookedAt: TimeInterval = 0
    private var pressedAt: TimeInterval = 0
    private var restedFrames = 0
    private var glides: [ObjectIdentifier: Glide] = [:]
    private var pan = PadScroll()
    private weak var panned: NSScrollView?
    /// What is to be done once the page has come to rest.
    private var afterwards: (() -> Void)?
    private var ringed: (name: PadName, frame: SplitRect)?
    private var page: PadPage?
    /// The box that had the keyboard when the window was last looked at.
    private weak var written: NSView?
    private var places: [PadPage: PadName] = [:]
    private let room = PadFoot()
    private var hands: Any?
    private var strayed: CGFloat = 0
    private var strayedAt: TimeInterval = 0

    private struct Glide {
        weak var view: NSScrollView?
        var target: NSPoint
    }

    /// What tells one page from another, so that each remembers where the ring was on it.
    struct PadPage: Hashable {
        let window: ObjectIdentifier
        let part: String
        /// Whether it is one of the pages of Settings, which has the list of them beside each.
        var isInSettings: Bool { part.hasPrefix("settings") }
    }

    /// How far short of its end a page counts as there.
    private static let near: CGFloat = 0.6
    /// How often the window is looked at while nothing is pressed.
    private static let looks: TimeInterval = 0.11
    /// How far a pointer has to go before it counts as taken up again, which a knock on the desk does not.
    private static let stray: CGFloat = 14

    var overlay: PadOverlay? { window.flatMap(PadOverlay.over) }
    private var hints: PadHintBar? { ground.flatMap(PadOverlay.over)?.hints }

    /// What the ring is on.
    var standing: PadThing? { sight.thing(flight.name) }

    func start(for desk: MainWindowController) {
        self.desk = desk
        guard ear == nil else { return }
        flight.pilot.map = PadMapFile.load()
        mark = hub.now
        ear = hub.listen { _ in DispatchQueue.main.async { PadDriver.shared.hear() } }
        PadSource.shared.start(PadPreferences.current)
        let center = NotificationCenter.default
        center.addObserver(self, selector: #selector(cameForward), name: NSApplication.didBecomeActiveNotification, object: nil)
        center.addObserver(self, selector: #selector(wentBack), name: NSApplication.didResignActiveNotification, object: nil)
        center.addObserver(self, selector: #selector(menuOpened), name: NSMenu.didBeginTrackingNotification, object: nil)
        center.addObserver(self, selector: #selector(menuClosed), name: NSMenu.didEndTrackingNotification, object: nil)
        let used: NSEvent.EventTypeMask = [
            .leftMouseDown, .rightMouseDown, .otherMouseDown, .scrollWheel, .keyDown, .mouseMoved, .leftMouseDragged,
        ]
        hands = NSEvent.addLocalMonitorForEvents(matching: used) { [weak self] event in
            self?.used(by: event)
            return event
        }
        #if DEBUG
            PadRig.runIfAsked { PadDriver.shared.report }
        #endif
    }

    /// Takes over what the person has changed in Settings.
    func adopt() {
        flight.pilot.map = PadMapFile.load()
        hub.adopt(PadPreferences.current)
        if !PadPreferences.current.isOn { hide() }
    }

    /// A pointer or a key was used, so nothing about the pad shows until a button is.
    func putDown() {
        guard isShown || hub.isInHand else { return }
        hub.putDown()
        hide()
    }

    private func used(by event: NSEvent) {
        guard isShown || hub.isInHand, !PadPresser.isOwn(event) else { return }
        guard event.type == .mouseMoved else { return putDown() }
        if event.timestamp - strayedAt > 0.4 { strayed = 0 }
        strayedAt = event.timestamp
        strayed += abs(event.deltaX) + abs(event.deltaY)
        if strayed > Self.stray { putDown() }
    }

    @objc private func cameForward() { PadSource.shared.setAway(false) }

    @objc private func wentBack() {
        PadSource.shared.setAway(true)
        hide()
    }

    @objc private func menuOpened(_ note: Notification) {
        isInMenu = true
        overlay?.ring.show(false)
        if isShown { describe() }
    }

    @objc private func menuClosed(_ note: Notification) {
        isInMenu = false
        PadPresser.forgetKeys()
        if isShown { wake() }
    }

    private func hear() {
        let events = hub.untaken(since: &mark)
        guard hub.isInHand, let front = Self.front() else {
            if isShown { hide() }
            return
        }
        for event in events {
            switch event.kind {
            case .arrived, .left: continue
            default: break
            }
            take(front)
            guard event.kind != .pushed else { continue }
            pressedAt = PadClock.now
            if ground.flatMap(PadOverlay.over)?.isHelping == true {
                if case .pressed = event.kind { explain(nil) }
                continue
            }
            if isInMenu {
                answerMenu(event)
                continue
            }
            look()
            if case .moved(let way, _) = event.kind, desk?.padSteer(way, at: standing, in: place) == true { continue }
            carryOut(flight.take(event, sight.look, moment))
            if isShown { describe() }
        }
        if isShown, !events.isEmpty { wake() }
    }

    /// Comes up in this window, over everything in it.
    private func take(_ front: NSWindow) {
        if window !== front {
            leaveWindow()
            window = front
            let base = Self.base(of: front)
            if base !== ground {
                hints?.show(false)
                ground = base
            }
        }
        guard !isShown else { return }
        isShown = true
        frameAt = 0
        page = nil
        if let box = front.padWriting, !box.padHasWords { front.makeFirstResponder(nil) }
        look()
    }

    private func leaveWindow() {
        guard let window else { return }
        carryOut(flight.leave())
        PadOverlay.over(window)?.ring.show(false)
        glides = [:]
        page = nil
        written = nil
        self.window = nil
    }

    func hide() {
        guard isShown else { return }
        isShown = false
        explain(nil)
        leaveWindow()
        hints?.show(false)
        room.giveBack()
        pan.stop()
        panned = nil
        afterwards = nil
        link?.invalidate()
        link = nil
    }

    /// The window a person would say is in front: the one with the keyboard, or whatever has come up out of it.
    static func front() -> NSWindow? {
        guard isWatched || NSApp.isActive else { return nil }
        guard var front = NSApp.keyWindow ?? NSApp.mainWindow ?? (isWatched ? foremost : nil) else { return nil }
        while let sheet = front.attachedSheet { front = sheet }
        while let over = front.childWindows?.last(where: { isPopover($0) && $0.isVisible && $0.alphaValue > 0.1 }) { front = over }
        return front.isVisible ? front : nil
    }

    /// Whether a scripted pad plays, which does so without the app in front.
    private static let isWatched: Bool = {
        #if DEBUG
            return ProcessInfo.processInfo.environment["TAILSCODE_PAD"] != nil
        #else
            return false
        #endif
    }()

    /// The window over the others in an app that is not in front, where none has the keyboard.
    private static var foremost: NSWindow? {
        NSApp.orderedWindows.first { $0.isVisible && $0.styleMask.contains(.titled) && $0.sheetParent == nil } ?? shared.desk?.window
    }

    static func isPopover(_ window: NSWindow) -> Bool { String(describing: type(of: window)).contains("Popover") }

    /// The window everything over it came out of.
    private static func base(of window: NSWindow) -> NSWindow {
        var base = window
        while let under = base.sheetParent ?? (isPopover(base) ? base.parent : nil) { base = under }
        return base
    }

    func wake() {
        restedFrames = 0
        guard let root = window.flatMap(PadFinder.root) else { return }
        guard link == nil else {
            link?.preferredFrameRateRange = Self.busy
            return
        }
        let link = root.displayLink(target: self, selector: #selector(frame(_:)))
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
        if let front = Self.front(), front !== window { take(front) }
        guard !isInMenu else { return }
        let now = PadClock.now
        let seconds = frameAt == 0 ? link.duration : min(0.05, max(0, link.timestamp - frameAt))
        frameAt = link.timestamp
        let isScrolled = scroll(over: seconds), isGliding = glide(over: seconds)
        carryOut(flight.tick(at: now, sight.look))
        if !isGliding, let next = afterwards {
            afterwards = nil
            look()
            next()
        } else if now - lookedAt >= Self.looks {
            look()
        }
        follow(isCarried: isScrolled || isGliding)
        overlay?.ring.step(over: seconds)
        overlay?.ring.fill(flight.pilot.grip?.share(at: now) ?? 0)
        let isBusy = isScrolled || isGliding || overlay?.ring.isMoving == true || flight.pilot.grip != nil || afterwards != nil
        restedFrames = isBusy ? 0 : restedFrames + 1
        link.preferredFrameRateRange = restedFrames > 30 ? Self.quiet : Self.busy
    }

    /// Looks at the window, sees to it that the ring stands on something of the page in front, and says what
    /// there is to do.
    func look() {
        guard let window, isShown else { return }
        lookedAt = PadClock.now
        sight = PadFinder.look(at: window, within: desk?.padSheet(in: window), home: desk?.padHome(in: window))
        settle(in: window)
        goWriting(in: window)
        carryOut(flight.follow(sight.look, at: lookedAt))
        describe()
    }

    /// Where the ring stands when the page has changed under it: on what it stood on there before, or where
    /// that page begins.
    private func settle(in window: NSWindow) {
        let now = PadPage(window: ObjectIdentifier(window), part: desk?.padPart(in: window) ?? "")
        defer {
            page = now
            if let here = flight.name { places[now] = here }
        }
        if places.count > 60 { places = [:] }
        guard page != now || flight.name == nil, !sight.things.isEmpty else { return }
        if page != nil { carryOut(flight.leave()) }
        guard flight.name == nil, let start = start(on: now) else { return }
        flight.stand(on: start, sight.look)
        overlay?.ring.jump()
        carryOut([.stand(start, isMove: false)])
    }

    /// The ring goes to a box that has just been given the keyboard, whatever gave it.
    private func goWriting(in window: NSWindow) {
        let box = window.padWriting
        defer { written = box }
        guard let box, box !== written, let thing = sight.things.first(where: { $0.view.isDescendant(of: box) || box.isDescendant(of: $0.view) }) else { return }
        flight.stand(on: thing.name, sight.look)
        carryOut([.stand(thing.name, isMove: false)])
    }

    /// Where the ring begins on a page: where it was, unless that was in the list of the pages of Settings, which
    /// has moved on since, where the page says, on what is chosen, or on the first thing of its largest part that
    /// scrolls.
    private func start(on page: PadPage) -> PadName? {
        let chosen = sight.things.first {
            guard case .row(let table, let row) = $0.kind else { return false }
            return table.selectedRow == row
        }
        if let was = places[page], sight.thing(was) != nil, !page.isInSettings || was.owner != chosen?.name.owner { return was }
        if let home = sight.look.home { return sight.look.names[home] }
        let page = sight.things.indices.filter { !PadFinder.isInToolbar(sight.things[$0].view) }
        return chosen?.name ?? first(of: page.isEmpty ? Array(sight.things.indices) : page)
    }

    /// The first of some things on the largest part of the window that scrolls, or of all of them.
    func first(of own: [Int]) -> PadName? {
        func size(_ area: Int) -> Double { sight.look.areas[area].frame.width * sight.look.areas[area].frame.height }
        let page = Set(own.compactMap { sight.look.spots[$0].area }).max { size($0) < size($1) }
        let first = own.filter { page == nil || sight.look.spots[$0].area == page }.min {
            let one = sight.look.spots[$0].frame, other = sight.look.spots[$1].frame
            return (one.y, one.x) < (other.y, other.x)
        }
        return (first ?? own.first).map { sight.look.names[$0] }
    }

    /// Puts the ring on something that has just come up and is what the person is most likely to want.
    func stand(on view: NSView) {
        guard isShown else { return }
        look()
        guard let thing = sight.things.first(where: { $0.view === view }) else { return }
        flight.stand(on: thing.name, sight.look)
        carryOut([.stand(thing.name, isMove: false)])
        describe()
        wake()
    }

    /// Keeps the ring on what it stands on while that moves.
    private func follow(isCarried: Bool) {
        guard let window, let ring = overlay?.ring else { return }
        guard !hub.taken.isWhole, let index = sight.index(flight.name), sight.things[index].view.window === window else {
            if flight.name == nil || hub.taken.isWhole { ring.show(false) }
            return
        }
        let thing = sight.things[index], frame = thing.frame(in: window)
        if isCarried, let ringed, ringed.name == thing.name { ring.carry(by: (frame.x - ringed.frame.x, frame.y - ringed.frame.y)) }
        ringed = (thing.name, frame)
        ring.aim(at: shown(index, frame), radius: thing.radius)
        ring.show(true)
    }

    /// What of it is in sight, so a ring round something as long as a page is seen at all.
    private func shown(_ index: Int, _ frame: SplitRect) -> SplitRect {
        guard let area = sight.look.spots[index].area, sight.look.areas.indices.contains(area) else { return frame }
        let page = sight.look.areas[area].frame
        let x = max(frame.x, page.x), y = max(frame.y, page.y)
        let seen = SplitRect(x: x, y: y, width: min(frame.maxX, page.maxX) - x, height: min(frame.maxY, page.maxY) - y)
        return seen.width < 8 || seen.height < 8 ? frame : seen
    }

    /// Scrolls a page there, and does something more once it is.
    func glide(_ view: NSScrollView, to target: NSPoint, then next: (() -> Void)? = nil) {
        glides[ObjectIdentifier(view)] = Glide(view: view, target: view.padKept(target))
        afterwards = next ?? afterwards
        wake()
    }

    func gliding(_ view: NSScrollView) -> NSPoint { glides[ObjectIdentifier(view)]?.target ?? view.padAt }

    private func glide(over seconds: Double) -> Bool {
        let share = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion ? 1 : 1 - exp(-20 * seconds)
        for (id, glide) in glides {
            guard let view = glide.view else {
                glides[id] = nil
                continue
            }
            let from = view.padAt, target = view.padKept(glide.target)
            let away = NSPoint(x: target.x - from.x, y: target.y - from.y)
            let isThere = abs(away.x) < Self.near && abs(away.y) < Self.near
            view.padAt = isThere ? target : NSPoint(x: from.x + away.x * share, y: from.y + away.y * share)
            if isThere || view.padAt == from { glides[id] = nil }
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
        if panned == nil { panned = sight.page(of: flight.name, upAndDown: abs(stick.y) >= abs(stick.x)) }
        let way = pan.step(stick, over: seconds)
        guard let view = panned else { return false }
        glides[ObjectIdentifier(view)] = nil
        let from = view.padAt
        let to = view.padKept(NSPoint(x: view.padRuns(false) ? from.x + way.x : from.x, y: view.padRuns(true) ? from.y + way.y : from.y))
        guard to != from else { return pan.isMoving }
        view.padAt = to
        return true
    }

    /// Says what the buttons do here.
    func describe() {
        moment = scene()
        guard let ground, let bed = PadOverlay.over(ground) else { return }
        let isStage = moment.context == .colosseum || moment.context == .raid
        let place = desk?.padFoot(in: ground) ?? bed.bounds
        if isStage { room.giveBack() } else { room.make(PadHintBar.height + PadHintBar.air * 2, in: ground, for: desk, pages: sight.areas) }
        bed.hints.say(PadHint.line(for: moment, map: flight.pilot.map, taken: hub.taken.buttons), on: hub.pad?.kind ?? .generic, width: place.width - 24)
        bed.placeHints(in: place)
        bed.hints.show(!isStage || PadClock.now - pressedAt < 6)
    }

    func explain(_ rows: [(title: String, presses: [PadPress])]?) {
        guard let ground else { return }
        PadOverlay.over(ground)?.explain(rows, on: hub.pad?.kind ?? .generic)
    }

    /// Puts the ring on something the app itself has gone to, such as the box a button opened for writing.
    func stand(in view: NSView) {
        look()
        guard let index = sight.things.firstIndex(where: { $0.view.isDescendant(of: view) }) else { return }
        flight.stand(on: sight.look.names[index], sight.look)
        carryOut([.stand(sight.look.names[index], isMove: false)])
        describe()
    }

    /// Where the person is, as the main window tells its own parts apart.
    var place: PadPlace { desk?.padPlace(of: standing, in: window) ?? .elsewhere }
}

/// Room at the foot of what the hints stand on, so that they stand under the page and not on it, given back once
/// the pad is put down.
@MainActor
final class PadFoot {
    private struct Given {
        weak var view: NSScrollView?
        let wasAutomatic: Bool
        let height: CGFloat
    }

    private var given: [ObjectIdentifier: Given] = [:]
    private weak var desk: MainWindowController?

    func make(_ height: CGFloat, in ground: NSWindow, for desk: MainWindowController?, pages: [NSScrollView]) {
        if ground === desk?.window {
            self.desk = desk
            desk?.padGiveRoom(height)
            return
        }
        guard let root = PadFinder.root(of: ground) else { return }
        for page in pages where page.window === ground && given[ObjectIdentifier(page)] == nil && page.convert(page.bounds, to: root).minY < height {
            given[ObjectIdentifier(page)] = Given(view: page, wasAutomatic: page.automaticallyAdjustsContentInsets, height: height)
            let insets = page.contentInsets
            page.automaticallyAdjustsContentInsets = false
            page.contentInsets = NSEdgeInsets(top: insets.top, left: insets.left, bottom: insets.bottom + height, right: insets.right)
        }
    }

    func giveBack() {
        desk?.padGiveRoom(0)
        desk = nil
        for each in given.values {
            guard let page = each.view else { continue }
            page.contentInsets.bottom -= each.height
            page.automaticallyAdjustsContentInsets = each.wasAutomatic
        }
        given = [:]
    }
}
