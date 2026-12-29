import CAdw
import CGtkShim
import Foundation
import TailscodeCore

/// The shared wave, resolved against a GTK theme.
///
/// `StreamCascade` says how hot a glyph is and how brightly the band over it burns; this says what
/// those mean in a palette that might be Gruvbox or might be paper white. The settled colour is
/// the prose colour the row would have anyway, so a character that leaves the wave is
/// indistinguishable from one that was never in it — the effect has to disappear completely, or
/// every finished answer ends up wearing a differently-coloured tail.
enum CascadeTint {
    /// The channels a frame blends between, resolved once for the frame rather than parsed out of
    /// three hex strings at every one of the twenty-six glyphs the wave covers.
    struct Inks {
        let settled: (red: Double, green: Double, blue: Double)
        let edge: (red: Double, green: Double, blue: Double)
        let spark: (red: Double, green: Double, blue: Double)

        init(settled: String, edge: String, spark: String) {
            let fallback = (red: 0.5, green: 0.5, blue: 0.5)
            self.settled = Contrast.channels(settled) ?? fallback
            self.edge = Contrast.channels(edge) ?? fallback
            self.spark = Contrast.channels(spark) ?? fallback
        }
    }

    /// One character's colour and opacity, as the shim wants them: packed RGB and Pango's
    /// sixteen-bit alpha.
    static func paint(_ sample: CascadeSample, inks: Inks) -> (rgb: UInt32, alpha: UInt16) {
        let warmed = Contrast.blendChannels(inks.settled, inks.edge, sample.heat * 0.86)
        let lit = Contrast.blendChannels(warmed, inks.spark, sample.shimmer)
        return (packed(lit), UInt16(max(1, min(65535, sample.alpha * 65535))))
    }

    /// The specular colour the band pushes toward: brighter than the accent on a dark canvas,
    /// denser on a light one, so a sweep reads as light passing over the words either way.
    static func spark(for palette: Palette, edge: String) -> String {
        Contrast.blend(edge, palette.isDark ? "#ffffff" : "#101014", 0.5) ?? edge
    }

    /// The leading edge's colour: the theme's accent, or the shared rainbow while ultracode is on,
    /// so the unlocked powers are legible in the writing and not only around the prompt box.
    static func edge(for palette: Palette, ultracode: Bool, phase: Double) -> String {
        guard ultracode else { return palette.accent }
        let colour = StreamCascade.rainbow(at: phase)
        return Contrast.hex(red: colour.red, green: colour.green, blue: colour.blue)
    }

    private static func packed(_ colour: (red: Double, green: Double, blue: Double)) -> UInt32 {
        func byte(_ channel: Double) -> UInt32 {
            UInt32((min(max(channel, 0), 1) * 255).rounded())
        }
        return byte(colour.red) << 16 | byte(colour.green) << 8 | byte(colour.blue)
    }
}

/// What the governor lets the reveal spend at the window's shed level: how many frames a second
/// its clock may move, and whether it reveals at all. From the loaded level on, text lands at
/// arrival granularity, exactly as it does under reduced motion. Main loop only.
enum CascadeBudget {
    nonisolated(unsafe) private(set) static var budget = TileGovernor.animation(
        level: .calm, reducedMotion: false)
    nonisolated(unsafe) private(set) static var level = ShedLevel.calm

    /// Told when the budget changes, so the panes can restate their drain rates and the focused
    /// pane can let go of a reveal the level no longer allows. Main loop only.
    nonisolated(unsafe) static var onChange: (() -> Void)?

    static func apply(_ next: AnimationBudget, level newLevel: ShedLevel) {
        guard next != budget || newLevel != level else { return }
        let pulsesChanged = next.pulses != budget.pulses
        budget = next
        level = newLevel
        Trace.mark("budget restate begin")
        onChange?()
        Trace.mark("budget restate slots done")
        if pulsesChanged { tailscode_notify_animations() }
        Trace.mark("budget restate end")
    }

