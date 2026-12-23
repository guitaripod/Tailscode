import CAdw
import CColosseum
import CGtkShim
import Foundation
import TailscodeCore

/// The way into the Colosseum and out of it. The globe grows out of the button that was pressed until
/// its glass is behind the eye, and draws back into it; it does so over the app's window, whose own
/// content rests while the world is all there is, or in a window of its own, over the desk itself. It
/// is the world's own drawing on the world's own thread, so it can be turned round or taken in the
/// hand at any moment.
final class ColosseumDoor: @unchecked Sendable {
    /// What of the app it stands over and speaks to.
    struct Desk {
        var window: UnsafeMutablePointer<GtkWidget>
        /// What the world is laid over, and what of it rests meanwhile.
        var root: UnsafeMutablePointer<GtkWidget>
        var content: UnsafeMutablePointer<GtkWidget>
        var hooks: AgentsHooks
        var source: () -> any AgentsSource
        /// The orb the globe is when nothing else was pressed.
        var orb: () -> UnsafeMutablePointer<GtkWidget>?
        /// The board has something else to say to the card in the sidebar.
        var onBoard: () -> Void
        /// What it stood over is in front again.
        var onBack: () -> Void
        /// Says something in the app's own window.
        var say: (String) -> Void
    }

    private enum Stage { case away, coming, open, leaving }

    /// The way out is taken to be over by then, whatever the display did.
    private static let longestWayOut: UInt32 = 1300
    /// How long a chat has to be put in place under the world before it leaves.
    private static let chatSettles: UInt32 = 160
    /// How long one that was made ready waits to be asked for.
    private static let waits: UInt32 = 10_000
    /// Let go of any smaller than this, the globe goes home.
    private static let comesBack = 0.70
    /// Let go of any faster than this, in opennesses a second, it goes where it was thrown.
    private static let thrown = 1.0

    /// The one of this process, which stands over its one main window.
    nonisolated(unsafe) static var shared: ColosseumDoor?

    private(set) var view: ColosseumView?
    private var desk: Desk
    private var stage = Stage.away
    private var ready: ColosseumView?
    /// A window of its own, while it has one.
    private var own: UnsafeMutablePointer<GtkWidget>?
    private var ownSize = (width: Int32(0), height: Int32(0))
    private var source: Gtk.WeakWidget?
    /// Whether the orb is out of sight for the globe that stands for it.
    private var isOut = false
    /// Whether what it stands over could be reached before it came.
    private var wasFree = true
    private var isResting = false
    /// Whether it is about to go for something under it.
    private var givesWay = false
    private var hasFilled = false
    private var opener: UnsafeMutablePointer<GtkWidget>?
    private var pull: (openness: Double, at: Double)?
    private var pullSpeed = 0.0
    private var run = 0
    private var whenGone: [() -> Void] = []

    init(desk: Desk) {
        self.desk = desk
        watch(desk.window)
    }

    /// Whether the world stands over the app's window, or is on its way there.
    var isUp: Bool { view != nil && own == nil && stage != .leaving }
    /// Whether it covers the app's window, for as long as it takes to leave too.
    var isOver: Bool { view != nil && own == nil }
    /// The window it has for itself.
    var window: UnsafeMutablePointer<GtkWidget>? { own }

    private var fades: Bool { view?.isStill ?? !RepeatingMotion.deskAllows }

    /// Where it stands, in a line for a check to read.
    var reading: String {
        guard let view else { return "COLOSSEUM away" }
        let controls = view.buttons.controls, screen = view.glass.screen
        return String(
            format: "COLOSSEUM %@ in %@, %.0fx%.0f @%.2f, open %.2f, %d agents, controls %@, %@ look %@%@", "\(stage)", own == nil ? "main" : "own",
            screen.width, screen.height, screen.scale, view.glass.openness, view.buttons.agents.count,
            controls.map { "\($0.kind)" }.joined(separator: ","), view.feed.news.wall.headline, view.look.key ?? "none", isResting ? ", content rests" : "")
    }

