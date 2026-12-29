import AppKit
import MidgarCore
import TailscodeCore

extension ActivityTone {
    /// The same four meanings the phone and the GTK desk resolve, in this window's palette.
    var color: NSColor {
        switch self {
        case .live: return MacTheme.Color.success
        case .attention: return MacTheme.Color.warning
        case .danger: return MacTheme.Color.danger
        case .quiet: return MacTheme.Color.tertiaryLabel
        }
    }
}

extension CAFrameRateRange {
    /// The one rate everything in this window that keeps moving asks its display for.
    ///
    /// It comes from `ActivityTuning`, because a client that names its own
    /// is a client that can disagree with the other two desks about how fast a live thing looks
    /// live. It is written once here rather than built at each clock, so a link this app steps by
    /// hand and an animation the render server steps for it cannot end up keeping two tempos — and
    /// a harness can read the same numbers a clock is given without a window to watch them in.
    static var activityTempo: CAFrameRateRange {
        .single(Float(ActivityTuning.frameRate))
    }
}

extension CADisplayLink {
    /// Pins a clock this client drives by hand to the one tempo every mark in the app moves at.
    ///
    /// A mark's arithmetic reads absolute time, so the compositor is free to hand it fewer frames
    /// under load and it stays in phase — but a link left at the panel's own rate redraws a swell
    /// measured in seconds up to a hundred and twenty times a second for light no eye can tell
    /// apart, and two marks in one window would keep two different tempos.
    func runAtActivityTempo() {
        preferredFrameRateRange = .activityTempo
    }
}

extension CAAnimation {
    /// Pins motion the render server keeps on this client's behalf to that same tempo.
    ///
    /// A repeating layer animation is handed over once and then drawn at whatever the panel offers
    /// for as long as it lasts, which on a display this desk drives is up to a hundred and twenty
    /// frames a second of a swell measured in seconds — beside marks that are drawing thirty. Only
    /// motion that never ends on its own asks for this: a transition is over before an eye could
    /// read a rate off it, and holding one back would cost it its smoothness and buy nothing.
    func runAtActivityTempo() {
        preferredFrameRateRange = .activityTempo
    }
}

extension CALayer {
    /// Lays a repeating animation on this layer, or leaves the layer perfectly still when the desk
    /// has asked for less movement. Every motion in this client that never ends on its own takes
    /// this road, and nothing else may add one.
    ///
    /// Motion that never ends is up for exactly as long as the thing it stands for — a step with no
    /// progress to report, a power that is switched on — which makes it the thing on the screen a
    /// reader ends up watching longest, and so the last place movement may go on running under a
    /// setting that asks for none. A guard read once where the animation is handed over cannot
    /// answer that question, because the question stays open for as long as the lap does: a desk
    /// that asks for less motion halfway through a conversation keeps the ring it just switched
    /// off, and one that allows movement back is never given it. So the decision is one call, made
    /// every time the motion is laid on and again whenever
    /// `NSWorkspace.accessibilityDisplayOptionsDidChangeNotification` says the answer may have
    /// changed — every caller pairs this with that observer, and the pairing is what makes the
    /// answer current rather than remembered.
    ///
    /// What the movement means is the vocabulary's to say rather than this client's: `meaning` is
    /// the `ActivityMotion` it stands for — work breathes, something being turned over sweeps — and
    /// `honoring(reduceMotion:)` is where reduced motion is already decided for every mark in the
    /// window, so nothing here can end up disagreeing with the badge in the row beside it. Reduced
    /// motion drops the movement and nothing else: the shape stays exactly where it is, fully lit,
    /// still saying what it was saying.
    ///
    /// The old lap always comes off first, so a view that returns to the window or a desk that
    /// changes its mind mid-wait lays one on rather than a second on top of it.
    @MainActor func setRepeatingMotion(
        _ animation: CAAnimation, forKey key: String, meaning: ActivityMotion = .working
    ) {
        removeAnimation(forKey: key)
        guard meaning.honoring(reduceMotion: !ActivityPulse.motionAllowed).isAnimated else {
            return
        }
        animation.runAtActivityTempo()
        add(animation, forKey: key)
    }
}