    /// Whether the written-not-pasted reveal runs at all.
    static var reveals: Bool { budget.cascade == .focusedOnly && budget.tickCap > 0 }

    /// The shortest gap between two moves of the reveal, with a little slack so a 60 Hz clock
    /// capped at 30 moves every second frame rather than every third. Nil is no gap at all: at the
    /// calm level the reveal moves on every frame the display draws — 144 or 165 times a second on
    /// a fast panel, which is the whole of what makes written text read as written rather than as
    /// stepping — and the governor's caps are what a window falls back to once it is no longer
    /// calm, not what it starts under.
    static var minimumInterval: Double? {
        guard level > .calm, budget.tickCap > 0 else { return nil }
        return 1 / budget.tickCap - 0.004
    }

    /// Whether a display tick is one the reveal may move on: the tempo's grid at the budget's tick
    /// cap, so the reveal lands on the same ticks as every breathing mark and the window paints
    /// once for all of them.
    static func wantsStep(at time: Double, lastStep: Double) -> Bool {
        guard budget.tickCap > 0 else { return false }
        return ActivityTuning.wantsFrame(at: time, lastDrawn: lastStep, rate: budget.tickCap)
    }

    /// The shortest gap between two applies of the focused pane's states: the reveal's own tick,
    /// because a state applied faster than the reveal can move is a relayout and a paint nobody can
    /// see. With no clocks allowed at all it falls to the peers' rate.
    static var focusedApplyInterval: TimeInterval {
        minimumInterval ?? ChatPane.peerApplyInterval
    }
}

/// The pane's hand: it holds the one row the agent is writing into, moves the reveal on the
/// display's own clock, and paints the trailing glyphs with the wave.
///
/// Frames come from `gtk_widget_add_tick_callback`, not from a chained timeout. A timeout drifts
/// against the compositor and lands two frames in one refresh and none in the next, which is
/// exactly the stutter a cascade exists to remove — the frame clock is what the screen is doing.
final class CascadePainter: @unchecked Sendable {
    private var live = LiveCascade()
    private var ultracode = false
    private var tick: UInt = 0
    private var lastStep: Double = 0
    private var clockWidget: UnsafeMutablePointer<GtkWidget>?
    /// The markup the wave is holding, already null-terminated for the shim.
    ///
    /// A frame is supposed to cost the wave and nothing that grows with the answer. It stopped being that as
    /// soon as the markup arrived as a `String`: handing a Swift string to a C parameter copies it
    /// into a fresh buffer, so the whole answer was allocated and thrown away sixty times a
    /// second, on top of the pane rebuilding the markup itself just as often. The answer changes
    /// when the stream says so, not when the display does — so it is converted where it changes
    /// and every frame after that reads the same bytes.
    private var markup: [CChar] = []
    /// The wave's colours, kept across frames. Two arrays of twenty-six are not much to allocate,
    /// sixty times a second for the length of an answer.
    private var rgb: [UInt32] = []
    private var alpha: [UInt16] = []
    /// Which arrival of text the wave is holding, counted each time the stream moves it, and the
    /// label that was handed that arrival. A frame of an arrival the label already holds names it
    /// and nothing else, so the answer is not compared, hashed or measured again until it grows.
    private var arrival: UInt32 = 0
    private var handedLabel: UnsafeMutablePointer<GtkWidget>?
    private var handedArrival: UInt32 = 0

    /// What to do with a frame that changed something. The pane repaints exactly the live row.
    var onFrame: (() -> Void)?

    /// What to do with a reveal that stopped moving while it still owed the reader text. The pane
    /// hands that row back whole.
    var onStalled: (() -> Void)?

    private var watching = false
    /// How often the second clock looks. The verdict itself is Core's — `LiveCascade.stalled(at:)`
    /// times the debt against the display's clock rather than counting looks, so a slow hand is
    /// never mistaken for a stopped one however often the timeout happens to fire.
    private static let watchInterval: UInt32 = 300