    /// Lets the world in, out of `source` or the orb; one that is there already comes forward, and one
    /// that is leaving turns round. `key` is an agent to look closer at once it is open.
    func open(from source: UnsafeMutablePointer<GtkWidget>? = nil, lookingAt key: String? = nil) {
        if let view {
            if stage == .leaving { comeBack() }
            if let own { gtk_window_present(ptr(own)) }
            if let key { if stage == .open { view.look(at: key) } else { view.wanted = key } }
            return
        }
        let view = ready ?? make()
        ready = nil
        view.wanted = key
        self.view = view
        self.source = (source ?? desk.orb()).map { Gtk.WeakWidget($0) }
        stage = .coming
        wire(view)
        if Preferences.colosseumHasWindow { openWindow(for: view) } else { lay(view) }
        lookAtWindow()
        view.resume()
        gtk_widget_grab_focus(view.buttons.widget)
        view.glass.enter(from: own == nil ? origin : nil, fades: fades)
    }

    /// The shortcut's answer: one that is in front leaves, and any other comes there.
    func toggle(from source: UnsafeMutablePointer<GtkWidget>? = nil) {
        let isInFront = own.map { gtk_window_is_active(ptr($0)) != 0 } ?? true
        if view != nil, stage != .leaving, isInFront { leave() } else { open(from: source) }
    }

    /// Gets one ready while the pointer is on its way to the button, and lets it go when nobody came.
    func prepare() {
        guard view == nil, ready == nil else { return }
        let view = make()
        ready = view
        view.glass.prepare()
        Gtk.after(Self.waits) { [weak self] in
            guard let self, self.ready === view else { return }
            self.ready = nil
            view.stop()
        }
    }

    private func make() -> ColosseumView { ColosseumView(source: desk.source(), hooks: desk.hooks) }

    private func wire(_ view: ColosseumView) {
        view.feed.onBoard = { [weak self] in self?.desk.onBoard() }
        view.glass.onStanding = { [weak self] in self?.stand($0) }
        view.glass.onRefusal = { [weak self] in
            self?.closeNow()
            self?.desk.say(Localized.text("This machine cannot draw the Colosseum"))
        }
        view.house = ColosseumView.House(
            leave: { [weak self] in self?.leave() }, isFullscreen: { [weak self] in self?.isFullscreen ?? false },
            hasFilledScreen: { [weak self] in self?.hasFilled ?? false }, toggleFullscreen: { [weak self] in self?.toggleFullscreen() },
            isOwnWindow: { [weak self] in self?.own != nil }, move: { [weak self] in self?.move() },
            pinched: { [weak self] in self?.pinched($0, $1) })
    }

    /// Where the globe comes from and goes to: the button, where it is now.
    private var origin: ColosseumRect? {
        guard own == nil, let button = source?.widget ?? desk.orb(), gtk_widget_get_mapped(button) != 0,
            let box = Gtk.bounds(of: button, in: desk.root), box.width > 1, box.height > 1
        else { return nil }
        let side = min(box.width, box.height, 48)
        return ColosseumRect(x: box.width > side * 1.6 ? box.x : box.x + (box.width - side) / 2, y: box.y + (box.height - side) / 2, width: side, height: side)
    }

    private func stand(_ standing: ColosseumStanding) {
        switch standing {
        case .underWay:
            takeOut()
        case .open:
            guard stage == .coming || stage == .open else { return }
            stage = .open
            takeOut()
            if !givesWay { rest(true) }
            if let own { Gtk.addClass(own, "is-open") }
        case .gone:
            if stage == .leaving { vanish() }
        }
    }