/// A hand on any view: it holds the state's motion and applies it to whatever the view shows.
///
/// Light and turning are laid on the view's layer and kept by the render server, so a row breathing
/// in the list costs the app nothing per frame: the swell is the vocabulary's own arithmetic
/// (`ActivityMotion.intensity`), sampled over one period and anchored to the most recent whole
/// period of absolute time, so a segment that appears mid-turn arrives already in time with the row
/// that has been breathing since the turn began, and every mark on the screen breathes as one hand.
/// A symbol that sweeps turns its layer rather than its frame — turning a frame made AppKit draw
/// the symbol again on every frame of every turn, which was most of what an idle window spent.
/// Only the one leading glyph of a text mark that sweeps is a frame the app itself has to change,
/// so only that keeps a display link, on the view's own display; its four frames are the same
/// width, and nothing here re-measures.
@MainActor
final class ActivityPulse {
    private weak var view: NSView?
    private var motion: ActivityMotion = .still
    private var cycle: [String] = []
    private var lastFrame = ""
    private var icon: ActivityIcon?
    private let onFrame: ((String) -> Void)?
    /// The view that turns while the state sweeps, for a mark that draws a picture rather than a
    /// cycle of glyphs. It is framed by hand inside its mark, and its layer turns about its centre.
    weak var turning: NSView?

    private static let lightKey = "pulse.light"
    private static let turnKey = "pulse.turn"

    init(view: NSView, onFrame: ((String) -> Void)? = nil) {
        self.view = view
        self.onFrame = onFrame
        NSWorkspace.shared.notificationCenter.addObserver(
            self, selector: #selector(motionPreferenceChanged),
            name: NSWorkspace.accessibilityDisplayOptionsDidChangeNotification, object: nil)
    }

    /// A mark already breathing has no reason to re-apply the state it is already wearing, so a
    /// desk that asks for less motion mid-turn would otherwise be honoured only by marks built
    /// after the switch. The icon is dropped and handed straight back, which is the one way past
    /// that guard and retakes the still-or-animated decision with the new answer.
    @objc private func motionPreferenceChanged() {
        let held = icon
        icon = nil
        apply(held)
    }

    /// Whether the desk wants motion. Read per state rather than per frame; a Mac that has asked
    /// for less motion still gets the symbol, the word and the colour — and so does a window shedding
    /// load at strained or above, where nothing moves (`MotionBudget`).
    static var motionAllowed: Bool {
        MotionBudget.animationAllowed
    }

    /// Re-applying the state a view is already wearing is a no-op: the band re-renders every
    /// second while a turn runs, and laying the motion on again each time is how a swell turns
    /// into a stutter.
    func apply(_ icon: ActivityIcon?) {
        guard icon != self.icon else { return }
        self.icon = icon
        guard let icon else {
            stop()
            motion = .still
            cycle = []
            return
        }
        motion = icon.motion.honoring(reduceMotion: !Self.motionAllowed)
        cycle = icon.cycle
        lastFrame = ""
        start()
    }

    func stop() {
        MarkClock.shared.unregister(self)
        view?.layer?.removeAnimation(forKey: Self.lightKey)
        turning?.layer?.removeAnimation(forKey: Self.turnKey)
        view?.alphaValue = 1
    }

    /// Whether anything is moving, for a harness that proves a settled mark holds still.
    var isMoving: Bool {
        MarkClock.shared.holds(self) || view?.layer?.animation(forKey: Self.lightKey) != nil
            || turning?.layer?.animation(forKey: Self.turnKey) != nil
    }

