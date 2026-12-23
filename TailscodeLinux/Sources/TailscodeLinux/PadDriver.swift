import CAdw
import CGtkShim
import Foundation
import TailscodeCore

/// Drives the app with a controller: it looks at what is on the window in front, keeps the ring on one thing
/// of it, and has everything a hand does on the pad done the way a pointer or a key would do it.
///
/// Nothing of it runs until a button is pressed, and the first key, click or finger puts it all away again.
/// All of it happens on the interface's own thread.
final class PadDriver: @unchecked Sendable {
    static let shared = PadDriver()

    let hub = PadHub.shared
    let paint = PadPaint()
    var flight = PadFlight<PadName>(pilot: PadPilot())
    private(set) var sight: PadSight?
    private(set) var moment = PadScene(.list)
    weak var desk: MainWindow?
    private(set) var isShown = false

    private var front: Gtk.WeakWidget?
    private var leftAt = -1.0
    /// How long after the ring's window has gone another one that comes up still has it.
    private static let follows = 1.5
    private var ear: PadHub.Listening?
    private var mark: UInt64 = 0
    private weak var clock: Clock?
    private var frameAt: TimeInterval = 0
    private var lookedAt: TimeInterval = 0
    private var pressedAt: TimeInterval = 0
    private var restedFrames = 0
    private var looks = 0
    private var glides: [UnsafeMutablePointer<GtkAdjustment>: Double] = [:]
    private var pan = PadScroll()
    private var panned: Gtk.WeakWidget?
    /// What is to be done once the page has come to rest.
    private var afterwards: (() -> Void)?
    private var ringed: (name: PadName, frame: SplitRect)?
    /// The page the ring is on, and where it stood on each of the others.
    private var page: PadPageName?
    /// The box that had the keyboard when the window was last looked at.
    private var written: UInt?
    private var places: [PadPageName: PadName] = [:]
    /// Where the ring was on the page it has come back to, for as long as that may still be under what is going.
    private var returning: (to: PadName, until: TimeInterval)?
    private static let returns: TimeInterval = 0.8
    private var roomed: Gtk.WeakWidget?

    /// How far short of its end a page counts as there.
    private static let near = 0.6
    /// How often the window is looked at while a pad is in hand.
    private static let looksEvery: UInt32 = 110

    private final class Clock {}

    /// The window the ring is in.
    var window: UnsafeMutablePointer<GtkWidget>? { front?.widget }
    /// What the ring is on.
    var standing: PadThing? { sight?.thing(flight.name) }

    /// Begins to listen, for this window and every other the app opens after it. Called before anything else
    /// takes over the drawing of a window.
    static func install() {
        tailscode_pad_install(
            TailscodePadHooks(
                paint: { native, snapshot in if let native, let snapshot { PadDriver.shared.draw(on: native, snapshot) } },
                hands: { PadDriver.shared.putDown() }, front: { PadDriver.shared.frontChanged() }))
    }

    func start(for desk: MainWindow) {
        self.desk = desk
        guard ear == nil else { return }
        flight.pilot.map = PadMapFile.load()
        mark = hub.now
        ear = hub.listen { _ in Gtk.onMain { PadDriver.shared.hear() } }
        PadSource.shared.start(Preferences.pad)
    }

    /// Takes over what the person has changed in Settings.
    func adopt() {
        flight.pilot.map = PadMapFile.load()
        PadSource.shared.start(Preferences.pad)
        if !Preferences.pad.isOn { hide() }
    }

    /// A finger, a key or a pointer was used, so nothing about the pad shows until a button is.
    func putDown() {
        guard isShown || hub.isInHand else { return }
        hub.putDown()
        hide()
    }

    /// A window that comes up over the one the ring was in, or gives the front back to it, has the ring at once.
    private func frontChanged() {
        let now = tailscode_pad_front()
        PadSource.shared.setAway(now == nil)
        guard now == nil || now != window else { return }
        if isShown { leftAt = PadClock.now }
        hide()
        guard let now, hub.isInHand, PadClock.now - leftAt < Self.follows else { return }
        take(now)
        wake()
    }

    /// Puts the ring on something that has just come up and is what the person is most likely to want.
    func stand(on widget: UnsafeMutablePointer<GtkWidget>) {
        guard isShown else { return }
        look()
        guard let sight, let thing = sight.things.first(where: { $0.widget == widget }) else { return }
        flight.stand(on: thing.name, sight.look)
        carryOut([.stand(thing.name, isMove: false)])
        describe()
        wake()
    }