    var key: String? { live.id }
    var isActive: Bool { live.isActive }
    var isSettled: Bool { live.isSettled }
    var owes: Bool { live.owes }
    var revealed: Int { live.revealed }

    /// The one clock every timed thing in a pane reads: the display's own monotonic time in
    /// seconds. An entrance queued against it lines up with the reveal moving on it.
    static var now: Double { Double(g_get_monotonic_time()) / 1_000_000 }

    /// The rendered text behind markup — what a reader sees, which is what the reveal counts. The
    /// shim parses once and remembers, so asking for it costs nothing on a frame that has already
    /// painted it.
    private static func renderedText(
        of markup: [CChar], holder: UnsafeMutableRawPointer?
    ) -> String? {
        let text = markup.withUnsafeBufferPointer { tailscode_markup_text(holder, $0.baseAddress) }
        guard let text else { return nil }
        return String(cString: text)
    }

    static func renderedText(of markup: String) -> String? {
        renderedText(of: Array(markup.utf8CString), holder: nil)
    }

    /// The same reading through this painter's own parse, which the frames that follow reuse.
    func renderedText(of markup: String) -> String? {
        Self.renderedText(of: Array(markup.utf8CString), holder: holder)
    }

    /// The object this painter's parse is cached on: the pane's transcript, one per pane, so two
    /// panes writing at once never evict each other's parse. Set once by the pane.
    var holder: UnsafeMutableRawPointer?

    /// Points the wave at the row the stream is writing into, or lets go of it. Letting go settles
    /// the row at once: a finished paragraph with a glowing tail is a lie about what is live.
    ///
    /// The desk is asked here rather than where the clock is installed, and asked again on every
    /// arrival — which is what keeps this reveal off ``RepeatingMotion``'s road without being off
    /// the doctrine: the wave is bounded by the turn that is writing, and a turn that is writing is
    /// arriving. A desk that asks for less motion is answered by the next lump of text, which hands
    /// the row over whole rather than revealing it, exactly as it would have been answered at the
    /// start of the turn.
    func focus(
        _ id: String?, markup: String, sealed: Bool, ultracode: Bool,
        clock: UnsafeMutablePointer<GtkWidget>?, write: Bool = false
    ) {
        self.ultracode = ultracode
        let bytes = Array(markup.utf8CString)
        guard RepeatingMotion.allowed, CascadeBudget.reveals, let id,
            let rendered = Self.renderedText(of: bytes, holder: holder)
        else {
            release()
            return
        }
        live.focus(id, length: rendered.unicodeScalars.count, sealed: sealed, at: Self.now, write: write)
        guard live.isActive else {
            release()
            return
        }
        self.markup = bytes
        arrival &+= 1
        if arrival == 0 { arrival = 1 }
        handedLabel = nil
        start(on: clock)
        watch()
    }

    /// Names the rows that were already on the page, so none of them is written out again.
    func found(_ ids: [String]) { live.found(ids) }

    func release() {
        live.focus(nil, rendered: "", sealed: true, at: Self.now)
        markup = []
        handedLabel = nil
        watching = false
        stop()
    }

    /// The markdown-safe prefix of what the agent has written, held only while a closer might still
    /// be coming. The judgement is Core's: a cut that stops moving is the end of a part, not a
    /// token in flight, and the rest of the row is handed over rather than held for the turn.
    /// With motion switched off nothing reveals, so nothing needs protecting from a marker that
    /// has not closed yet — and a gate whose give-up clock is reset by every arrival can never
    /// expire, which would leave the row cut at its last unmatched bracket for the rest of the turn.
    /// `markdown` is false for a row that streams code, which the gate must not read as prose.
    func renderable(row: String, _ source: String, sealed: Bool, markdown: Bool) -> String {
        guard RepeatingMotion.allowed, CascadeBudget.reveals else { return source }
        return live.renderable(row: row, source, sealed: sealed, markdown: markdown, at: Self.now)
    }