    private func start() {
        stop()
        guard motion.isAnimated, let view, view.window != nil else { return }
        let now = CACurrentMediaTime()
        switch motion {
        case .breath(let pulse), .heartbeat(let pulse):
            view.wantsLayer = true
            guard let layer = view.layer else { return }
            layer.setRepeatingMotion(
                light(period: pulse.period, samples: 64, from: now, on: layer),
                forKey: Self.lightKey, meaning: motion)
        case .sweep(let period):
            if let turning {
                turning.wantsLayer = true
                recenter()
                if let layer = turning.layer {
                    layer.setRepeatingMotion(
                        turn(period: period, from: now, on: layer), forKey: Self.turnKey,
                        meaning: motion)
                }
            }
            if onFrame != nil, !cycle.isEmpty { MarkClock.shared.register(self) }
        case .still, .hourglass:
            break
        }
    }

    /// One period of the swell, sampled from the vocabulary's own arithmetic and begun at the most
    /// recent whole period of absolute time, which is what keeps every mark in phase.
    private func light(period: TimeInterval, samples: Int, from now: CFTimeInterval, on layer: CALayer)
        -> CAKeyframeAnimation
    {
        let origin = (now / period).rounded(.down) * period
        let lap = CAKeyframeAnimation(keyPath: "opacity")
        lap.values = (0...samples).map {
            NSNumber(value: motion.intensity(at: origin + period * Double($0) / Double(samples)))
        }
        lap.keyTimes = (0...samples).map { NSNumber(value: Double($0) / Double(samples)) }
        lap.calculationMode = .linear
        lap.duration = period
        lap.repeatCount = .infinity
        lap.beginTime = layer.convertTime(origin, from: nil)
        return lap
    }

    /// One whole turn a period, clockwise, begun where every other turning mark's turn begins.
    private func turn(period: TimeInterval, from now: CFTimeInterval, on layer: CALayer)
        -> CABasicAnimation
    {
        let origin = (now / period).rounded(.down) * period
        let lap = CABasicAnimation(keyPath: "transform.rotation.z")
        lap.preferredFrameRateRange = MidgarFrameRate.drift.range()
        lap.fromValue = 0
        lap.toValue = -2 * Double.pi
        lap.timingFunction = CAMediaTimingFunction(name: .linear)
        lap.duration = period
        lap.repeatCount = .infinity
        lap.beginTime = layer.convertTime(origin, from: nil)
        return lap
    }

    /// Puts the turning layer's pivot back at its centre. AppKit returns a view's anchor to its
    /// corner whenever it frames the view again, and a symbol turning about its corner orbits.
    func recenter() {
        guard let turning, let layer = turning.layer else { return }
        layer.anchorPoint = CGPoint(x: 0.5, y: 0.5)
        layer.position = CGPoint(x: turning.frame.midX, y: turning.frame.midY)
    }

    /// Called when the view lands in or leaves a window: a badge on a scrolled-away row keeps no
    /// motion running, and one scrolled back into view picks the swell up where everything else is.
    func windowChanged() {
        guard motion.isAnimated else { return }
        view?.window == nil ? stop() : start()
    }

    /// One frame of the sweep at `time`, for the shared clock: nothing for a mark whose view has
    /// left its window, and the answer to whether anybody can see this one, so the clock can rest
    /// when nobody can.
    fileprivate func advance(at time: CFTimeInterval) -> Bool {
        guard let view, view.window != nil else {
            stop()
            return false
        }
        guard DisplayGate.allows(view) else { return false }
        if let frame = motion.frame(at: time, of: cycle), frame != lastFrame {
            lastFrame = frame
            onFrame?(frame)
        }
        return true
    }
}

/// The one display link every sweeping text mark in the app shares.
///
/// A mark that sweeps is a single glyph of a cycle, and its glyphs are all one advance wide, so a
/// frame changes a character and measures nothing. Each mark used to hold a link of its own, so a
/// transcript of forty running tool calls held forty clocks; they step together on one, at the
/// activity tempo, held weakly so a mark that is gone is gone from the clock, and the link rests
/// whenever no mark is in a window anybody can see and wakes when one can be.
@MainActor
final class MarkClock: NSObject {
    static let shared = MarkClock()

    private let pulses = NSHashTable<ActivityPulse>.weakObjects()
    private var link: CADisplayLink?

