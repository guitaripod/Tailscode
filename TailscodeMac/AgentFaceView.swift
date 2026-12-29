import AppKit
import MidgarCore
import TailscodeCore

/// An agent's living face, as the phone's is drawn: the house whose model it thinks with as the
/// main character, burning with the aura its chat's effort gives off, and the program standing in
/// a disc cut from the face's upper corner where that is another house's; a program thinking with
/// its own house's model stands alone. Every move is `FaceMotion`'s, so an agent acts the same on
/// every desk. The board, an ask, a peek, the window's title and every chat row in the sidebar
/// wear it, and the unread dot stands in a notch cut from the lower corner. The aura burns past
/// the face's square on a layer of its own, a dozen pictures a second painted off the main thread,
/// while the character above it moves with every frame.
@MainActor
final class AgentFaceView: NSView {
    enum Size {
        case row, card, peek
        /// A chat row's face in the sidebar's state column.
        case list
        /// The focused chat's face at the head of the window's title.
        case header
        /// Ironwit keeping watch over an empty board.
        case keeper
        /// An avatar shown off on its pack's page or its own, at whatever size stands there.
        case shown(CGFloat)
        /// The face a transformation lifts out of the title and powers up at this size.
        case stage(CGFloat)

        var side: CGFloat {
            let points: CGFloat
            switch self {
            case .stage(let side): return side
            case .shown(let side): points = side
            case .row: points = 36
            case .card: points = 40
            case .peek: points = 56
            case .list: points = 24
            case .header: points = 26
            case .keeper: points = 72
            }
            return (points * MacTheme.UIScale.factor).rounded()
        }

        /// The place a face this size stands in, whose share of power it wears: the open chat's own,
        /// the one lifted out to transform, and the lists' for every other.
        var area: PowerArea {
            switch self {
            case .header: return .chat
            case .stage: return .send
            case .row, .card, .peek, .list, .keeper, .shown: return .lists
            }
        }

        /// How far the face stands past the side its place is measured by, toward the line above.
        var notch: CGFloat { (side * 0.1).rounded() }

        /// The face's whole width and height: its square.
        var whole: CGFloat { side + notch }

        /// How far past its square the face's aura burns.
        var bleed: CGFloat {
            if case .stage = self { return (whole * FaceLift.bleed).rounded(.up) }
            return FacePainter.bleed(side: whole)
        }

        /// The room the aura has on its canvas.
        var room: AuraBounds {
            var around = bleed
            if case .stage = self { around = (whole * FaceLift.room()).rounded(.up) }
            return AuraBounds(side: whole, heroShare: FacePainter.heroShare, above: around, left: around, right: around)
        }
    }

    private let size: Size
    private let auraCanvas = FaceCanvas()
    private let faceCanvas = FaceCanvas()
    private var paintedAura: Int?
    private var auraPicture: CGImage?
    private let initial = NSTextField(labelWithString: "")
    private let cornerInitial = NSTextField(labelWithString: "")
    private(set) var crest: AgentCrest?
    private(set) var pose = FacePose.idle
    private(set) var badge = FaceBadge.none
    private var hourglass: HourglassView?
    var isUnread: Bool { badge == .unread }
    private(set) var isIronwit = false
    private var seed: String?
    private var motion: FaceMotion
    private let power: Power?
    private var watch: PowerWatch?
    private var current: FaceFrame?
    private var inks: (key: String, colors: [FaceInk: CGColor])?
    private var lastDrawn = -Double.infinity
    /// Whether the face is transforming, which draws it at the display's own rate until it is done.
    private(set) var evolving = false
    /// How fast the face's clock runs against the display's, below one only to slow a
    /// transformation down for a screenshot.
    var pace = 1.0

    /// A face standing where its size says, wearing power as the person has it set, or as `power` has
    /// it for one that shows a style nobody has chosen yet.
    init(size: Size, power: Power? = nil) {
        self.size = size
        self.power = power
        motion = FaceMotion(seed: "", room: size.room, area: size.area, power: power)
        super.init(frame: .zero)
        translatesAutoresizingMaskIntoConstraints = false
        setAccessibilityElement(false)
        let canvas = CGRect(x: 0, y: 0, width: size.whole, height: size.whole).insetBy(dx: -size.bleed, dy: -size.bleed)
        for layer in [auraCanvas, faceCanvas] {
            layer.frame = canvas
            addSubview(layer)
        }
        auraCanvas.paint = { [weak self] context in self?.paintAura(in: context) }
        faceCanvas.paint = { [weak self] context in self?.paintFace(in: context) }
        initial.font = .systemFont(ofSize: (size.side * 0.42).rounded(), weight: .bold)
        cornerInitial.font = .systemFont(ofSize: (size.side * 0.26).rounded(), weight: .bold)
        for label in [initial, cornerInitial] {
            label.alignment = .center
            label.setAccessibilityElement(false)
            label.isHidden = true
            addSubview(label)
        }
        NSLayoutConstraint.activate([
            widthAnchor.constraint(equalToConstant: size.whole),
            heightAnchor.constraint(equalToConstant: size.whole),
        ])
        watch = PowerWatch { [weak self] in self?.dress() }
    }