    /// Goes back the way it came, and calls `done` once nothing of it is left. What it stands over is
    /// laid out and painted first, while the world still covers it, so the way out is never held up.
    func leave(then done: (() -> Void)? = nil) {
        guard let view else { done?(); return }
        if let done { whenGone.append(done) }
        guard stage != .leaving else { return }
        setOut()
        let run = run
        view.glass.oncePainted { [weak self] in
            guard let self, self.run == run, self.stage == .leaving else { return }
            view.glass.leave(to: self.origin, fades: self.fades)
        }
    }

    /// Everything about leaving but the globe's own way.
    private func setOut() {
        stage = .leaving
        givesWay = false
        run += 1
        rememberSize()
        view?.look.close()
        view?.buttons.letGo()
        if let own { gtk_widget_remove_css_class(own, "is-open") }
        rest(false)
        returnKeyboard()
        if own == nil { desk.onBack() }
        let run = run
        Gtk.after(Self.longestWayOut) { [weak self] in
            guard let self, self.run == run, self.stage == .leaving else { return }
            self.vanish()
        }
    }

    /// Asked for again while it is leaving, it turns round where it is.
    private func comeBack() {
        guard stage == .leaving, let view else { return }
        stage = .coming
        run += 1
        whenGone = []
        rememberKeyboard()
        gtk_widget_grab_focus(view.buttons.widget)
        view.glass.release(opening: true, speed: 0)
    }

    private func vanish() {
        guard let view else { return }
        AppLog.write(.lifecycle, "colosseum gone")
        run += 1
        stage = .away
        self.view = nil
        let hasFilledWindow = hasFilled && own == nil
        hasFilled = false
        if let own {
            self.own = nil
            gtk_window_destroy(ptr(own))
        } else {
            gtk_overlay_remove_overlay(op(desk.root), view.widget)
        }
        view.stop()
        takeIn()
        if hasFilledWindow { gtk_window_unfullscreen(ptr(desk.window)) }
        let done = whenGone
        whenGone = []
        done.forEach { $0() }
    }

    /// Takes it away with no motion at all.
    func closeNow() {
        ready?.stop()
        ready = nil
        guard view != nil else { return }
        if stage != .leaving { setOut() }
        vanish()
    }

    /// The app is going: what draws is let go of and waited for, so the driver does not go under it,
    /// and nothing of the app's own is touched any more.
    func end() {
        run += 1
        ready?.stop()
        view?.stop()
        ColosseumGlass.waitUntilGone(atMost: 0.3)
    }

    /// Says something where it is seen while the world stands over the app's window; false when it does
    /// not.
    func say(_ text: String) -> Bool {
        guard isUp, let view else { return false }
        view.toast(text)
        return true
    }

    /// Something in the app was asked for that the world stands in front of: it is laid out under it,
    /// and the world goes to show it.
    func giveWay() {
        guard isUp, !givesWay else { return }
        givesWay = true
        rest(false)
        Gtk.after(Self.chatSettles) { [weak self] in self?.leave() }
    }

    /// Its agents where it stands on this surface, each named after the digit that looks closer at it.
    static func numberedAgents(on native: UnsafeMutablePointer<GtkWidget>) -> [KeyTarget.Tag] {
        guard let shared, let view = shared.view, shared.stage == .open, native == shared.own ?? shared.desk.window else { return [] }
        return view.buttons.numbered(on: native)
    }

    func handleKey(_ keyval: UInt32, _ state: UInt32) -> Bool? {
        guard isUp, let view else { return nil }
        return view.handleKey(keyval, state, in: desk.window)
    }

    func handleRelease(_ keyval: UInt32) { if isUp { view?.handleRelease(keyval) } }

    /// The mouse's own Back leaves it.
    func steppedBack(_ button: Int) {
        if ChatTrail.Direction(gdkButton: button) == .back { leave() }
    }

    /// The theme or the person's style changed.
    func restyle() {
        view?.restyle()
        ready?.restyle()
    }

    func plainWordsChanged() {
        view?.plainWordsChanged()
        ready?.plainWordsChanged()
    }
}

