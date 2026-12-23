import CAdw
import CColosseum
import CGtkShim
import ColosseumGL
import Foundation
import TailscodeCore

/// The Colosseum on screen. A thread of its own draws the world on the GPU; the window's frame clock
/// puts each finished frame up and asks for the one that follows, so however busy the interface is
/// the two only ever meet for a moment. The client hands over what the tower reads and lays its own
/// clear buttons where `onControls` says there is something to press.
final class ColosseumGlass: @unchecked Sendable {
    /// What the threads leave one another.
    private struct Box {
        /// Which thread draws; one that finds another number here has been let go of.
        var run = 0
        /// The moment to draw next.
        var wanted: Double?
        /// Whether the frame asked for last is still being drawn.
        var isDrawing = false
        /// How soon the frame drawn last wants another.
        var pace = ColosseumPace.full
        /// Whether something changed since a frame was last asked for.
        var isStirred = false
        /// Whether the frame clock runs, or was asked to.
        var isAwake = false
        var spent = Spent()
    }

    /// What drawing has cost since a bench last asked: the frames drawn, the seconds the thread and
    /// the GPU worked on them, and the beats at which one was due and not there.
    struct Spent {
        var frames = 0
        var seconds = 0.0
        var gpu = 0.0
        var late = 0
    }

    let widget: UnsafeMutablePointer<GtkWidget> = adw_bin_new()!
    /// Told what there is to press and where, each time something was read.
    var onControls: ([ColosseumControl]) -> Void = { _ in }
    /// Told when the world sets out, when it is all there is, and when it is gone.
    var onStanding: (ColosseumStanding) -> Void = { _ in }
    /// Told when this machine cannot draw it at all.
    var onRefusal: () -> Void = {}
    /// The buttons the world draws in its top corner, the first one innermost.
    var tools: [ColosseumControl.Kind] = []

    private(set) var controls: [ColosseumControl] = []
    private(set) var standing: ColosseumStanding?
    private(set) var screen = ColosseumScreen(width: 1, height: 1)
    /// Whether the processor draws for want of a GPU, which is worth stills and no more.
    private(set) var isSoftware = false
    /// Whether nobody can see it: nothing is drawn, and everything is kept for when somebody can.
    var isUnseen = false { didSet { if isUnseen != oldValue { wake() } } }

    private let desk: ColosseumDesk
    private let condition = NSCondition()
    private var box = Box()
    private var glass: OpaquePointer?
    private var latest: ColosseumReading?
    private var tick: guint = 0
    private var beats = 0
    /// The beat at which the next frame goes up.
    private var due = 0
    /// What waits for the window to have painted, and the beat by which it has.
    private var waiting: (beat: Int, work: () -> Void)?
    private var isStopped = false

    /// Whether frames were found to be impossible to share with GTK here, so it is not tried again.
    nonisolated(unsafe) private static var reads = false
    /// How many threads draw, over all the process.
    nonisolated(unsafe) private static var drawing = 0
    private static let drawn = NSCondition()
    /// Whether this process has built its shaders already.
    nonisolated(unsafe) private static var hasKindled = false

    /// Waits for every thread that was let go of to have closed what it drew with, for a process that
    /// is ending: the driver goes with it and must not go under one.
    static func waitUntilGone(atMost seconds: TimeInterval) {
        let limit = Date().addingTimeInterval(seconds)
        drawn.lock()
        while drawing > 0, drawn.wait(until: limit) {}
        drawn.unlock()
    }

    private static func count(_ change: Int) {
        drawn.lock()
        drawing += change
        drawn.broadcast()
        drawn.unlock()
    }

    static var now: Double { Double(g_get_monotonic_time()) / 1_000_000 }

    /// How long after the app has started its shaders are built ahead of the first way in.
    static let kindlesAfter: UInt32 = 20_000

