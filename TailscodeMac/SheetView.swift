import AppKit
import MidgarCore
import TailscodeCore

/// A sheet's overlay, installed as the topmost subview of a Tailscode window's content: a scrim that
/// takes presses, and above it the sheet — an opaque canvas with its own rounded top corners that rises
/// from the bottom edge. The sheet is content, never material: the scrim is a plain black dim and the
/// canvas is either the transcript's own or, for a viewer, the lights-down neutral a picture is judged
/// on. It knows nothing of what it holds: a content view and a 44-point toolbar row are handed to it, and
/// the Studio and the media viewer are two instances of the same host.
///
/// The motion is one timeline over three layer properties — the sheet's translation, the sheet's
/// opacity and the scrim's opacity — computed from Core's `StudioSheetMotion`. The content is laid out
/// at the sheet's final size before the motion starts and nothing inside is touched while it runs, so no
/// frame inside the sheet is re-laid-out and a live layer keeps its contents.
@MainActor
class SheetView: NSView {
    var onScrimPress: (() -> Void)?

    private(set) weak var host: NSWindow?
    private(set) var presence: Double = 0
    private(set) var sheetContent: NSView
    private(set) var sheetToolbar: NSView

    /// How many sheets stand beneath this one. The stack sets it; the frame, which sits
    /// `StudioSheetMetrics.stackInset` further in for each level, and the part of the window the scrim
    /// darkens both follow it.
    var depth = 0 {
        didSet {
            guard depth != oldValue else { return }
            needsLayout = true
        }
    }

    private let lightsDown: Bool
    private let scrim = SheetScrim()
    private let carrier = SheetCarrier()
    private let body = SheetCanvas()
    private let face = SheetCanvas()
    private let edgeShadow = CALayer()
    private let edge = SheetEdge()
    private var token = 0
    private var reduced = false
    private var leaving = false
    private(set) var isParked = false
    private let flight = FlightPictureView()
    private var flightPlan: FlightPictureView.Plan?

    /// How a sheet comes and goes: rising from below the window as the Studio does, or in place,
    /// where it only fades while a picture is flown over it (`PictureFlight`). A sheet that is
    /// there at once stands where it rests from its first frame and leaves as a risen one does: it
    /// is a list somebody pressed for, and the way up was time in which it could not be read.
    enum Arrival {
        case rise
        case inPlace
        case atOnce
    }

    /// Chosen by the owner before a show or a dismissal; a sheet rises unless told otherwise.
    var arrival: Arrival = .rise
    /// How long an in-place sheet takes to come and to go.
    var inPlaceSpans: (arriving: Double, leaving: Double) = (
        PictureFlight.openDuration, PictureFlight.closeDuration
    )
    private var observers: [NSObjectProtocol] = []
    private var layoutObservation: NSKeyValueObservation?
    private var hiddenBehind: [(view: NSView, wasHidden: Bool)] = []
    private var keyLoopWasAutomatic = true
    /// Whether the sheet is there for a hand: not while it leaves, and not while it only stands by.
    private(set) var interactive = true
    private let dialogName: String