    override private init() {
        super.init()
        let center = NotificationCenter.default
        for name in [
            NSApplication.didBecomeActiveNotification, NSApplication.didUnhideNotification,
            NSWindow.didChangeOcclusionStateNotification, NSWindow.didDeminiaturizeNotification,
        ] {
            center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainThread.call { self?.wake() }
            }
        }
    }

    func register(_ pulse: ActivityPulse) {
        pulses.add(pulse)
        wake()
    }

    func unregister(_ pulse: ActivityPulse) {
        pulses.remove(pulse)
        guard pulses.allObjects.isEmpty else { return }
        link?.invalidate()
        link = nil
    }

    func holds(_ pulse: ActivityPulse) -> Bool { pulses.contains(pulse) }

    /// Whether the clock exists and is stepping, for the harness that proves a settled window owns
    /// none.
    var isRunning: Bool { link.map { !$0.isPaused } ?? false }

    var count: Int { pulses.allObjects.count }

    private func wake() {
        guard !pulses.allObjects.isEmpty else { return }
        if let link {
            link.isPaused = false
            return
        }
        guard let screen = NSScreen.main else { return }
        let made = screen.displayLink(target: self, selector: #selector(step(_:)))
        made.runAtActivityTempo()
        made.add(to: .main, forMode: .common)
        link = made
    }

    @objc private func step(_ link: CADisplayLink) {
        let marks = pulses.allObjects
        guard !marks.isEmpty else {
            link.invalidate()
            self.link = nil
            return
        }
        var anySeen = false
        for mark in marks where mark.advance(at: link.timestamp) { anySeen = true }
        if !anySeen { link.isPaused = true }
    }
}

/// A transcript row's one-glyph mark, which starts its own clock when it lands in a window.
///
/// Rows are built before they are added to anything, so a mark that only started at build time
/// would never move; and a row removed from the transcript takes its clock with it, because the
/// pulse stops the moment it finds itself outside a window.
@MainActor
final class ActivityMarkLabel: NSTextField {
    private lazy var pulse = ActivityPulse(view: self) { [weak self] frame in
        self?.stringValue = frame
    }
    /// The state this mark is wearing, for a harness that has to prove a claim about it rather than
    /// watch it: whether a settled state is actually still is the one thing no screenshot can tell
    /// from a sweep caught mid-frame, and it is exactly what a card that never stopped got wrong.
    private(set) var icon: ActivityIcon?

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        isEditable = false
        isSelectable = false
        isBordered = false
        drawsBackground = false
        lineBreakMode = .byTruncatingTail
        translatesAutoresizingMaskIntoConstraints = false
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    func mark(_ icon: ActivityIcon?) {
        self.icon = icon
        pulse.apply(icon)
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        pulse.windowChanged()
    }
}

/// The state's own symbol, moving the way that state means: a terminal while a shell runs, a
/// raised hand while the turn waits on you, an unmoving triangle when it failed.
@MainActor
final class ActivityBadgeView: NSView {
    /// The symbol lives in a frame-positioned holder rather than a constrained one, because a
    /// sweeping state turns the holder's layer about its centre, and autolayout placing the thing
    /// that turns would move the pivot out from under it on its next pass.
    private let holder = NSView()
    private let imageView = NSImageView()
    private var hourglass: HourglassView?
    private lazy var pulse = ActivityPulse(view: holder)
    /// The symbol's size, settable because a badge lives in a recycled cell: the only chance it
    /// gets to follow a step of the type scale is the row configuring it again.
    var pointSize: CGFloat {
        didSet {
            guard pointSize != oldValue else { return }
            invalidateIntrinsicContentSize()
            apply()
        }
    }

    var activity: ActivityKind? {
        didSet {
            guard activity != oldValue else { return }
            show(activity?.icon, spoken: activity?.spoken)
        }
    }

    /// For a surface whose state is an icon rather than a named kind — a workflow agent, which
    /// turns while it is out and ticks when it is done.
    func show(_ icon: ActivityIcon?, spoken: String?) {
        guard icon != self.icon else { return }
        self.icon = icon
        self.spoken = spoken
        apply()
    }