    /// Has every program built once where nobody waits for it, so the driver has them on disk before the
    /// first way in: a second and a half on a driver that has never seen them, a tenth of one ever
    /// after. It is a process of its own that builds them, since what a driver takes to do it, some
    /// hundred megabytes, it does not give back while whoever asked it lives.
    static func kindle() {
        drawn.lock()
        let isNeeded = !hasKindled
        hasKindled = true
        drawn.unlock()
        guard isNeeded else { return }
        Thread {
            let began = now, builder = Process()
            builder.executableURL = URL(fileURLWithPath: "/proc/self/exe")
            builder.arguments = [kindling]
            builder.standardOutput = FileHandle.nullDevice
            builder.standardError = FileHandle.nullDevice
            do { try builder.run() } catch { return AppLog.write(.lifecycle, "colosseum shaders: \(error)") }
            builder.waitUntilExit()
            let took = Int((now - began) * 1000)
            AppLog.write(.lifecycle, builder.terminationStatus == 0 ? "colosseum shaders ready in \(took) ms" : "colosseum shaders cannot be built here")
        }.start()
    }

    /// What this app is started with when all there is to do is that.
    static let kindling = "--kindle-colosseum"

    /// Builds them and is done.
    static func kindleAndExit() -> Never {
        tailscode_yield_thread()
        exit((try? ColosseumStage()) == nil ? 1 : 0)
    }

    /// The raid is heard through `mixer`, and how far it has come is kept in `ledger`.
    init(mixer: RaidMixer? = nil, ledger: RaidLedger = RaidLedger()) {
        let family = tailscode_glass_family()
        defer { g_free(family) }
        desk = ColosseumDesk(
            scribe: PangoScribe(family: family.map { String(cString: $0) } ?? "Sans"), mixer: mixer, ledger: ledger, clock: { Self.now })
        gtk_widget_set_hexpand(widget, 1)
        gtk_widget_set_vexpand(widget, 1)
        g_object_ref_sink(UnsafeMutableRawPointer(widget))
        desk.reports.controls = { [weak self] controls in Gtk.onMain { [weak self] in self?.offer(controls) } }
        desk.reports.standing = { [weak self] standing in Gtk.onMain { [weak self] in self?.stand(standing) } }
        desk.reports.wake = { [weak self] in self?.wake() }
    }

    deinit { g_object_unref(UnsafeMutableRawPointer(widget)) }

    private func locked<Value>(_ body: (inout Box) -> Value) -> Value {
        condition.lock()
        defer { condition.unlock() }
        return body(&box)
    }

    /// Gets the thread and the GPU ready ahead of the first reading, for a way in that is about to be
    /// asked for.
    func prepare() { begin() }

    /// Hands over what is known now.
    func show(
        wall: AgentWall, hour: AgentHour?, theme: AppTheme, style: ColosseumStyle, answers: ColosseumAnswers = ColosseumAnswers(), now: Date = Date()
    ) {
        latest = ColosseumReading(wall: wall, hour: hour, theme: theme, screen: screen, style: style, now: now, answers: answers.all)
        begin()
        measure()
        post()
    }

    private func post() {
        guard var reading = latest, screen.width > 1, screen.height > 1 else { return }
        reading.screen = screen
        latest = reading
        desk.read(reading)
    }

    private func offer(_ controls: [ColosseumControl]) {
        guard !isStopped else { return }
        self.controls = controls
        onControls(controls)
    }

    private func stand(_ standing: ColosseumStanding) {
        guard !isStopped else { return }
        self.standing = standing
        if let glass { tailscode_glass_fills(glass, standing == .open ? 1 : 0) }
        onStanding(standing)
    }

    /// Takes in how large the glass is now, and lays the world out anew when that changed.
    private func measure() {
        guard let glass, !isStopped else { return }
        let width = gtk_widget_get_width(widget), height = gtk_widget_get_height(widget)
        guard width > 1, height > 1 else { return }
        let now = ColosseumScreen(
            width: Double(width), height: Double(height), scale: max(1, tailscode_glass_scale(glass)), tools: tools, textScale: UIScale.factor,
            touch: Self.isTouched)
        guard now != screen else { return }
        screen = now
        post()
    }