    /// One frame's arithmetic without the display's clock, so the reveal can be checked without a
    /// mapped window to serve frames.
    @discardableResult
    func advance(to time: Double) -> Bool { live.advance(to: time) }

    /// Paints one frame into the label the live row keeps its words in. The markup was converted
    /// and parsed when the stream last moved, so a frame is a reveal edge and twenty-six colours
    /// rather than a markdown parse. The label is a reveal label: the shim sets its text and
    /// attributes only when an arrival changes them, and a frame stores the edge and the wave and
    /// asks for a redraw, so the label's own drawing is clipped to the words already written and
    /// the wave's clusters are drawn by hand from the layout's own glyphs. No frame lays the
    /// paragraph out again, whatever its length.
    ///
    /// Returns whether the words actually landed. The pane hands the widget over to the wave and
    /// stops diffing it — the whole point of painting in place is that the row is not rebuilt for
    /// every token — so a frame that quietly painted nothing does not leave the row a token behind,
    /// it leaves it wrong for the rest of the turn with nobody watching. A false here is the pane's
    /// cue to take the row back.
    @discardableResult
    func paint(_ label: UnsafeMutablePointer<GtkWidget>) -> Bool {
        guard !markup.isEmpty else { return false }
        let palette = MatrixTheme.palette
        let edge = CascadeTint.edge(for: palette, ultracode: ultracode, phase: live.phase)
        let spark = CascadeTint.spark(for: palette, edge: edge)
        let span = StreamCascade.span
        let inks = CascadeTint.Inks(settled: palette.text, edge: edge, spark: spark)
        if rgb.count != span {
            rgb = [UInt32](repeating: 0, count: span)
            alpha = [UInt16](repeating: 65535, count: span)
        }
        for distance in 0..<span {
            let painted = CascadeTint.paint(live.sample(distance: distance), inks: inks)
            rgb[distance] = painted.rgb
            alpha[distance] = painted.alpha
        }
        let shown = live.revealed
        if handedLabel == label, handedArrival == arrival,
            tailscode_label_reveal_frame(label, arrival, Int32(shown), Int32(span), &rgb, &alpha) >= 0
        {
            live.lands(shown, at: Self.now)
            return true
        }
        let landed = markup.withUnsafeBufferPointer { bytes in
            tailscode_label_reveal(
                label, holder, bytes.baseAddress, Int32(shown), Int32(span), &rgb, &alpha) >= 0
        }
        if landed {
            tailscode_label_reveal_revision(label, arrival)
            handedLabel = label
            handedArrival = arrival
            live.lands(shown, at: Self.now)
        }
        return landed
    }

    /// Hands the whole row back, unpaced and untinted — what a row that is no longer live must
    /// look like, and what a client with reduced motion sees from the start. Returns whether the
    /// row is now whole, so a repair that could not be made is not mistaken for one that was.
    @discardableResult
    func settle(_ label: UnsafeMutablePointer<GtkWidget>, markup: String) -> Bool {
        tailscode_label_reveal(label, nil, markup, -1, 0, nil, nil) >= 0
    }

    /// The wave's second clock, and the reason a stuck answer cannot outlive its turn.
    ///
    /// The reveal moves on the display's clock, and the display's clock is not this app's to
    /// promise: a compositor stops sending frames to a window nobody is looking at, and a frame
    /// that runs long starves whatever is under it. Either way the reveal simply stops, and a row
    /// that stopped being revealed is a row holding half a sentence with nothing coming to finish
    /// it — the settle it is waiting for rides on the same main loop that just stopped delivering.
    /// So the wave also keeps a timeout, which no frame clock can take down: a reveal that still
    /// owes text and has not moved for three looks is given up and the row handed over whole.
    private func watch() {
        guard !watching else { return }
        watching = true
        look()
    }