    private func hear() {
        let events = hub.untaken(since: &mark)
        guard hub.isInHand, let now = tailscode_pad_front() else {
            if isShown { hide() }
            return
        }
        for event in events {
            switch event.kind {
            case .arrived, .left: continue
            default: break
            }
            take(now)
            guard event.kind != .pushed else { continue }
            returning = nil
            pressedAt = PadClock.now
            if paint.isHelping {
                if case .pressed = event.kind { explain(nil) }
                continue
            }
            look()
            if case .moved(let way, _) = event.kind, desk?.padSteer(way, at: standing, in: place) == true { continue }
            carryOut(flight.take(event, sight?.look ?? PadLook(), moment))
            describe()
        }
        if isShown, !events.isEmpty { wake() }
    }

    /// Comes up in this window, over everything in it.
    private func take(_ now: UnsafeMutablePointer<GtkWidget>) {
        if window != now {
            hide()
            paint.clear()
            front = Gtk.WeakWidget(now)
            page = nil
        }
        guard !isShown else { return }
        isShown = true
        frameAt = 0
        tailscode_pad_set_painting(1)
        makeRoom()
        if let box = tailscode_pad_writing(now), tailscode_pad_has_words(box) == 0 { gtk_window_set_focus(ptr(now), nil) }
        look()
        lookAgain()
    }

    func hide() {
        guard isShown else { return }
        isShown = false
        looks += 1
        carryOut(flight.leave())
        glides = [:]
        pan.stop()
        panned = nil
        afterwards = nil
        page = nil
        written = nil
        tailscode_pad_hover(nil)
        paint.show(ring: false)
        paint.show(hints: false)
        paint.explain(nil)
        giveRoomBack()
        wake()
    }

    /// The window is asked for its frames while something of it moves, and only then.
    func wake() {
        restedFrames = 0
        guard clock == nil, let window else { return }
        _ = Gtk.releaseInstalled
        let clock = Clock()
        self.clock = clock
        frameAt = 0
        _ = tailscode_add_owned_tick(window, { _ in PadDriver.shared.frame() ? 1 : 0 }, Unmanaged.passRetained(clock as AnyObject).toOpaque())
    }

    /// The page goes on changing under the ring while the hand rests.
    private func lookAgain() {
        looks += 1
        let run = looks
        Gtk.after(Self.looksEvery) { Gtk.onMain { PadDriver.shared.lookOnTime(run) } }
    }

    private func lookOnTime(_ run: Int) {
        guard isShown, run == looks else { return }
        if PadClock.now - lookedAt > Double(Self.looksEvery) / 1500 { look() }
        if clock == nil {
            follow(isCarried: false)
            if paint.isMoving { wake() }
        }
        lookAgain()
    }

    /// What was pressed is heard before the time is told, so that a button let go while the app was busy never
    /// counts as one that was held.
    private func frame() -> Bool {
        hear()
        guard let window, let beat = gtk_widget_get_frame_clock(window) else {
            clock = nil
            return false
        }
        let now = PadClock.now, at = Double(gdk_frame_clock_get_frame_time(beat)) / 1_000_000
        let seconds = frameAt == 0 ? 1.0 / 60 : min(0.05, max(0, at - frameAt))
        frameAt = at
        var isBusy = false
        if isShown {
            let isScrolled = scroll(over: seconds), isGliding = glide(over: seconds)
            carryOut(flight.tick(at: now, sight?.look ?? PadLook()))
            if !isGliding, let next = afterwards {
                afterwards = nil
                look()
                next()
            }
            follow(isCarried: isScrolled || isGliding)
            paint.fill(flight.pilot.grip?.share(at: now) ?? 0)
            isBusy = isScrolled || isGliding || flight.pilot.grip != nil || afterwards != nil
        }
        let isDrawn = paint.step(over: seconds, at: now) || isBusy
        if isDrawn { redraw() }
        restedFrames = isDrawn ? 0 : restedFrames + 1
        guard restedFrames > 3 else { return true }
        if !isShown { tailscode_pad_set_painting(0) }
        clock = nil
        return false
    }

    private func redraw() {
        if let window { gtk_widget_queue_draw(window) }
        if let surface = sight?.surface, surface != window { gtk_widget_queue_draw(surface) }
    }

    private func draw(on native: UnsafeMutablePointer<GtkWidget>, _ snapshot: OpaquePointer) {
        guard paint.isSeen else { return }
        paint.draw(on: native, isRinged: native == sight?.surface, isWindow: native == window, snapshot)
    }