    /// Draws the face again as power is set now, for one that holds still or was last drawn before
    /// the setting changed.
    func dress() {
        guard current != nil else { return }
        paintedAura = nil
        render(at: CACurrentMediaTime())
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    override var isFlipped: Bool { true }

    /// Wears `crest` acting out `icon`, or sitting at rest with the unread dot when nothing is
    /// going on and something is new; a settled agent dozes, and so does one that waits for memory,
    /// with an hourglass in its corner. `seed` (a conversation's id) keeps two
    /// faces side by side from moving in step, and `finishedAt` lets one first shown done celebrate
    /// only if its agent has only just finished.
    func show(
        _ crest: AgentCrest?, icon: ActivityIcon?, settled: Bool = false, unread: Bool = false, seed: String? = nil,
        finishedAt: Date? = nil
    ) {
        wear(
            crest, ironwit: false, pose: FacePose.read(icon, settled: settled),
            badge: FaceBadge.read(icon, unread: unread), seed: seed ?? crest?.name ?? "", finishedAt: finishedAt)
    }

    /// Wears Ironwit, nobody's mark, acting out `pose`.
    func showIronwit(_ pose: FacePose, seed: String = "ironwit") {
        wear(nil, ironwit: true, pose: pose, badge: .none, seed: seed, finishedAt: nil)
    }

    private func wear(
        _ crest: AgentCrest?, ironwit: Bool, pose: FacePose, badge: FaceBadge, seed: String, finishedAt: Date?
    ) {
        if seed != self.seed {
            self.seed = seed
            motion = FaceMotion(seed: seed, room: size.room, area: size.area, power: power)
            lastDrawn = -.infinity
        }
        if let finishedAt { motion.finished(ago: Date().timeIntervalSince(finishedAt)) }
        let changed =
            crest != self.crest || ironwit != isIronwit || pose != self.pose || badge != self.badge || current == nil
        if crest != self.crest || ironwit != isIronwit { inks = nil }
        if crest != self.crest || ironwit != isIronwit || badge != self.badge { paintedAura = nil }
        self.crest = crest
        isIronwit = ironwit
        self.pose = pose
        self.badge = badge
        turnHourglass()
        initial.isHidden = ironwit || crest?.hero != nil
        initial.stringValue = crest?.initial ?? "·"
        cornerInitial.isHidden = ironwit || crest?.cornerInitial == nil
        cornerInitial.stringValue = crest?.cornerInitial ?? ""
        needsLayout = true
        if changed { render(at: CACurrentMediaTime()) }
    }

    /// Stands the hourglass in the face's corner while its chat waits for memory, made the first
    /// time this face needs one.
    private func turnHourglass() {
        guard badge.isHourglass, let place = FacePainter.badge(badge, side: size.whole) else {
            hourglass?.isHidden = true
            hourglass?.runs = false
            return
        }
        let mark = hourglass ?? HourglassView(side: place.mark)
        if hourglass == nil {
            hourglass = mark
            mark.translatesAutoresizingMaskIntoConstraints = true
            addSubview(mark)
        }
        mark.frame = CGRect(
            x: place.disc.midX - place.mark / 2, y: place.disc.midY - place.mark / 2, width: place.mark,
            height: place.mark)
        mark.isHidden = false
        mark.color = badge.tone.color
        mark.runs = badge == .hourglass(runs: true)
    }

    private var cast: FaceCast { isIronwit ? .ironwit : .agent(crest) }

    /// Whether the face is acting a state out rather than resting or dozing, for a harness that
    /// reads a row's grammar.
    var actsState: Bool { pose != .idle && pose != .asleep }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if window == nil {
            FaceClock.shared.remove(self)
        } else {
            render(at: CACurrentMediaTime())
            FaceClock.shared.add(self)
        }
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        inks = nil
        paintedAura = nil
        render(at: CACurrentMediaTime())
    }