/// What it stands over, and where the keyboard was.
extension ColosseumDoor {
    private func lay(_ view: ColosseumView) {
        rememberKeyboard()
        gtk_overlay_add_overlay(op(desk.root), view.widget)
        wasFree = gtk_widget_get_can_target(desk.content) != 0
        gtk_widget_set_can_target(desk.content, 0)
        Gtk.setHidden(desk.content, true)
    }

    /// The app's own content is not laid out, drawn or moved for nobody while the world is all there is;
    /// the window keeps the smallest size that content can bear.
    private func rest(_ rests: Bool) {
        guard own == nil, rests != isResting else { return }
        isResting = rests
        var width: Int32 = -1, height: Int32 = -1
        if rests {
            gtk_widget_measure(desk.content, GTK_ORIENTATION_HORIZONTAL, -1, &width, nil, nil, nil)
            gtk_widget_measure(desk.content, GTK_ORIENTATION_VERTICAL, -1, &height, nil, nil, nil)
        }
        gtk_widget_set_size_request(desk.root, width, height)
        gtk_widget_set_visible(desk.content, rests ? 0 : 1)
    }

    private func rememberKeyboard() {
        guard own == nil, opener == nil, let focused = tailscode_focused_widget(desk.window) else { return }
        g_object_ref(UnsafeMutableRawPointer(focused))
        opener = focused
    }

    /// The keyboard goes back as the world sets out, not when it has gone, so a key pressed meanwhile
    /// reaches what is in front again. Somebody who took it meanwhile, as a chat that was opened under
    /// the world does, keeps it.
    private func returnKeyboard() {
        guard own == nil else { return }
        if wasFree {
            gtk_widget_set_can_target(desk.content, 1)
            Gtk.setHidden(desk.content, false)
        }
        let isTaken = tailscode_focused_widget(desk.window).map { gtk_widget_is_ancestor($0, desk.content) != 0 } ?? false
        if !isTaken { gtk_window_set_focus(ptr(desk.window), nil) }
        guard let opener else { return }
        self.opener = nil
        if !isTaken, gtk_widget_get_root(opener) != nil, gtk_widget_get_mapped(opener) != 0 { gtk_widget_grab_focus(opener) }
        g_object_unref(UnsafeMutableRawPointer(opener))
    }

    /// The button the globe goes home to is not to be seen while the globe is out of it.
    private func takeOut() {
        guard !isOut, own == nil, let button = source?.widget ?? desk.orb() else { return }
        isOut = true
        gtk_widget_remove_css_class(button, "colosseum-home")
        gtk_widget_set_opacity(button, 0)
    }

    private func takeIn() {
        guard isOut else { return }
        isOut = false
        guard let button = source?.widget ?? desk.orb() else { return }
        gtk_widget_set_opacity(button, 1)
        if RepeatingMotion.deskAllows { Gtk.addClass(button, "colosseum-home") }
    }

    /// Two fingers make a globe of the world as they close, and let it fill the glass again as they
    /// spread.
    private func pinched(_ share: Double, _ pinch: Hands.Pinch) {
        guard let view, stage != .leaving else { return }
        let openness = 0.12 + 0.88 * min(1, max(0, share)), now = ColosseumGlass.now
        guard pinch != .moves else {
            if let pull, now > pull.at { pullSpeed = pullSpeed * 0.5 + (openness - pull.openness) / (now - pull.at) * 0.5 } else { pullSpeed = 0 }
            pull = (openness, now)
            rest(false)
            return view.glass.hold(openness, from: origin)
        }
        guard pull != nil else { return }
        pull = nil
        let leaves = pinch == .letGo && (openness < Self.comesBack ? pullSpeed < Self.thrown : pullSpeed < -Self.thrown)
        if leaves { setOut() } else { stage = .coming }
        view.glass.release(opening: !leaves, speed: pullSpeed)
    }
}