    /// The state this badge is wearing, readable for the same reason ``ActivityMarkLabel``'s is:
    /// whether a mark moves, and at whose tempo, is the one thing a picture of the window cannot
    /// carry, so a harness proves it off the badge rather than by watching it.
    private(set) var icon: ActivityIcon?
    private var spoken: String?

    /// Overrides the tone's colour, for a badge standing on a ground of that colour.
    var overrideColor: NSColor? {
        didSet {
            imageView.contentTintColor = overrideColor ?? icon?.tone.color
            hourglass?.color = overrideColor ?? icon?.tone.color ?? MacTheme.Color.label
        }
    }

    /// Whether the badge is moving at all, and what its symbol's layer is carrying — for a harness
    /// that proves the motion is the render server's rather than a clock of the app's own.
    var isMoving: Bool { pulse.isMoving || hourglass?.isRunning == true }
    var symbolLayer: CALayer? { holder.layer }

    init(pointSize: CGFloat = 11) {
        self.pointSize = pointSize
        super.init(frame: .zero)
        wantsLayer = true
        imageView.imageScaling = .scaleProportionallyDown
        holder.wantsLayer = true
        holder.addSubview(imageView)
        addSubview(holder)
        pulse.turning = holder
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    override var intrinsicContentSize: NSSize {
        NSSize(width: pointSize + 5, height: pointSize + 5)
    }

    override func layout() {
        super.layout()
        holder.frame = bounds
        imageView.frame = holder.bounds
        hourglass?.frame = holder.bounds
        pulse.recenter()
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        pulse.windowChanged()
    }

    private func apply() {
        guard let icon else {
            imageView.image = nil
            turnHourglass(nil)
            isHidden = true
            pulse.apply(nil)
            setAccessibilityElement(false)
            return
        }
        isHidden = false
        let configuration = NSImage.SymbolConfiguration(pointSize: pointSize, weight: .semibold)
        let isHourglass = icon.symbol == Hourglass.symbol
        imageView.image = isHourglass
            ? nil
            : NSImage(systemSymbolName: icon.symbol, accessibilityDescription: nil)?
                .withSymbolConfiguration(configuration)
        turnHourglass(isHourglass ? icon : nil)
        imageView.contentTintColor = overrideColor ?? icon.tone.color
        setAccessibilityElement(true)
        setAccessibilityRole(.image)
        setAccessibilityLabel(spoken)
        pulse.apply(icon)
    }

    /// Stands the drawn hourglass in the symbol's place, made the first time a badge needs one.
    private func turnHourglass(_ icon: ActivityIcon?) {
        guard let icon else {
            hourglass?.isHidden = true
            hourglass?.runs = false
            return
        }
        let mark = hourglass ?? HourglassView(side: pointSize + 5)
        if hourglass == nil {
            hourglass = mark
            mark.translatesAutoresizingMaskIntoConstraints = true
            mark.frame = holder.bounds
            holder.addSubview(mark)
        }
        mark.isHidden = false
        mark.color = overrideColor ?? icon.tone.color
        mark.runs = icon.motion.isAnimated
    }
}

/// The one bar a transcript is allowed: a step with no progress to report, sweeping at the tempo
/// every other mark in the window keeps.
///
/// AppKit's own indeterminate `NSProgressIndicator` is drawn by the system at a rate this app has
/// no say in — one more tempo in a transcript that already has one, two rows from a badge counting
/// thirty. The sweep is therefore this client's: a fill travelling the track on a repeating layer
/// animation pinned to `ActivityTuning.frameRate`, so a compaction that runs for two minutes moves
/// at the speed the mark beside it breathes at. Nothing here changes a size layout depends on; the
/// travel is a transform, which the compositor applies without a pass.
///
/// Reduced motion drops the travel and fills the track instead, because the bar's whole job is to
/// say the step is still running and an empty track would read as a step that never started.
@MainActor
final class ActivitySweepBar: NSView {
    private let fill = CALayer()
    private let tint: NSColor
    private var laidOutWidth: CGFloat = 0