    /// Looks at the window, sees to it that the ring stands on something of the page in front, and says what
    /// there is to do.
    func look() {
        guard let window, isShown else { return }
        lookedAt = PadClock.now
        let surface = tailscode_pad_menu_over(window) ?? window
        if surface != sight?.surface { paint.jump() }
        let next = PadSight(of: surface, home: surface == window ? desk?.padHome(in: window) : nil)
        sight = next
        settle(next)
        if surface == window { goWriting(next) }
        carryOut(flight.follow(next.look, at: lookedAt))
        describe()
    }

    /// Where the ring stands when the page has changed under it: on what it stood on there before, or where
    /// that page begins.
    private func settle(_ sight: PadSight) {
        let name = PadPageName.read(sight.surface, in: window, desk: desk)
        defer {
            page = name
            if let here = flight.name { places[name] = here }
        }
        if places.count > 60 { places = [:] }
        if let returning, page == name {
            if lookedAt > returning.until { self.returning = nil }
            if flight.name != returning.to, sight.thing(returning.to) != nil {
                self.returning = nil
                flight.stand(on: returning.to, sight.look)
                paint.jump()
                return
            }
        }
        guard page != name || flight.name == nil else { return }
        if page != name { returning = places[name].map { ($0, lookedAt + Self.returns) } }
        guard !sight.things.isEmpty else { return }
        if page != nil { _ = flight.leave() }
        guard flight.name == nil, let start = start(on: sight, page: name) else { return }
        flight.stand(on: start, sight.look)
        paint.jump()
        carryOut([.stand(start, isMove: false)])
    }

    /// The ring goes to a box that has just been given the keyboard, whatever gave it.
    private func goWriting(_ sight: PadSight) {
        let box = tailscode_pad_writing(sight.surface), was = written
        written = box.map { UInt(bitPattern: $0) }
        guard let box, written != was, let thing = sight.things.first(where: { $0.widget == box }), flight.name != thing.name else { return }
        flight.stand(on: thing.name, sight.look)
        carryOut([.stand(thing.name, isMove: false)])
    }

    /// Where the ring begins on a page: where it was, unless that was in the list of the pages of Settings, which
    /// has moved on since, on what is chosen, where the page says, or on the first thing of its largest part that
    /// scrolls.
    private func start(on sight: PadSight, page: PadPageName) -> PadName? {
        let chosen = sight.things.first { tailscode_pad_is_chosen($0.widget) != 0 }
        let list = page.isInSettings ? chosen.flatMap { gtk_widget_get_parent($0.widget) } : nil
        if let was = sight.thing(places[page]), list == nil || gtk_widget_get_parent(was.widget) != list { return was.name }
        if let chosen { return chosen.name }
        if let home = sight.look.home { return sight.look.names[home] }
        return first(of: Array(sight.things.indices), on: sight)
    }

    /// The first of some things on the largest part of the surface that scrolls, or of all of them.
    func first(of own: [Int], on sight: PadSight) -> PadName? {
        func size(_ area: Int) -> Double { sight.look.areas[area].frame.width * sight.look.areas[area].frame.height }
        let page = Set(own.compactMap { sight.look.spots[$0].area }).max { size($0) < size($1) }
        let first = own.filter { page == nil || sight.look.spots[$0].area == page }.min {
            let one = sight.look.spots[$0].frame, other = sight.look.spots[$1].frame
            return (one.y, one.x) < (other.y, other.x)
        }
        return (first ?? own.first).map { sight.look.names[$0] }
    }

    /// Keeps the ring on what it stands on while that moves.
    private func follow(isCarried: Bool) {
        guard !hub.taken.isWhole, let sight, let index = sight.index(flight.name) else { return paint.show(ring: false) }
        let thing = sight.things[index]
        var x = 0.0, y = 0.0, width = 0.0, height = 0.0
        guard tailscode_pad_place(thing.widget, sight.surface, &x, &y, &width, &height) != 0 else { return paint.show(ring: false) }
        let whole = SplitRect(x: x, y: y, width: width, height: height)
        let frame = thing.link == nil ? whole : sight.look.spots[index].frame
        if isCarried, let ringed, ringed.name == thing.name {
            paint.carry(by: (frame.x - ringed.frame.x, frame.y - ringed.frame.y))
        }
        ringed = (thing.name, frame)
        let surface = SplitRect(x: 0, y: 0, width: Double(gtk_widget_get_width(sight.surface)), height: Double(gtk_widget_get_height(sight.surface)))
        paint.aim(at: sight.shown(index, at: frame), radius: PadShape.radius(of: thing, frame), in: surface)
        paint.show(ring: true)
    }

    /// Scrolls a page there, and does something more once it is.
    func glide(_ page: PadPage, to target: Double, then next: (() -> Void)? = nil) {
        glides[page.adjustment] = page.kept(target)
        afterwards = next ?? afterwards
        wake()
    }