    private func look() {
        Gtk.after(Self.watchInterval) { [weak self] in
            guard let self, self.watching else { return }
            guard self.live.isActive else {
                self.watching = false
                return
            }
            guard CascadeBudget.reveals, !self.live.stalled(at: Self.now) else {
                self.watching = false
                self.onStalled?()
                return
            }
            self.look()
        }
    }

    /// The widget driving the clock is referenced for as long as a tick is installed. A pane can
    /// be torn down between frames, and removing a callback from a freed widget is a crash rather
    /// than a dropped frame.
    private func start(on clock: UnsafeMutablePointer<GtkWidget>?) {
        guard tick == 0, let clock else { return }
        g_object_ref(UnsafeMutableRawPointer(clock))
        clockWidget = clock
        let box = Unmanaged.passUnretained(self).toOpaque()
        tick = UInt(
            tailscode_add_tick(
                clock,
                { raw in
                    guard let raw else { return }
                    let painter = Unmanaged<CascadePainter>.fromOpaque(raw).takeUnretainedValue()
                    painter.step()
                }, box))
    }

    /// Whether this display tick is one the row owes a frame on, by what Core says the row is
    /// doing: a row at rest owes none, a band finishing its pass moves at the activity tempo like
    /// every other mark, and words being put on the page go at the display's own rate while the
    /// window is calm — a renderer is not a mark — and at the governor's cap once it is not.
    private func owesFrame(at now: Double) -> Bool {
        switch live.tempo {
        case .stopped:
            return false
        case .activity:
            return CascadeBudget.budget.tickCap > 0
                && ActivityTuning.wantsFrame(
                    at: now, lastDrawn: lastStep,
                    rate: min(ActivityTuning.frameRate, CascadeBudget.budget.tickCap))
        case .display:
            if let rate = Self.rateOverride {
                return ActivityTuning.wantsFrame(at: now, lastDrawn: lastStep, rate: rate)
            }
            return CascadeBudget.level == .calm
                ? CascadeBudget.budget.tickCap > 0
                : CascadeBudget.wantsStep(at: now, lastStep: lastStep)
        }
    }

    /// `TAILSCODE_REVEAL_RATE=30` caps the written-not-pasted reveal at that many frames a second,
    /// for a harness measuring what a frame costs rather than what the display could draw.
    private static let rateOverride: Double? =
        ProcessInfo.processInfo.environment["TAILSCODE_REVEAL_RATE"].flatMap(Double.init)

    private func step() {
        let now = Self.now
        guard live.isActive else {
            stop()
            return
        }
        guard owesFrame(at: now) else {
            if live.tempo == .stopped { stop() }
            return
        }
        lastStep = now
        guard live.advance(to: now) else {
            if live.tempo == .stopped { stop() }
            return
        }
        onFrame?()
        if !live.isActive || live.tempo == .stopped { stop() }
    }

    private func stop() {
        guard let clockWidget else {
            tick = 0
            return
        }
        if tick != 0 { tailscode_remove_tick(clockWidget, guint(tick)) }
        tick = 0
        g_object_unref(UnsafeMutableRawPointer(clockWidget))
        self.clockWidget = nil
    }

    deinit { stop() }
}

/// New rows do not blink into existence. A tool call, the picture it read and the sentence after
/// it arrive together, and landing them all on the same frame reads as the transcript jumping;
/// landing them a beat apart, in order, reads as it growing. Same easing as everything else, so
/// the whole product moves with one hand.
/// A fade is owned by the widget it is running on, and a widget can be rebuilt halfway through
/// one. The row's value changes — a tool call reaches its result, a thought counts itself up —
/// and the pane makes a new widget for it; the old fade then keeps running on a detached widget
/// until it notices it has no parent, while the replacement is drawn at full opacity because its
/// key has already been seen. The row pops. So every run is registered against its widget, a
/// superseded run stops at its next frame, and the pane can read where a fade had got to and hand
/// that opacity to the widget replacing it.
enum CascadeEntrance {
    /// How long one fade takes, from wherever it starts to full strength.
    static let duration = 0.22
    private nonisolated(unsafe) static var runs: [UInt: Int] = [:]
    private nonisolated(unsafe) static var lastRun = 0