/// The windows it is in.
extension ColosseumDoor {
    private var isFullscreen: Bool { gtk_window_is_fullscreen(ptr(own ?? desk.window)) != 0 }

    private func toggleFullscreen() {
        let window = own ?? desk.window, isFull = isFullscreen
        hasFilled = !isFull
        if isFull { gtk_window_unfullscreen(ptr(window)) } else { gtk_window_fullscreen(ptr(window)) }
    }

    /// Hears when a window can be seen, for as long as the window lives.
    private func watch(_ window: UnsafeMutablePointer<GtkWidget>) {
        let hears: @Sendable () -> Void = { [weak self] in Gtk.onMain { [weak self] in self?.lookAtWindow() } }
        Gtk.onNotify(UnsafeMutableRawPointer(window), property: "fullscreened", hears)
        Gtk.onNotify(UnsafeMutableRawPointer(window), property: "suspended", hears)
        Gtk.onNotify(UnsafeMutableRawPointer(window), property: "is-active", hears)
        Gtk.connect(UnsafeMutableRawPointer(window), "map", hears)
        Gtk.connect(UnsafeMutableRawPointer(window), "unmap", hears)
    }

    private func lookAtWindow() {
        guard let view else { return }
        let isFull = isFullscreen
        view.awake.isFullscreen = isFull
        view.buttons.movesWindow = !isFull
        if !isFull { hasFilled = false }
        if gtk_window_is_active(ptr(own ?? desk.window)) == 0 { view.buttons.letGo() }
        if tailscode_window_is_visible(own ?? desk.window) != 0 { view.resume() } else { view.suspend() }
    }

    /// Gives it a window of its own, clear until the world fills it, so the globe grows over the desk.
    private func openWindow(for view: ColosseumView) {
        let window = adw_window_new()!
        own = window
        gtk_window_set_title(ptr(window), "Colosseum")
        gtk_window_set_icon_name(ptr(window), DesktopIntegration.appID)
        let size = ColosseumWindowSize.initial(parent: desk.window)
        ownSize = size
        gtk_window_set_default_size(ptr(window), size.width, size.height)
        gtk_widget_set_size_request(window, ColosseumWindowSize.floor.width, ColosseumWindowSize.floor.height)
        Gtk.addClass(window, "colosseum-window")
        adw_window_set_content(ptr(window), view.widget)
        Gtk.onKey(window) { [weak self, weak view] keyval, state in
            guard let self, let view, let own = self.own, self.view === view, self.stage != .leaving else { return false }
            return view.handleKey(keyval, state, in: own)
        }
        Gtk.onKeyRelease(window) { [weak view] keyval, _ in view?.handleRelease(keyval) }
        Gtk.onPointerButtons(window) { [weak self] button in self?.steppedBack(button) }
        Gtk.holdClose(UnsafeMutableRawPointer(window)) { [weak self] in
            Gtk.onMain { [weak self] in
                guard let self else { return }
                if self.stage == .leaving { self.vanish() } else { self.leave() }
            }
        }
        watch(window)
        gtk_window_present(ptr(window))
    }

    /// The size the person left its window at is kept once they have changed it: one that was only
    /// opened goes on following the window it comes from.
    private func rememberSize() {
        guard let own, !isFullscreen, gtk_window_is_maximized(ptr(own)) == 0 else { return }
        let width = gtk_widget_get_width(own), height = gtk_widget_get_height(own)
        guard abs(width - ownSize.width) > 2 || abs(height - ownSize.height) > 2 else { return }
        Preferences.setColosseumWindowSize(width: width, height: height)
    }

    /// Out of the app's window into one of its own, or back, which it does by leaving the one and
    /// coming in through the other.
    private func move() {
        let isApart = own == nil
        leave { [weak self] in
            Preferences.setColosseumHasWindow(isApart)
            self?.open()
        }
    }
}