    init(content: NSView, toolbar: NSView, dialogName: String, closeLabel: String, lightsDown: Bool = false) {
        sheetContent = content
        sheetToolbar = toolbar
        self.dialogName = dialogName
        self.lightsDown = lightsDown
        super.init(frame: .zero)
        wantsLayer = true
        scrim.wantsLayer = true
        scrim.onPress = { [weak self] in self?.onScrimPress?() }
        scrim.setAccessibilityLabel(closeLabel)
        scrim.setAccessibilityRole(.button)
        carrier.wantsLayer = true
        body.wantsLayer = true
        face.wantsLayer = true
        face.layer?.masksToBounds = true
        face.layer?.cornerRadius = CGFloat(StudioSheetMetrics.cornerRadius)
        edgeShadow.cornerRadius = CGFloat(StudioSheetMetrics.cornerRadius)
        edgeShadow.shadowRadius = CGFloat(StudioSheetMotion.edgeShadowBlur) / 2
        edgeShadow.shadowOpacity = Float(StudioSheetMotion.edgeShadowAlpha)
        edgeShadow.shadowColor = NSColor.black.cgColor
        if lightsDown { body.appearance = NSAppearance(named: .darkAqua) }
        addSubview(scrim)
        addSubview(carrier)
        addSubview(flight)
        carrier.addSubview(body)
        body.layer?.insertSublayer(edgeShadow, at: 0)
        body.addSubview(face)
        face.addSubview(toolbar)
        face.addSubview(content)
        body.addSubview(edge)
        body.setAccessibilityElement(true)
        body.setAccessibilityRole(.group)
        body.setAccessibilityLabel(dialogName)
        body.setAccessibilityModal(true)
        applyFlipping()
        restyle()
        apply(presence: 0)
        NotificationCenter.default.addObserver(
            self, selector: #selector(themeChanged), name: MacTheme.Chrome.didRepaint, object: nil)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    override var isFlipped: Bool { true }

    @objc private func themeChanged() { restyle() }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        restyle()
    }

    override func setFrameSize(_ newSize: NSSize) {
        super.setFrameSize(newSize)
        needsLayout = true
    }

    override func hitTest(_ point: NSPoint) -> NSView? {
        interactive ? super.hitTest(point) : nil
    }

    /// Puts another content and toolbar in the sheet, in place, with no motion: the viewer retargets
    /// from a gallery to a clip, or to another gallery, while it stands.
    func setContent(_ content: NSView, toolbar: NSView) {
        guard content !== sheetContent || toolbar !== sheetToolbar else { return }
        sheetContent.removeFromSuperview()
        sheetToolbar.removeFromSuperview()
        sheetContent = content
        sheetToolbar = toolbar
        face.addSubview(toolbar)
        face.addSubview(content)
        needsLayout = true
        layoutSubtreeIfNeeded()
        refreshKeyLoop()
    }

    /// Which face of the app the scrim is drawn over, read from the appearance the sheet resolves now so
    /// a change while it is up re-resolves the dim.
    private var appearanceFace: StudioSheetAppearance {
        effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua ? .dark : .light
    }

    /// Whether the body's own layer is geometry-flipped, which decides which pair of corners is the top
    /// and which way a shadow offset points. AppKit leaves a flipped view's layer unflipped and flips the
    /// position it gives it, so the answer is read rather than assumed.
    private var layerIsFlipped: Bool { body.layer?.isGeometryFlipped ?? false }

    private var topCorners: CACornerMask {
        layerIsFlipped
            ? [.layerMinXMinYCorner, .layerMaxXMinYCorner]
            : [.layerMinXMaxYCorner, .layerMaxXMaxYCorner]
    }

    private func applyFlipping() {
        face.layer?.maskedCorners = topCorners
        edgeShadow.maskedCorners = topCorners
        edgeShadow.shadowOffset = CGSize(width: 0, height: layerIsFlipped ? -6 : 6)
        scrim.dim.layer?.maskedCorners = topCorners
    }

    private func restyle() {
        let ground = lightsDown ? MacTheme.Color.viewerGround : MacTheme.Color.canvas
        (lightsDown ? body : self).effectiveAppearance.performAsCurrentDrawingAppearance {
            face.layer?.backgroundColor = ground.cgColor
            edgeShadow.backgroundColor = ground.cgColor
        }
        effectiveAppearance.performAsCurrentDrawingAppearance {
            scrim.dim.layer?.backgroundColor = NSColor.black.cgColor
        }
        if !isMoving { apply(presence: presence) }
    }

    /// The window's title-bar clearance in this content's own coordinates: how far from the top the
    /// window's usable area starts, which a toolbar, a unified title bar or none at all each change.
    static func titlebarClearance(in window: NSWindow) -> Double {
        guard let content = window.contentView else { return 0 }
        let layout = content.convert(window.contentLayoutRect, from: nil)
        let clearance = content.isFlipped ? layout.minY - content.bounds.minY : content.bounds.maxY - layout.maxY
        return Double(max(0, clearance))
    }

    /// The frame Core gives the sheet in a window of this content size, at this sheet's depth.
    var expectedFrame: StudioSheetFrame { frame(atDepth: depth) }

    private func frame(atDepth level: Int) -> StudioSheetFrame {
        StudioSheetGeometry.frame(
            windowWidth: Double(bounds.width), windowHeight: Double(bounds.height),
            titlebar: host.map(Self.titlebarClearance(in:)) ?? 0, depth: level)
    }

    /// Where the sheet rests, in this view's coordinates.
    var sheetFrame: NSRect { body.frame }

    /// The part of the window the scrim darkens: all of it for a sheet over the conversation, and only
    /// the sheet beneath for one stacked on another, whose own scrim already dimmed the conversation.
    var dimFrame: NSRect { scrim.dim.frame }

    override func layout() {
        super.layout()
        let frame = expectedFrame
        scrim.frame = bounds
        if depth > 0 {
            let beneath = self.frame(atDepth: depth - 1)
            scrim.dim.frame = NSRect(x: beneath.x, y: beneath.y, width: beneath.width, height: beneath.height)
            scrim.dim.layer?.cornerRadius = CGFloat(StudioSheetMetrics.cornerRadius)
        } else {
            scrim.dim.frame = bounds
            scrim.dim.layer?.cornerRadius = 0
        }
        carrier.frame = bounds
        body.frame = NSRect(x: frame.x, y: frame.y, width: frame.width, height: frame.height)
        face.frame = body.bounds
        edgeShadow.frame = body.bounds
        edge.frame = body.bounds
        let bar = CGFloat(StudioSheetMetrics.toolbarHeight)
        sheetToolbar.frame = NSRect(x: 0, y: 0, width: body.bounds.width, height: bar)
        sheetContent.frame = NSRect(
            x: 0, y: bar, width: body.bounds.width, height: max(0, body.bounds.height - bar))
        if !isMoving { apply(presence: presence) }
    }

    /// Puts the overlay on top of a window's content and starts following the window: its size, its
    /// full-screen transitions and its title-bar clearance all re-frame the sheet. Already there is a
    /// no-op, so opening again while it is up changes nothing about where it sits — and a sheet that
    /// was parked there by a previous dismissal is taken out of hiding where it stands, so the next
    /// show does not pay to put its whole layer tree back into the window.
    func install(in window: NSWindow) {
        guard let content = window.contentView else { return }
        if host === window, superview === content {
            if isParked {
                isParked = false
                isHidden = false
                setAccessibilityHidden(false)
                autoresizingMask = [.width, .height]
                if frame != content.bounds { frame = content.bounds }
                needsLayout = true
                if isCovered(in: content) { content.addSubview(self) }
                layoutSubtreeIfNeeded()
            }
            return
        }
        uninstall()
        host = window
        frame = content.bounds
        autoresizingMask = [.width, .height]
        content.addSubview(self)
        observers = [
            NSWindow.didEnterFullScreenNotification, NSWindow.didExitFullScreenNotification,
            NSWindow.didResizeNotification,
        ].map { name in
            NotificationCenter.default.addObserver(forName: name, object: window, queue: .main) {
                [weak self] _ in
                MainThread.call { self?.needsLayout = true }
            }
        }
        layoutObservation = window.observe(\.contentLayoutRect, options: [.new]) { [weak self] _, _ in
            MainThread.call { self?.needsLayout = true }
        }
        applyFlipping()
        needsLayout = true
        layoutSubtreeIfNeeded()
    }

    /// Whether anything in sight stands above the overlay. Another sheet parked there covers
    /// nothing, and moving this one past it would have its whole tree put in the window again.
    private func isCovered(in content: NSView) -> Bool {
        guard let mine = content.subviews.firstIndex(where: { $0 === self }) else { return true }
        return content.subviews[content.subviews.index(after: mine)...].contains { !$0.isHidden }
    }

    /// Puts the overlay in its window laid out at its place and out of sight below it, taking no
    /// press and saying nothing, so that what it holds can be drawn before anybody asks for it.
    func standBy(in window: NSWindow) {
        install(in: window)
        interactive = false
        setAccessibilityHidden(true)
        cancelMotion(settingPresence: 0)
        layoutSubtreeIfNeeded()
    }

    /// Keeps the overlay in its window but out of sight once it has left, instead of tearing its
    /// layer tree out of the window on the last frame of the exit — which is close to twenty
    /// milliseconds of main thread the person sees as a stumble after an otherwise smooth motion.
    /// The next show unhides it where it stands; a different window, or a window closing, still
    /// takes it out whole.
    func park() {
        release()
        isParked = true
        isHidden = true
        autoresizingMask = []
        setAccessibilityHidden(true)
        cancelMotion(settingPresence: 0)
        leaving = false
        apply(presence: 0)
    }

    /// Takes the overlay out of its window and gives back everything it held.
    func uninstall() {
        let releasing = Pace.traceStart()
        release()
        Pace.traceEnd("uninstall.release", releasing)
        let removing = Pace.traceStart()
        removeFromSuperview()
        Pace.traceEnd("uninstall.remove", removing)
        observers.forEach { NotificationCenter.default.removeObserver($0) }
        observers = []
        layoutObservation?.invalidate()
        layoutObservation = nil
        host = nil
        isParked = false
        cancelMotion(settingPresence: 0)
    }

    /// The sheet takes the keyboard and the assistive technologies' attention: everything behind it —
    /// the conversation, and a sheet beneath this one — is hidden from them, and Tab walks a ring that
    /// has nothing outside the sheet in it.
    func capture() {
        interactive = true
        guard let window = host, let content = window.contentView, hiddenBehind.isEmpty else {
            refreshKeyLoop()
            return
        }
        hiddenBehind = content.subviews.filter { $0 !== self }.map { ($0, $0.isAccessibilityHidden()) }
        for entry in hiddenBehind { entry.view.setAccessibilityHidden(true) }
        keyLoopWasAutomatic = window.autorecalculatesKeyViewLoop
        window.autorecalculatesKeyViewLoop = false
        refreshKeyLoop()
        NSAccessibility.post(element: body, notification: .layoutChanged)
        NSAccessibility.post(
            element: body, notification: .announcementRequested,
            userInfo: [.announcement: dialogName, .priority: NSAccessibilityPriorityLevel.high.rawValue])
    }

    /// The sheet lets go of the keyboard and of the content it hid, the moment it starts to leave: the
    /// conversation's chords and its accessibility tree are back while the motion is still running. A
    /// window whose key loop was a sheet's own stays that way: the sheet beneath relinks it.
    func release() {
        interactive = false
        guard !hiddenBehind.isEmpty else { return }
        for entry in hiddenBehind { entry.view.setAccessibilityHidden(entry.wasHidden) }
        hiddenBehind = []
        if let window = host {
            window.autorecalculatesKeyViewLoop = keyLoopWasAutomatic
            if keyLoopWasAutomatic { window.recalculateKeyViewLoop() }
        }
    }

    /// Re-links the views that can take the keyboard into one ring, so Tab and Shift-Tab cycle inside
    /// the sheet. Run when the sheet comes up and whenever what it holds changes.
    func refreshKeyLoop() {
        guard host != nil, !hiddenBehind.isEmpty else { return }
        var ring: [NSView] = []
        func collect(_ view: NSView) {
            if view.acceptsFirstResponder, view.canBecomeKeyView, !view.isHiddenOrHasHiddenAncestor {
                ring.append(view)
            }
            for child in view.subviews { collect(child) }
        }
        collect(body)
        for (index, view) in ring.enumerated() { view.nextKeyView = ring[(index + 1) % ring.count] }
    }

    /// Whether `view` is inside the sheet, for deciding where focus stands.
    func holds(_ view: NSView?) -> Bool {
        view?.isDescendant(of: body) == true
    }

    var isMoving: Bool { carrier.layer?.animation(forKey: Self.motionKey) != nil }

    private static let motionKey = "studio.sheet.motion"

    /// What the motion under way is: how long it takes, how far it travels, and whether the sheet fades,
    /// which only reduced motion does. Nil when nothing is moving.
    var motionSummary: (duration: Double, travel: Double, fades: Bool)? {
        guard let travel = carrier.layer?.animation(forKey: Self.motionKey) as? CABasicAnimation,
            let from = travel.fromValue as? CGFloat, let to = travel.toValue as? CGFloat
        else { return nil }
        return (travel.duration, Double(abs(to - from)), carrier.layer?.animation(forKey: "studio.sheet.fade") != nil)
    }

    /// How present the sheet is right now, read off the layer that is being drawn when a motion is
    /// under way, so a motion that starts mid-way starts from what is on screen and never jumps.
    var currentPresence: Double {
        guard isMoving, let live = scrim.dim.layer?.presentation() else { return presence }
        let alpha = StudioSheetMotion.scrimAlpha(for: appearanceFace)
        guard alpha > 0 else { return presence }
        return min(1, max(0, Double(live.opacity) / alpha))
    }

    /// Sets how present the sheet is with no animation: 0 is away below the window, 1 is at rest.
    func apply(presence value: Double) {
        presence = min(1, max(0, value))
        guard arrival != .inPlace else {
            applyInPlace()
            return
        }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        scrim.dim.layer?.opacity = Float(StudioSheetMotion.scrimOpacity(progress: presence, appearance: appearanceFace))
        carrier.layer?.sublayerTransform = CATransform3DMakeTranslation(0, slide(at: presence), 0)
        carrier.layer?.opacity = Float(carrierOpacity(at: presence))
        CATransaction.commit()
    }

    /// How solid the sheet's own canvas is at this presence. A rising sheet is opaque from its first
    /// frame — a fade would show the conversation through the Studio — and a leaving one fades out
    /// over its last travel, because a sheet that drops a quarter of its height and then vanishes is
    /// a cut, not a motion. Reduced motion is the short cross-fade it always was.
    private func carrierOpacity(at progress: Double) -> Double {
        if reduced { return StudioSheetMotion.sheetOpacity(progress: progress, reduced: true) }
        return leaving ? min(1, max(0, progress)) : 1
    }

    /// An in-place sheet stands where it rests and is as present as the dark behind a flight: in
    /// before its own words on the way in, lifting across most of the way out. With motion reduced
    /// it is a plain cross-fade. A flight that is planned stands at the same instant.
    private func applyInPlace() {
        let dark = reduced ? presence : PictureFlight.backdrop(time: presence, opening: !leaving)
        let words = reduced || flightPlan == nil ? 1 : PictureFlight.chrome(time: presence, opening: !leaving)
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        scrim.dim.layer?.opacity = Float(StudioSheetMotion.scrimAlpha(for: appearanceFace) * dark)
        carrier.layer?.sublayerTransform = CATransform3DIdentity
        carrier.layer?.opacity = Float(dark)
        sheetToolbar.layer?.opacity = Float(words)
        if let flightPlan { flight.stand(in: flightPlan, time: presence) }
        CATransaction.commit()
    }

    /// How far below its rest position the sheet is at this presence. The carrier's space runs top-down,
    /// as the overlay it sits in does, so below is positive.
    private func slide(at progress: Double) -> CGFloat {
        let distance = StudioSheetMotion.translation(
            progress: progress, sheetHeight: Double(body.bounds.height), reduced: reduced)
        return CGFloat(distance)
    }

    /// The curve a motion is drawn with. The sheet takes ease-out-quad over a spring: a spring settles
    /// when it settles rather than in `openDuration`, and a frame frozen at a given progress could not
    /// be read from it. Both quadratics are exact cubic Béziers.
    private static func timing(for curve: StudioSheetCurve) -> CAMediaTimingFunction {
        switch curve {
        case .springCriticallyDamped, .easeOutQuad:
            return CAMediaTimingFunction(controlPoints: 1 / 3, 2 / 3, 2 / 3, 1)
        case .easeInQuad:
            return CAMediaTimingFunction(controlPoints: 1 / 3, 0, 2 / 3, 1 / 3)
        }
    }

    /// Runs the one motion from where the sheet is now to rest (`opening`) or to away, then calls
    /// `completion` once, unless another motion or a cancel superseded it first.
    func animate(opening: Bool, reduced reducedMotion: Bool, completion: @escaping () -> Void) {
        guard arrival != .inPlace else {
            animateInPlace(opening: opening, reduced: reducedMotion, completion: completion)
            return
        }
        if opening, arrival == .atOnce {
            standAtOnce(completion: completion)
            return
        }
        let from = currentPresence
        let to = opening ? 1.0 : 0.0
        let wasMoving = isMoving
        let shownOpacity = Double(carrier.layer?.presentation()?.opacity ?? carrier.layer?.opacity ?? 0)
        reduced = reducedMotion
        leaving = !opening
        token += 1
        let mine = token
        let span = max(0.05, abs(to - from))
        let duration = StudioSheetMotion.duration(opening: opening, reduced: reducedMotion) * span
        let curve = StudioSheetMotion.curve(opening: opening, hasSpring: false)
        let timing = Self.timing(for: curve)

        CATransaction.begin()
        CATransaction.setDisableActions(true)
        CATransaction.setCompletionBlock { [weak self] in
            MainThread.call {
                guard let self, self.token == mine else { return }
                completion()
            }
        }
        presence = to
        let face = appearanceFace
        let scrimTo = StudioSheetMotion.scrimOpacity(progress: to, appearance: face)
        let scrimFrom = StudioSheetMotion.scrimOpacity(progress: from, appearance: face)
        let slideFrom = slide(at: from)
        let slideTo = slide(at: to)
        let opacityFrom = wasMoving ? shownOpacity : carrierOpacity(at: from)
        let opacityTo = carrierOpacity(at: to)
        scrim.dim.layer?.opacity = Float(scrimTo)
        carrier.layer?.sublayerTransform = CATransform3DMakeTranslation(0, slideTo, 0)
        carrier.layer?.opacity = Float(opacityTo)
        let shared: (CABasicAnimation) -> Void = {
            $0.duration = duration
            $0.timingFunction = timing
        }
        let scrimMotion = CABasicAnimation(keyPath: "opacity")
        scrimMotion.preferredFrameRateRange = MidgarFrameRate.motion.range()
        scrimMotion.fromValue = scrimFrom
        scrimMotion.toValue = scrimTo
        shared(scrimMotion)
        scrim.dim.layer?.add(scrimMotion, forKey: Self.motionKey)
        let travel = CABasicAnimation(keyPath: "sublayerTransform.translation.y")
        travel.preferredFrameRateRange = MidgarFrameRate.motion.range()
        travel.fromValue = slideFrom
        travel.toValue = slideTo
        shared(travel)
        carrier.layer?.add(travel, forKey: Self.motionKey)
        if abs(opacityTo - opacityFrom) > 0.001 {
            let fade = CABasicAnimation(keyPath: "opacity")
            fade.preferredFrameRateRange = MidgarFrameRate.motion.range()
            fade.fromValue = opacityFrom
            fade.toValue = opacityTo
            shared(fade)
            carrier.layer?.add(fade, forKey: "studio.sheet.fade")
        }
        CATransaction.commit()
    }

    /// The sheet at rest in the next frame, with nothing travelling. The end is told in a turn of
    /// its own, as a motion's is, so whoever opened it is answered in the same order either way.
    private func standAtOnce(completion: @escaping () -> Void) {
        reduced = false
        leaving = false
        cancelMotion(settingPresence: 1)
        let mine = token
        DispatchQueue.main.async { [weak self] in
            MainThread.call {
                guard let self, self.token == mine else { return }
                completion()
            }
        }
    }

    /// Stops a motion where it stands and settles the sheet at `presence`, so a held frame is exactly
    /// the arithmetic's value for it. `leaving` says which way an in-place sheet was going, which
    /// decides how dark it is at that presence.
    func cancelMotion(settingPresence value: Double, leaving held: Bool = false) {
        token += 1
        leaving = held
        scrim.dim.layer?.removeAnimation(forKey: Self.motionKey)
        carrier.layer?.removeAnimation(forKey: Self.motionKey)
        carrier.layer?.removeAnimation(forKey: "studio.sheet.fade")
        sheetToolbar.layer?.removeAnimation(forKey: Self.motionKey)
        flight.layer?.removeAllAnimations()
        apply(presence: value)
    }

    /// The in-place motion: the sheet stands at rest and its darkness and its words follow
    /// `PictureFlight`'s two ramps on a straight clock, as keyframes the compositor runs.
    private func animateInPlace(opening: Bool, reduced reducedMotion: Bool, completion: @escaping () -> Void) {
        reduced = reducedMotion
        leaving = !opening
        token += 1
        let mine = token
        let duration =
            reducedMotion
            ? PictureFlight.reducedDuration : (opening ? inPlaceSpans.arriving : inPlaceSpans.leaving)
        let alpha = StudioSheetMotion.scrimAlpha(for: appearanceFace)
        let end: Double = opening ? 1 : 0
        let dark: (values: [Double], times: [Double]) =
            reducedMotion
            ? ([1 - end, end], [0, 1])
            : (opening
                ? ([0, 1, 1], [0, PictureFlight.backdropEnd, 1])
                : ([1, 1, 0], [0, PictureFlight.backdropHold, 1]))
        let words: (values: [Double], times: [Double]) =
            opening
            ? ([0, 0, 1], [0, PictureFlight.chromeStart, 1])
            : ([1, 0, 0], [0, PictureFlight.chromeLeave, 1])
        let fadesWords = !reducedMotion && flightPlan != nil

        CATransaction.begin()
        CATransaction.setDisableActions(true)
        CATransaction.setCompletionBlock { [weak self] in
            MainThread.call {
                guard let self, self.token == mine else { return }
                completion()
            }
        }
        presence = end
        scrim.dim.layer?.opacity = Float(alpha * end)
        carrier.layer?.sublayerTransform = CATransform3DIdentity
        carrier.layer?.opacity = Float(end)
        sheetToolbar.layer?.opacity = Float(fadesWords ? end : 1)
        func ramp(_ values: [Double], _ times: [Double], scale: Double = 1) -> CAKeyframeAnimation {
            let motion = CAKeyframeAnimation(keyPath: "opacity")
            motion.preferredFrameRateRange = MidgarFrameRate.motion.range()
            motion.values = values.map { $0 * scale }
            motion.keyTimes = times.map { NSNumber(value: $0) }
            motion.calculationMode = .linear
            motion.duration = duration
            return motion
        }
        scrim.dim.layer?.add(ramp(dark.values, dark.times, scale: alpha), forKey: Self.motionKey)
        carrier.layer?.add(ramp(dark.values, dark.times), forKey: Self.motionKey)
        if fadesWords {
            sheetToolbar.layer?.add(ramp(words.values, words.times), forKey: Self.motionKey)
        }
        CATransaction.commit()
    }

    /// Flies a picture between its tile and the page, both in this view's own coordinates, on
    /// `PictureFlight`'s curve for the way it is going. The compositor moves the layer; the
    /// picture fills it at every size. `landed` runs once it has arrived, unless another flight
    /// or a cancel took its place.
    func fly(_ plan: FlightPictureView.Plan, landed: @escaping @MainActor @Sendable () -> Void) {
        flightPlan = plan
        leaving = !plan.opening
        let from = plan.opening ? plan.tile : plan.stage
        let to = plan.opening ? plan.stage : plan.tile
        let radius: (from: CGFloat, to: CGFloat) =
            plan.opening ? (plan.tileRadius, 0) : (0, plan.tileRadius)
        sheetToolbar.wantsLayer = true
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        flight.picture = plan.picture
        flight.frame = from
        flight.layer?.cornerRadius = radius.from
        flight.isHidden = false
        CATransaction.commit()
        let curve = PictureFlight.curve(opening: plan.opening)
        let mine = token
        NSAnimationContext.runAnimationGroup({ context in
            context.duration = PictureFlight.duration(opening: plan.opening, reduced: false)
            context.timingFunction = CAMediaTimingFunction(
                controlPoints: Float(curve.x1), Float(curve.y1), Float(curve.x2), Float(curve.y2))
            context.allowsImplicitAnimation = true
            flight.frame = to
            flight.layer?.cornerRadius = radius.to
        }, completionHandler: { [weak self] in
            MainThread.call {
                guard let self, self.token == mine, self.flightPlan != nil else { return }
                landed()
            }
        })
    }

    /// Takes the picture out of the air: the page, or the tile, has it again.
    func endFlight() {
        flightPlan = nil
        flight.layer?.removeAllAnimations()
        flight.isHidden = true
        flight.picture = nil
        sheetToolbar.layer?.removeAnimation(forKey: Self.motionKey)
        sheetToolbar.layer?.opacity = 1
    }

    /// Where the picture in the air is drawn right now and whether one is, for a check.
    var flightFrame: NSRect? { flightPlan == nil || flight.isHidden ? nil : flight.frame }

    /// Plans a flight without starting it, so a held frame can stand part of the way along it.
    func plan(_ plan: FlightPictureView.Plan) {
        flightPlan = plan
        sheetToolbar.wantsLayer = true
        flight.picture = plan.picture
        flight.isHidden = false
    }

    /// A window-space point where a press lands on the scrim and on neither the sheet nor the title
    /// bar, which keeps its own presses: the gutter beside the sheet, else the seam above it. A window
    /// too narrow and too short for either has no scrim to press.
    var scrimPointInWindow: NSPoint? {
        guard let host else { return nil }
        if sheetFrame.minX >= 4 {
            return convert(NSPoint(x: sheetFrame.minX / 2, y: bounds.midY), to: nil)
        }
        let clearance = CGFloat(Self.titlebarClearance(in: host))
        guard sheetFrame.minY - clearance >= 4 else { return nil }
        return convert(NSPoint(x: bounds.midX, y: clearance + (sheetFrame.minY - clearance) / 2), to: nil)
    }
}