    /// Whether there is a screen here that fingers press.
    private static var isTouched: Bool {
        guard let seat = gdk_display_get_default().flatMap({ gdk_display_get_default_seat($0) }) else { return false }
        return gdk_seat_get_capabilities(seat).rawValue & GDK_SEAT_CAPABILITY_TOUCH.rawValue != 0
    }

    /// Lets the world in out of `origin`, in the widget's points: the button that was pressed.
    func enter(from origin: ColosseumRect?, fades: Bool) { desk.enter(from: origin, fades: fades) }

    /// Draws the world back into `origin`, or puts it out where it is; `onStanding` says when it is gone.
    func leave(to origin: ColosseumRect?, fades: Bool) {
        letThrough()
        desk.leave(to: origin, fades: fades)
    }

    /// Follows fingers that open or close it, `openness` being how far open that is.
    func hold(_ openness: Double, from origin: ColosseumRect?) {
        letThrough()
        desk.turn { passage, now in passage.hold(openness, aside: ColosseumPoint(x: 0, y: 0), from: origin, at: now) }
    }

    /// Lets go of it at the speed the fingers had, in opennesses a second.
    func release(opening: Bool, speed: Double) {
        desk.turn { passage, now in passage.release(opening: opening, speed: speed, flung: ColosseumPoint(x: 0, y: 0), at: now) }
    }

    /// What it stands over is about to be seen through it again.
    private func letThrough() {
        if let glass { tailscode_glass_fills(glass, 0) }
    }

    /// How far open it is now.
    var openness: Double { desk.openness }

    /// The control under the pointer, by its id.
    func hover(_ id: String?) { desk.touch { world, _ in world.hover(id) } }
    /// The control being pressed, and whether it is an approval that has to be held from now on.
    func press(_ id: String?, holds: Bool = false) { desk.touch { world, now in world.press(id, held: holds ? now : nil) } }
    /// How far the view leans, `-1...1` each way. It is taken in with the next frame and asks for none.
    func lean(_ x: Double, _ y: Double) { desk.world.lean(x, y) }
    /// Somebody is there, which brings the light back.
    func stir() { desk.touch { $0.stir(at: $1) } }
    /// Calls the army of the raid on.
    func rally() { desk.touch { world, _ in world.rally() } }
    /// Puts the view of the raid back.
    func resetView() { desk.touch { world, _ in world.resetView() } }
    /// Whether the raid has what it needs of a controller, which it has for as long as somebody looks into it.
    var isInHand = false { didSet { if isInHand != oldValue { desk.take(isInHand ? .shared : nil) } } }
    /// Goes dark until somebody stirs.
    func rest() { desk.touch { $0.rest(at: $1) } }
    /// Whether it was sent dark by hand.
    var isResting: Bool { desk.world.isResting }

    /// Calls `work` once the window has laid out and painted what was just changed in it. The frame
    /// clock itself says when, so it comes in time however little the frames leave of the main loop.
    func oncePainted(_ work: @escaping () -> Void) {
        waiting = (beats + 2, work)
        wake()
    }

    /// What drawing has cost since this was last asked.
    func takeSpent() -> Spent {
        locked { box in
            defer { box.spent = Spent() }
            return box.spent
        }
    }

    /// Lets go of the thread and of everything the GPU keeps for it. It does not start again.
    func stop() {
        isStopped = true
        end()
    }