    override func layout() {
        super.layout()
        let box = CGRect(x: 0, y: 0, width: size.whole, height: size.whole)
        let fit = initial.fittingSize
        initial.frame = CGRect(x: box.midX - fit.width / 2, y: box.midY - fit.height / 2, width: fit.width, height: fit.height)
        let disc = FacePainter.layout(side: size.whole, corner: true).disc ?? .zero
        let small = cornerInitial.fittingSize
        cornerInitial.frame = CGRect(
            x: disc.midX - small.width / 2, y: disc.midY - small.height / 2, width: small.width, height: small.height)
    }

    /// Draws the next frame when the face can be seen and its pose's tempo says one is due, and
    /// answers whether it can be seen, so the clock rests when no face can.
    func tick(_ now: TimeInterval) -> Bool {
        guard ActivityPulse.motionAllowed, isSeen else { return false }
        let rate = evolving ? FaceFrame.evolutionFrameRate : FaceMotion.frameRate(pose)
        if ActivityTuning.wantsFrame(at: now, lastDrawn: lastDrawn, rate: rate) {
            render(at: now)
        }
        return true
    }

    /// A finer page of the sculptures has come: a face that holds still is drawn again with it.
    func sculptureCame() { faceCanvas.needsDisplay = true }

    private var isSeen: Bool {
        guard let window, window.isVisible, window.occlusionState.contains(.visible), !isHiddenOrHasHiddenAncestor
        else { return false }
        return !visibleRect.isEmpty
    }

    private var dark: Bool { effectiveAppearance.isDark }

    private func render(at now: TimeInterval) {
        lastDrawn = now
        current =
            ActivityPulse.motionAllowed
            ? motion.frame(at: now * pace, pose: pose, cast: cast, dark: dark)
            : FaceMotion.still(pose, cast: cast, dark: dark, room: size.room, area: size.area, power: power)
        evolving = current?.evolving ?? false
        let opacity = CGFloat(current?.opacity ?? 1)
        initial.alphaValue = opacity
        cornerInitial.alphaValue = opacity
        auraCanvas.alphaValue = opacity
        faceCanvas.needsDisplay = true
        guard let aura = current?.aura, aura.drawing != paintedAura else { return }
        paintedAura = aura.drawing
        guard !aura.isEmpty else {
            auraPicture = nil
            auraCanvas.needsDisplay = true
            return
        }
        let painter = painter([:])
        let plate = FaceAuraPress.Plate(
            size: auraCanvas.bounds.size, scale: FaceAuraPress.scale(for: window?.backingScaleFactor ?? 2),
            box: painter.box, disc: painter.disc,
            notches: painter.notches, heroShare: painter.heroShare, dark: dark, glows: true)
        FaceAuraPress.shared.paint(aura, on: plate) { [weak self] picture in
            guard let self, picture.drawing == self.paintedAura else { return }
            self.auraPicture = picture.behind
            self.auraCanvas.needsDisplay = true
        }
    }

    private func resolvedInks() -> [FaceInk: CGColor] {
        let key = "\(ThemeSelection.themeID)/\(dark)"
        if let inks, inks.key == key { return inks.colors }
        var colors: [FaceInk: CGColor] = [:]
        effectiveAppearance.performAsCurrentDrawingAppearance {
            for ink in FaceInk.allCases { colors[ink] = ink.color(crest: crest, dark: dark).cgColor }
            let hue = crest.map(MacTheme.Color.crest) ?? MacTheme.Color.secondaryLabel
            initial.textColor = NSColor(cgColor: hue.cgColor) ?? hue
            cornerInitial.textColor = NSColor(cgColor: MacTheme.Color.label.cgColor) ?? MacTheme.Color.label
        }
        inks = (key, colors)
        return colors
    }

    /// The painter for the canvases, whose corner is `bleed` up and left of the face's square.
    private func painter(_ colors: [FaceInk: CGColor]) -> FacePainter {
        let corner = !isIronwit && (crest?.corner != nil || crest?.cornerInitial != nil)
        let shift = CGAffineTransform(translationX: size.bleed, y: size.bleed)
        let layout = FacePainter.layout(side: size.whole, corner: corner)
        let badge = FacePainter.badge(badge, side: size.whole)
        return FacePainter(
            box: layout.box.applying(shift), disc: layout.disc?.applying(shift),
            notches: badge.map { [$0.disc.applying(shift)] } ?? [],
            ink: { colors[$0] ?? NSColor.labelColor.cgColor }, dark: dark)
    }

    /// The aura's picture, whose first row is its top, laid on the flipped canvas.
    private func paintAura(in context: CGContext) {
        guard let auraPicture else { return }
        let bounds = auraCanvas.bounds
        context.saveGState()
        context.translateBy(x: 0, y: bounds.height)
        context.scaleBy(x: 1, y: -1)
        context.draw(auraPicture, in: bounds)
        context.restoreGState()
    }