    func gliding(_ page: PadPage) -> Double { glides[page.adjustment] ?? page.at }

    private func glide(over seconds: Double) -> Bool {
        for (adjustment, target) in glides {
            let away = target - gtk_adjustment_get_value(adjustment)
            let isThere = abs(away) < Self.near
            let share = RepeatingMotion.deskAllows ? 1 - exp(-20 * seconds) : 1
            gtk_adjustment_set_value(adjustment, isThere ? target : gtk_adjustment_get_value(adjustment) + away * share)
            if isThere { glides[adjustment] = nil }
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
        if panned?.widget == nil {
            panned = sight?.scroller(of: flight.name, upAndDown: abs(stick.y) >= abs(stick.x)).map { Gtk.WeakWidget($0) }
        }
        let way = pan.step(stick, over: seconds)
        guard let widget = panned?.widget else { return false }
        var moved = false
        for (upAndDown, far) in [(true, way.y), (false, way.x)] {
            let page = PadPage(widget, upAndDown)
            guard page.runs, far != 0 else { continue }
            glides[page.adjustment] = nil
            let to = page.kept(page.at + far)
            if to != page.at {
                page.at = to
                moved = true
            }
        }
        return moved || pan.isMoving
    }

    /// Says what the buttons do here.
    private func describe() {
        moment = scene()
        let isStage = moment.context == .colosseum || moment.context == .raid
        let changed = paint.say(PadHint.line(for: moment, map: flight.pilot.map, taken: hub.taken.buttons), on: hub.pad?.kind ?? .generic, atNight: isStage)
        paint.show(hints: !isStage || PadClock.now - pressedAt < 6)
        if changed || paint.isMoving {
            redraw()
            if paint.isMoving { wake() }
        }
    }

    func explain(_ words: [(title: String, presses: [PadPress])]?) {
        paint.explain(words)
        wake()
    }

    /// Room at the foot of the window for the line of hints, so that it stands under the page and not on it.
    private func makeRoom() {
        guard let window, let filling = desk?.padFilling(of: window) ?? tailscode_pad_filling(window) else { return }
        gtk_widget_set_margin_bottom(filling, Int32((PadPaint.height * UIScale.factor + PadPaint.air * 2).rounded()))
        roomed = Gtk.WeakWidget(filling)
    }

    private func giveRoomBack() {
        if let filling = roomed?.widget { gtk_widget_set_margin_bottom(filling, 0) }
        roomed = nil
    }

    /// The look of the app has changed.
    func wearTheme() {
        paint.wearTheme()
        if isShown { redraw() }
    }

    /// Puts the ring on something the app itself has gone to, such as the box a button opened for writing.
    func stand(in widget: UnsafeMutablePointer<GtkWidget>) {
        look()
        guard let sight, let index = PadSight.main(of: sight.things, in: widget) else { return }
        flight.stand(on: sight.look.names[index], sight.look)
        carryOut([.stand(sight.look.names[index], isMove: false)])
        describe()
    }

    /// Where the person is, as the main window tells its own parts apart.
    var place: PadRoom { desk?.padPlace(of: standing, on: sight?.surface, in: window) ?? .elsewhere }
}

/// What tells one page from another, so that each remembers where the ring was on it.
struct PadPageName: Hashable {
    private let surface: UInt
    private let over: UInt
    private let part: String

    /// Whether it is one of the pages of Settings, which has the list of them beside each.
    var isInSettings: Bool { part.hasPrefix("settings") }

    static func read(_ surface: UnsafeMutablePointer<GtkWidget>, in window: UnsafeMutablePointer<GtkWidget>?, desk: MainWindow?) -> PadPageName {
        let dialog = surface == window ? tailscode_pad_dialog_in(surface) : nil
        let part = surface == window && dialog == nil ? desk?.padPart(in: surface) ?? "" : ""
        return PadPageName(surface: UInt(bitPattern: surface), over: UInt(bitPattern: dialog), part: part)
    }
}

/// How round the corners of things are, which GTK keeps to its own drawing.
enum PadShape {
    static func radius(of thing: PadThing, _ frame: SplitRect) -> Double {
        let half = min(frame.width, frame.height) / 2
        if thing.link != nil { return min(5, half) }
        for name in ["circular", "pill", "chip-ctl", "round"] where gtk_widget_has_css_class(thing.widget, name) != 0 { return half }
        switch thing.deed {
        case TAILSCODE_PAD_FLIP: return half
        case TAILSCODE_PAD_TURN: return min(8, half)
        default: return min(half, frame.height > 60 ? 12 : 9)
        }
    }
}