    private func begin() {
        guard glass == nil, !isStopped, let made = tailscode_glass_new(Self.reads ? 1 : 0) else { return }
        glass = made
        adw_bin_set_child(ptr(widget), tailscode_glass_widget(made))
        Gtk.onAreaResize(tailscode_glass_probe(made)) { [weak self] _, _ in self?.measure() }
        Gtk.onNotify(UnsafeMutableRawPointer(tailscode_glass_probe(made)), property: "scale-factor") { [weak self] in self?.measure() }
        let run = locked { box -> Int in
            box.isDrawing = false
            box.wanted = nil
            return box.run
        }
        let held = UInt(bitPattern: made)
        Self.drawn.lock()
        Self.hasKindled = true
        Self.drawn.unlock()
        Self.count(1)
        Thread { [self] in
            if let glass = OpaquePointer(bitPattern: held) { draw(run, through: glass) }
            Self.count(-1)
            Gtk.onMain { [self] in finished(held) }
        }.start()
        wake()
    }

    /// Lets go of the thread that draws; `finished` hears of it when it has gone.
    private func end() {
        locked { $0.run += 1 }
        condition.broadcast()
        if tick != 0, let glass { tailscode_remove_tick(tailscode_glass_widget(glass), tick) }
        tick = 0
        locked { $0.isAwake = false }
        if glass != nil { adw_bin_set_child(ptr(widget), nil) }
    }

    private func finished(_ held: UInt) {
        tailscode_glass_free(OpaquePointer(bitPattern: held))
        glass = nil
        tick = 0
        locked { $0.isAwake = false }
        guard !isStopped else { return }
        desk.lose()
        begin()
    }

    /// Frames cannot be shared with GTK on this machine after all, so they are read back from here on.
    /// Where they already were, there is nothing left to try.
    private func fallBack(_ why: String) {
        guard !isStopped, glass != nil else { return }
        AppLog.write(.ui, "colosseum cannot draw: \(why)")
        guard !Self.reads else {
            stop()
            return onRefusal()
        }
        Self.reads = true
        end()
    }
}

/// The interface's side: one beat of the window's frame clock after another.
extension ColosseumGlass {
    /// Draws again soon, however slow it had become; from any thread.
    private func wake() {
        let calls = locked { box -> Bool in
            box.isStirred = true
            defer { box.isAwake = true }
            return !box.isAwake
        }
        if calls { Gtk.onMain { [weak self] in self?.lay() } }
    }

    /// Has the frame clock call. Woken before there is anything to draw through, it is asked again by
    /// the thread that begins.
    private func lay() {
        guard tick == 0 else { return }
        guard let glass, !isStopped else { return locked { $0.isAwake = false } }
        _ = Gtk.releaseInstalled
        due = beats
        tick = tailscode_add_owned_tick(
            tailscode_glass_widget(glass),
            { raw in
                guard let raw else { return 0 }
                return Unmanaged<Clock>.fromOpaque(raw).takeUnretainedValue().glass?.beat() == true ? 1 : 0
            }, Unmanaged.passRetained(Clock(self)).toOpaque())
    }

    private final class Clock {
        weak var glass: ColosseumGlass?
        init(_ glass: ColosseumGlass) { self.glass = glass }
    }

    /// Puts up the frame that is due and asks for the one that follows it. Answers whether the clock
    /// is still needed: a world that rests has it stopped.
    private func beat() -> Bool {
        guard let glass, let clock = gtk_widget_get_frame_clock(tailscode_glass_widget(glass)) else {
            tick = 0
            return false
        }
        beats += 1
        if let waiting, beats >= waiting.beat {
            self.waiting = nil
            waiting.work()
        }
        guard beats >= due else { return true }
        let isLate = locked { box -> Bool in
            if box.isDrawing { box.spent.late += 1 }
            return box.isDrawing
        }
        guard !isLate else { return true }
        if tailscode_glass_show(glass) < 0 {
            tick = 0
            fallBack("GTK refused a frame")
            return false
        }
        let hidden = isUnseen
        let pace = locked { box -> ColosseumPace in
            let pace = hidden ? .still : (box.isStirred ? .full : box.pace)
            box.isStirred = false
            box.isAwake = pace >= .calm
            return pace
        }
        guard pace >= .calm else {
            tick = 0
            if pace == .drowsy { Gtk.after(1000) { [weak self] in self?.wake() } }
            return false
        }
        ask(pace, clock)
        return true
    }