    /// One fade on its widget's own frame clock: the opacity is read from the time elapsed rather
    /// than counted in steps, so a slow frame is a frame further along the curve and never a
    /// stutter, and the fade lands on the compositor's beat at any refresh rate.
    private final class Run: @unchecked Sendable {
        let bits: UInt
        let run: Int
        let startsAt: Double
        let from: Double
        let onFinish: (@Sendable () -> Void)?

        init(bits: UInt, run: Int, startsAt: Double, from: Double, onFinish: (@Sendable () -> Void)?) {
            self.bits = bits
            self.run = run
            self.startsAt = startsAt
            self.from = from
            self.onFinish = onFinish
        }
    }

    /// The widget's clock holds the run for the length of the fade and lets go of it at the end, so
    /// a row diffed away mid-animation takes its clock with it rather than leaving a timeout holding
    /// a raw pointer into a freed widget.
    ///
    /// `delay` is seconds from now, decided by the pane against its own clock rather than by a
    /// position in one batch. `opacity` is where the fade starts, which is zero for a row nobody
    /// has seen and wherever the previous widget had got to for one being handed over.
    static func animate(
        _ widget: UnsafeMutablePointer<GtkWidget>, delay: Double, from opacity: Double = 0,
        onFinish: (@Sendable () -> Void)? = nil
    ) {
        guard RepeatingMotion.allowed else {
            onFinish?()
            return
        }
        gtk_widget_set_opacity(widget, opacity)
        let bits = UInt(bitPattern: widget)
        lastRun += 1
        let run = Run(
            bits: bits, run: lastRun, startsAt: CascadePainter.now + max(0, delay),
            from: min(max(opacity, 0), 1), onFinish: onFinish)
        runs[bits] = run.run
        _ = Gtk.releaseInstalled
        _ = tailscode_add_owned_tick(
            widget,
            { raw in
                guard let raw else { return 0 }
                return CascadeEntrance.step(Unmanaged<Run>.fromOpaque(raw).takeUnretainedValue())
                    ? 1 : 0
            }, Unmanaged.passRetained(run).toOpaque())
    }

    /// Stops the fade running on a widget the pane is about to throw away. The run ends on its
    /// next frame, which is why the widget stays alive long enough to be read.
    static func cancel(_ bits: UInt) {
        runs[bits] = nil
    }

    /// One frame of a fade; false once it is over.
    private static func step(_ run: Run) -> Bool {
        guard runs[run.bits] == run.run,
            let raw = UnsafeMutableRawPointer(bitPattern: run.bits)
        else { return false }
        let widget = raw.assumingMemoryBound(to: GtkWidget.self)
        let now = CascadePainter.now
        guard now >= run.startsAt else { return true }
        let elapsed = (now - run.startsAt) / duration
        let start = startingProgress(for: run.from)
        let progress = min(1, start + elapsed * (1 - start))
        guard progress < 1, gtk_widget_get_parent(widget) != nil else {
            gtk_widget_set_opacity(widget, 1)
            runs[run.bits] = nil
            run.onFinish?()
            return false
        }
        gtk_widget_set_opacity(widget, StreamCascade.ease(progress))
        return true
    }

    /// How far along the curve a fade already showing this much of the row is, so a handover
    /// continues the curve instead of restarting it. The inverse of ``StreamCascade/ease(_:)``.
    private static func startingProgress(for opacity: Double) -> Double {
        guard opacity > 0 else { return 0 }
        return 1 - pow(1 - min(opacity, 1), 1.0 / 3.0)
    }
}