    private func paintFace(in context: CGContext) {
        guard let frame = current else { return }
        painter(resolvedInks()).paintFace(frame, in: context)
        guard isUnread, let dot = FacePainter.badge(.unread, side: size.whole) else { return }
        let spot = CGRect(
            x: size.bleed + dot.disc.midX - dot.mark / 2, y: size.bleed + dot.disc.midY - dot.mark / 2, width: dot.mark,
            height: dot.mark)
        effectiveAppearance.performAsCurrentDrawingAppearance {
            context.setFillColor(MacTheme.Color.accent.cgColor)
        }
        context.fillEllipse(in: spot)
    }
}

/// A plain layer of a face, painted by whoever owns it, drawing past its owner's square.
private final class FaceCanvas: NSView {
    var paint: ((CGContext) -> Void)?

    override var isFlipped: Bool { true }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    override func draw(_ dirtyRect: NSRect) {
        guard let context = NSGraphicsContext.current?.cgContext else { return }
        paint?(context)
    }
}

/// One display link for every living face that can be seen, at the tempo every mark in the app
/// moves at; it rests whenever no face is in a window anybody can see and wakes when one can be.
@MainActor
final class FaceClock: NSObject {
    static let shared = FaceClock()

    private let faces = NSHashTable<AgentFaceView>.weakObjects()
    private var link: CADisplayLink?
    private var hurried = false
    private var sculptures: SculptWatch?

    override private init() {
        super.init()
        sculptures = SculptWatch { [weak self] in self?.faces.allObjects.forEach { $0.sculptureCame() } }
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

    func add(_ face: AgentFaceView) {
        faces.add(face)
        wake()
    }

    func remove(_ face: AgentFaceView) {
        faces.remove(face)
        guard faces.allObjects.isEmpty else { return }
        link?.invalidate()
        link = nil
        hurried = false
    }

    /// Whether the clock exists and is stepping, for the harness that proves a settled window owns
    /// none.
    var isRunning: Bool { link.map { !$0.isPaused } ?? false }

    private func wake() {
        guard !faces.allObjects.isEmpty else { return }
        if let link {
            link.isPaused = false
            return
        }
        guard let screen = NSScreen.main else { return }
        let made = screen.displayLink(target: self, selector: #selector(step(_:)))
        made.runAtActivityTempo()
        made.add(to: .main, forMode: .common)
        link = made
        hurried = false
    }

    @objc private func step(_ link: CADisplayLink) {
        let all = faces.allObjects
        guard !all.isEmpty else {
            link.invalidate()
            self.link = nil
            hurried = false
            return
        }
        var anySeen = false
        var transforming = false
        for face in all where face.tick(link.timestamp) {
            anySeen = true
            transforming = transforming || face.evolving
        }
        if !anySeen { link.isPaused = true }
        guard transforming != hurried else { return }
        hurried = transforming
        link.preferredFrameRateRange =
            transforming
            ? .single(Float(FaceFrame.evolutionFrameRate)) : .activityTempo
    }
}

extension FaceInk {
    /// What this ink is on this desk for a face wearing `crest`: live work in the colour every live
    /// mark wears, the rest in the theme's own registers.
    func color(crest: AgentCrest?, dark: Bool) -> NSColor {
        switch self {
        case .crest: return crest.map(MacTheme.Color.crest) ?? MacTheme.Color.secondaryLabel
        case .hero:
            guard let crest, crest.inksHero, let hero = crest.hero else {
                return ThemePalette.color(\.faceInk, system: .labelColor)
            }
            return MacTheme.Color.brandMark(hero)
        case .corner: return crest?.corner.map(MacTheme.Color.brandMark) ?? MacTheme.Color.label
        case .accent: return MacTheme.Color.success
        case .accentDim: return ThemePalette.color(\.accentDim, system: .systemTeal)
        case .warn: return MacTheme.Color.warning
        case .danger: return MacTheme.Color.danger
        case .text: return MacTheme.Color.label
        case .textDim: return MacTheme.Color.secondaryLabel
        case .info: return MacTheme.Color.info
        case .special: return MacTheme.Color.mark
        case .sweat, .iron, .ember:
            let canvas =
                ThemePalette.palette(themeID: ThemeSelection.themeID, dark: dark)?.canvas ?? (dark ? "#1e1e1e" : "#ffffff")
            return held(onCanvas: canvas).flatMap { NSColor(hex: $0) } ?? MacTheme.Color.label
        }
    }
}