    /// The travel this bar was handed, for a harness that has to prove the claim rather than watch
    /// it: whether it is moving at all, and at what tempo. A screenshot cannot tell thirty frames a
    /// second from sixty, and the rate a repeating animation was given is exactly the fact that
    /// went missing everywhere a client drew motion the vocabulary had not set.
    var travel: CAAnimation? { fill.animation(forKey: Self.key) }

    private static let key = "sweep"
    private static let thickness: CGFloat = 4
    private static let lap: TimeInterval = 1.4
    /// How much of the track the fill covers. Wide enough to read as a body moving rather than a
    /// dot, narrow enough that the track it leaves behind still says the length is unknown.
    private static let share: CGFloat = 0.3

    init(tint: NSColor) {
        self.tint = tint
        super.init(frame: .zero)
        wantsLayer = true
        layer?.masksToBounds = true
        fill.cornerRadius = Self.thickness / 2
        layer?.addSublayer(fill)
        ink()
        NSWorkspace.shared.notificationCenter.addObserver(
            self, selector: #selector(motionPreferenceChanged),
            name: NSWorkspace.accessibilityDisplayOptionsDidChangeNotification, object: nil)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    override var intrinsicContentSize: NSSize {
        NSSize(width: NSView.noIntrinsicMetric, height: Self.thickness)
    }

    override func layout() {
        super.layout()
        layer?.cornerRadius = min(bounds.height, Self.thickness) / 2
        guard needsTravel else { return }
        laidOutWidth = bounds.width
        apply()
    }

    /// Whether this layout pass has to lay the travel on again: an animation is measured against
    /// the width it was written for, and one that went missing while the card was off screen would
    /// leave the bar sitting still over a step that is still running.
    private var needsTravel: Bool {
        bounds.width != laidOutWidth || (travel == nil && ActivityPulse.motionAllowed)
    }

    /// A card scrolled out of the transcript takes its clock with it, and one built before it is
    /// added to anything picks the travel up when it lands.
    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        ink()
        apply()
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        ink()
    }

    /// Retakes the still-or-travelling decision when the desk changes its mind mid-step, because
    /// dropping the movement is the whole of what reduced motion asks for and a bar that read the
    /// setting once would keep sweeping until the card it sits on was rebuilt.
    @objc private func motionPreferenceChanged() {
        apply()
    }

    /// A `CGColor` is a resolved colour rather than a dynamic one, so both inks are taken inside
    /// this view's own drawing appearance and taken again whenever that changes — a track mixed
    /// against the wrong side of light and dark would otherwise sit there until the card was built
    /// again.
    private func ink() {
        effectiveAppearance.performAsCurrentDrawingAppearance {
            layer?.backgroundColor = MacTheme.Color.separator.cgColor
            fill.backgroundColor = tint.cgColor
        }
    }

    private func apply() {
        fill.removeAnimation(forKey: Self.key)
        guard window != nil, bounds.width > 0 else { return }
        let width = ActivityPulse.motionAllowed ? max(bounds.width * Self.share, 1) : bounds.width
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        fill.frame = NSRect(x: 0, y: 0, width: width, height: bounds.height)
        CATransaction.commit()
        travel(across: width)
    }

    /// The travel itself, laid on apart from the shape it moves in, so what a desk that asked for
    /// less motion is left with is the filled track rather than a short stripe sitting still on an
    /// empty one.
    ///
    /// Whether it moves at all is `setRepeatingMotion`'s to answer rather than this bar's: a step
    /// reporting no progress is this window's literal case of `ActivityMotion.turning`, something
    /// being turned over while it says nothing about how far it has got. The answer is taken again
    /// every time the desk changes its mind, never once where the lap happens to be written.
    private func travel(across width: CGFloat) {
        let slide = CABasicAnimation(keyPath: "transform.translation.x")
        slide.fromValue = -width
        slide.toValue = bounds.width
        slide.duration = Self.lap
        slide.repeatCount = .infinity
        slide.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
        fill.setRepeatingMotion(slide, forKey: Self.key, meaning: .turning)
    }
}