    /// Asks for the frame that goes up as many beats from now as the pace is worth.
    private func ask(_ pace: ColosseumPace, _ clock: OpaquePointer) {
        let now = gdk_frame_clock_get_frame_time(clock)
        var refresh: gint64 = 0
        var shown: gint64 = 0
        gdk_frame_clock_get_refresh_info(clock, now, &refresh, &shown)
        if refresh <= 0 { refresh = 16_667 }
        let stride = Self.stride(pace, refreshes: 1_000_000 / Double(refresh))
        due = beats + stride
        locked { box in
            box.wanted = Double(now + gint64(stride) * refresh) / 1_000_000
            box.isDrawing = true
        }
        condition.signal()
    }

    /// Every how many refreshes of the display a frame is drawn: a game's rate for a fight, and some
    /// sixty a second while nothing in it moves fast.
    static func stride(_ pace: ColosseumPace, refreshes: Double) -> Int {
        let wanted = pace == .full ? Double(ColosseumPace.fullRate(refreshHz: refreshes)) : 60
        return max(1, Int((refreshes / wanted).rounded(pace == .full ? .toNearestOrAwayFromZero : .down)))
    }
}

/// The side that draws, on a thread of its own.
extension ColosseumGlass {
    private func draw(_ run: Int, through glass: OpaquePointer) {
        tailscode_name_thread("colosseum")
        let stage: ColosseumStage
        do { stage = try ColosseumStage(display: tailscode_glass_display(glass)) } catch { return refuse(run, "\(error)") }
        let software = stage.isSoftware
        Gtk.onMain { [weak self] in self?.isSoftware = software }
        var size = (width: 0, height: 0)
        while let time = next(run) {
            let began = Self.now
            guard let pace = render(time, on: stage, through: glass, size: &size) else {
                refuse(run, "no frames of \(size.width)x\(size.height)")
                break
            }
            let gpu = stage.gpuTime() ?? 0
            locked { box in
                box.pace = pace
                box.isDrawing = false
                box.spent.frames += 1
                box.spent.seconds += Self.now - began
                box.spent.gpu += gpu
            }
        }
        withExtendedLifetime(stage) { tailscode_glass_empty(glass) }
    }

    private func refuse(_ run: Int, _ why: String) {
        Gtk.onMain { [weak self] in self?.fallBack(why) }
    }

    /// Waits for the next moment to draw; nil once this thread was let go of.
    private func next(_ run: Int) -> Double? {
        condition.lock()
        defer { condition.unlock() }
        while box.run == run, box.wanted == nil { condition.wait() }
        guard box.run == run else { return nil }
        defer { box.wanted = nil }
        return box.wanted
    }

    /// Draws the moment `time` and hands it over; nil when the machine would not make the frames.
    private func render(
        _ time: Double, on stage: ColosseumStage, through glass: OpaquePointer, size: inout (width: Int, height: Int)
    ) -> ColosseumPace? {
        guard !desk.recovers() else { return .still }
        var framebuffer: UInt32 = 0
        var taken: Int32 = -1
        if size.width > 0 {
            taken = tailscode_glass_take(glass, 100, &framebuffer)
            guard taken >= 0 else { return .calm }
        }
        var works = true
        let pace = desk.draw(at: time) { frame in
            if frame.width != size.width || frame.height != size.height {
                if taken >= 0 { tailscode_glass_return(glass, taken) }
                works = tailscode_glass_fit(glass, Int32(frame.width), Int32(frame.height)) != 0
                size = (frame.width, frame.height)
                taken = works ? tailscode_glass_take(glass, 0, &framebuffer) : -1
            }
            guard taken >= 0 else { return }
            stage.draw(frame, into: framebuffer)
            stage.finish()
            tailscode_glass_hand(glass, taken, frame.isWhole ? 1 : 0)
            taken = -1
        }
        if taken >= 0 { tailscode_glass_return(glass, taken) }
        return works ? pace : nil
    }
}
