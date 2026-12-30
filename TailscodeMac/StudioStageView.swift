import AppKit
import ImageIO
import TailscodeCore

/// The stage: the output owns the window. An opaque canvas with a sixteen-point corner, the picture
/// aspect-fit inside it with a margin all round and — by `bottomReserve` — clear of the dock that
/// floats over its foot, so the dock never hides the footer of a picture. The rectangle is decided
/// before a render starts, from the shape that was asked for, so the sketch fills it and the picture
/// lands in it and nothing moves when it arrives.
///
/// What it says is `StudioStageState`'s, read off the desk: an invitation when empty, the start-from
/// picture while drafting, one sentence on a glyph that breathes while the machine works out what it
/// was asked, the live sketch while it paints with a two-point line along the sketch's own edge, the
/// picture once it lands (crossfaded from the sketch in one 240 ms ease-out, or instantly under
/// reduced motion), and, when it failed, one sentence in the failure tone, perfectly still, over the
/// picture that was there and what follows from it. Frames change a layer's contents and never a
/// layout.
@MainActor
final class StudioStageView: NSView, StudioStaging {
    var bottomReserve: CGFloat = StudioTheme.dockBase + StudioTheme.dockInset + 12 {
        didSet {
            guard bottomReserve != oldValue else { return }
            needsLayout = true
        }
    }

    var onVerb: ((StudioStageVerb) -> Void)?
    var onStarter: ((ImageGenBrief.Example) -> Void)?
    var onRemedy: ((StudioRemedy) -> Void)?
    var onDrop: (([StudioDrop]) -> Void)?
    var onOpen: (() -> Void)?
    /// A swipe across the picture, one along the shelf in either direction.
    var onStep: ((Int) -> Void)?
    /// What a right click anywhere on the stage offers.
    var menuProvider: (() -> NSMenu?)?
    /// The picture on the stage as a drag carries it out.
    var promiseProvider: (() -> NSPasteboardWriting?)?

    let studio: ImageStudio
    private let picture = CALayer()
    private let sketchLayer = CALayer()
    let dash = CAShapeLayer()
    private let track = CALayer()
    private let fill = CALayer()
    private let caption = StudioTheme.label(.panelFootnote, color: MacTheme.Color.secondaryLabel, alignment: .center)
    private let clockDot = ActivityBadgeView(pointSize: 11)
    private let sketchPill = StudioPill()
    private let invitation = StudioInvitationView()
    private let status = StudioStatusView()
    private let failure = StudioFailureCard()
    private let capsule = StudioVerbsCapsule()
    let dropNote = StudioPill()

    /// What is drawn in the picture's rectangle under everything the stage says.
    private struct Held {
        let id: String
        let bitmap: CGImage?
        let dim: Float
        /// A memory of the shelf behind an invitation, which fills the frame rather than being shown
        /// whole.
        var isBackdrop = false
    }

    private(set) var state: StudioStageState = .empty
    private(set) var pictureRect: NSRect = .zero
    /// The render the stage is following.
    private var job: ImageGenJob?
    private var held: Held?
    /// The shape of the rectangle the picture is drawn in.
    private var shape = 1.0
    /// The picture the sketch is giving way to right now.
    private var arrival: String?
    private var arrivals = 0
    /// The picture is in the viewer, or on its way there or back.
    private var isPictureOut = false
    private var shapeReads: Set<String> = []
    private var captionFit: (text: String, font: CGFloat, width: CGFloat, dot: Bool)?
    private var link: CADisplayLink?
    private lazy var gate = DisplayGate(self) { [weak self] in self?.gateChanged() }
    private var sketchDirty = false
    private var clock: Timer?
    var dropping = false
    var press: (event: NSEvent, at: NSPoint)?
    var pinched: CGFloat = 0
    var swiped: CGFloat?

    init(studio: ImageStudio) {
        self.studio = studio
        super.init(frame: .zero)
        wantsLayer = true
        layer?.cornerRadius = StudioTheme.stageRadius
        layer?.cornerCurve = .continuous
        layer?.masksToBounds = true

        for layer in [picture, sketchLayer] {
            layer.contentsGravity = .resizeAspect
            layer.masksToBounds = true
            layer.cornerRadius = StudioTheme.pictureRadius
            layer.cornerCurve = .continuous
            layer.magnificationFilter = .linear
            layer.minificationFilter = .trilinear
            self.layer?.addSublayer(layer)
        }
        sketchLayer.isHidden = true
        dash.fillColor = nil
        dash.lineWidth = 1
        dash.lineDashPattern = [6, 5]
        dash.isHidden = true
        layer?.addSublayer(dash)
        layer?.addSublayer(track)
        layer?.addSublayer(fill)
        track.isHidden = true
        fill.isHidden = true

        for view in [caption, clockDot, sketchPill, invitation, status, failure, capsule, dropNote] {
            addSubview(view)
        }
        for view in [clockDot, sketchPill, invitation, status, failure, capsule, dropNote] {
            view.isHidden = true
        }

        caption.lineBreakMode = .byTruncatingMiddle
        sketchPill.text = ImageGenPreviewWords.caption
        invitation.onPick = { [weak self] example in self?.onStarter?(example) }
        failure.onRemedy = { [weak self] remedy in self?.onRemedy?(remedy) }
        capsule.onVerb = { [weak self] verb in self?.onVerb?(verb) }
        dropNote.text = ImageGenAction.reference.phoneTitle

        registerForDraggedTypes(StudioDrop.registered)
        setAccessibilityRole(.group)
        restyle()
        NotificationCenter.default.addObserver(
            self, selector: #selector(themeChanged), name: MacTheme.Chrome.didRepaint, object: nil)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    override var isFlipped: Bool { true }

    override var acceptsFirstResponder: Bool { true }

    override var isOpaque: Bool { true }

    @objc private func themeChanged() { restyle() }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        restyle()
    }

    /// Colours are asked for again rather than remembered: a layer holds a `CGColor`, which is one
    /// resolved answer, and a theme or an appearance changing under it would otherwise leave the
    /// stage wearing the palette it was born with.
    private func restyle() {
        effectiveAppearance.performAsCurrentDrawingAppearance {
            layer?.backgroundColor = StudioTheme.ground.cgColor
            dash.strokeColor = (dropping ? MacTheme.Color.accent : MacTheme.Color.tertiaryLabel).cgColor
            track.backgroundColor = MacTheme.Color.label.withAlphaComponent(0.18).cgColor
            fill.backgroundColor = MacTheme.Color.accent.cgColor
        }
        caption.font = MacTheme.Ramp.font(.panelFootnote)
        captionFit = nil
        needsLayout = true
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        gate.attach()
        if window == nil {
            link?.invalidate()
            link = nil
            stopClock()
        } else {
            refresh(.everything)
        }
    }

    func studioChanged(_ change: StudioLaneChange) { refresh(change) }

    func refresh(_ change: StudioLaneChange) {
        switch change {
        case .sketch:
            sketchDirty = true
            startLink()
        case .progress:
            moveOn()
        case .tile(let id):
            guard id == studio.desk.exhibit?.id || id == studio.newest?.id else { return }
            recompute()
        case .everything, .shelf:
            recompute()
        }
    }

    /// Where the picture on the stage is drawn, for a viewer that opens it out of there and puts it
    /// back.
    func stand(for id: String) -> PictureStand? {
        guard state == .done, let held, held.id == id, let bitmap = held.bitmap else { return nil }
        return PictureStand(
            view: self, rect: pictureRect, radius: StudioTheme.pictureRadius,
            picture: NSImage(cgImage: bitmap, size: NSSize(width: bitmap.width, height: bitmap.height)),
            setOut: { [weak self] out in self?.setPictureOut(out) })
    }

    private func setPictureOut(_ out: Bool) {
        isPictureOut = out
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        picture.isHidden = out
        CATransaction.commit()
    }

    /// The button in the capsule that opens a menu, for the menu to hang from.
    func anchor(for id: String) -> NSView? { capsule.anchor(for: id) }

    /// What a drag of the picture is drawn as.
    var draggedImage: CGImage? { held?.bitmap }

    var currentPictureRect: NSRect { pictureRect }

    var showsPicture: Bool { state == .done }
}

/// Working out what to show.
extension StudioStageView {
    private func recompute() {
        let before = state
        let desk = studio.desk
        state = StudioStageState.read(desk)
        job = state.isWorking ? desk.watched : nil
        held = readHeld()
        shape = readShape()
        let landed = state == .done && desk.exhibit?.id == studio.arriving ? studio.arriving : nil
        if arrival != nil, state != .done || desk.exhibit?.id != arrival { cutArrival() }
        let fades = landed != nil && arrival == nil && window != nil && gate.isOpen && StudioTheme.motionAllowed
        if landed != nil, arrival == nil, let exhibit = desk.exhibit { announce(studio.caption(of: exhibit).words) }
        if state != before {
            if let trouble { announce([trouble.title, trouble.detail].joined(separator: " ")) }
        }
        drawState(arriving: fades || arrival != nil)
        needsLayout = true
        layoutSubtreeIfNeeded()
        if fades, let landed {
            fade(into: landed)
        } else if landed != nil, arrival == nil {
            studio.settleArrival()
        }
        syncClock()
    }

    /// A step along the same render: its line, its bar and its clock, in place.
    private func moveOn() {
        let next = StudioStageState.read(studio.desk)
        guard next.isSamePose(as: state) else { return recompute() }
        state = next
        job = state.isWorking ? studio.desk.watched : nil
        drawWait()
        updateProgress()
        updateCaption()
        setAccessibilityLabel(spokenState)
    }

    private func readHeld() -> Held? {
        let desk = studio.desk
        switch state {
        case .empty:
            return backdrop()
        case .drafting:
            return desk.slot.references.first.map { hold($0, dim: 1) } ?? backdrop()
        case .done:
            return desk.exhibit.map { hold($0, dim: 1) }
        case .waiting, .painting, .finishing:
            return desk.underlay.map { hold($0, dim: 0.4) }
        case .failed:
            return desk.underlay.map { hold($0, dim: StudioTheme.receded) } ?? backdrop()
        case .refused:
            return desk.exhibit.map { hold($0, dim: StudioTheme.receded) }
                ?? desk.slot.references.first.map { hold($0, dim: StudioTheme.receded) } ?? backdrop()
        }
    }

    private func hold(_ underlay: ImageGenUnderlay, dim: Float) -> Held {
        switch underlay {
        case .changing(let reference): return hold(reference, dim: dim)
        case .previous(let exhibit): return hold(exhibit, dim: dim)
        }
    }

    /// A finished picture, or until its own pixels are here the shelf's small one in its place.
    private func hold(_ exhibit: ImageGenExhibit, dim: Float) -> Held {
        Held(id: exhibit.id, bitmap: studio.bitmap(for: exhibit) ?? studio.small(for: exhibit), dim: dim)
    }

    private func hold(_ reference: ImageGenReference, dim: Float) -> Held {
        let small = { reference.kept.flatMap { self.studio.small(for: .kept($0)) } }
        return Held(id: reference.id, bitmap: studio.bitmap(for: reference) ?? small(), dim: dim)
    }

    /// The machine's newest picture, from its small copy: a thumbnail stretched under an invitation is
    /// all the memory of a picture an empty stage needs.
    private func backdrop() -> Held? {
        guard let newest = studio.newest, let bitmap = studio.small(for: newest) else { return nil }
        if case .kept(let item) = newest { studio.library.describe(item) }
        return Held(id: newest.id, bitmap: bitmap, dim: StudioTheme.dimmed, isBackdrop: true)
    }

    /// The shape the picture rectangle is. Decided before a render starts, from what was asked for:
    /// an edit takes the shape of the picture it starts from, words take the shape and size chosen, and
    /// a finished picture is its own, so the rectangle the sketch filled is the one the picture lands
    /// in.
    private func readShape() -> Double {
        let slot = studio.slot
        let asked = Self.ratio(slot.aspect.pixels(slot.size))
        switch state {
        case .empty:
            return asked
        case .drafting:
            return slot.references.first.flatMap(shape(of:)) ?? asked
        case .waiting, .painting, .finishing:
            guard let job else { return asked }
            return job.ask.references.first.flatMap(shape(of:))
                ?? Self.ratio(job.ask.aspect.pixels(job.ask.size))
        case .done:
            return studio.desk.exhibit.flatMap { studio.shape(of: $0) }.map(Self.ratio)
                ?? held?.bitmap.map(Self.ratio) ?? asked
        case .failed, .refused:
            guard let held, !held.isBackdrop, let bitmap = held.bitmap else { return asked }
            return Self.ratio(bitmap)
        }
    }

    /// A reference's own shape, from whatever is known first: its pixels, what the machine's file
    /// says of itself, or the header of a file on this Mac, which is read once and never on a layout
    /// pass.
    private func shape(of reference: ImageGenReference) -> Double? {
        if let bitmap = studio.bitmap(for: reference) { return Self.ratio(bitmap) }
        if let item = reference.kept, let size = studio.shape(of: .kept(item)) { return Self.ratio(size) }
        let path = reference.path
        guard !path.isEmpty else { return nil }
        if let known = StudioShapes.held(ofFileAt: path) { return known }
        guard shapeReads.insert(path).inserted else { return nil }
        Task { [weak self] in
            let read = await Task.detached(priority: .userInitiated) { StudioShapes.read(ofFileAt: path) }.value
            guard let self else { return }
            self.shapeReads.remove(path)
            if read != nil { self.recompute() }
        }
        return nil
    }

    private static func ratio(_ size: (width: Int, height: Int)) -> Double {
        Double(max(size.width, 1)) / Double(max(size.height, 1))
    }

    private static func ratio(_ bitmap: CGImage) -> Double { ratio((bitmap.width, bitmap.height)) }

    /// Said once, politely: a screen reader cannot see a picture land or a render fail, and the words
    /// are what it would have read from the stage.
    private func announce(_ words: String) {
        guard !words.isEmpty else { return }
        NSAccessibility.post(
            element: self, notification: .announcementRequested,
            userInfo: [
                .announcement: words, .priority: NSAccessibilityPriorityLevel.medium.rawValue,
            ])
    }
}

/// Drawing it.
extension StudioStageView {
    private func drawState(arriving: Bool) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        defer { CATransaction.commit() }
        let sketch = job.flatMap(studio.sketch(of:))
        picture.contentsGravity = held?.isBackdrop == true ? .resizeAspectFill : .resizeAspect
        picture.contents = held?.bitmap
        picture.isHidden = isPictureOut
        picture.opacity = held?.bitmap == nil || (state.isWorking && sketch != nil) ? 0 : held?.dim ?? 0
        if state.isWorking {
            sketchLayer.contents = sketch
            sketchLayer.isHidden = sketch == nil
            sketchLayer.opacity = isFinishing ? 0.7 : 1
        } else if !arriving {
            sketchLayer.contents = nil
            sketchLayer.isHidden = true
        }
        drawDash()
        invitation.isHidden = state != .empty
        if !invitation.isHidden { invitation.show(StudioInvitationView.examples) }
        drawWait()
        drawTrouble()
        updateProgress()
        updateCaption()
        updateCapsule()
        toolTip = state == .done ? StudioWords.dragOutHint : nil
        setAccessibilityLabel(spokenState)
    }

    private var isFinishing: Bool {
        if case .finishing = state { return true }
        return false
    }

    func drawDash() {
        dash.isHidden = !(dropping || state == .empty || (state == .drafting && held?.bitmap == nil))
    }

    /// What a render says of itself, in the middle of the stage until there is a sketch to look at. From
    /// then on the line over the picture says it.
    private func drawWait() {
        guard let job else {
            status.isHidden = true
            sketchPill.isHidden = true
            return
        }
        let hasSketch = sketchLayer.contents != nil
        status.show(line: job.waitingLine(), working: true)
        if status.isHidden != hasSketch {
            status.isHidden = hasSketch
            needsLayout = true
        }
        sketchPill.isHidden = !hasSketch
    }

    private func drawTrouble() {
        let trouble = self.trouble
        trouble.map(failure.show)
        failure.isHidden = trouble == nil
    }

    /// What went wrong and what can be done about it, as the studio tells it to every client. The words of a
    /// picture the machine failed at stand under the stage already, so the card leaves them out.
    private var trouble: StudioTrouble? {
        switch state {
        case .failed:
            guard case .failed(let job, _) = studio.desk.stage else { return nil }
            let told = studio.trouble(with: job)
            guard told.detail == job.ask.prompt else { return told }
            return StudioTrouble(
                symbol: told.symbol, tone: told.tone, title: told.title, detail: "", remedies: told.remedies)
        case .refused(let reason): return studio.troubleSending(reason)
        default: return nil
        }
    }

    private var spokenState: String {
        switch state {
        case .empty: return StudioWords.dropTitle
        case .drafting: return studio.slot.references.first.map(ImageGenWords.referenceHint) ?? studio.slot.hint
        case .waiting(let line), .painting(let line), .finishing(let line): return line
        case .failed(let reason), .refused(let reason): return reason
        case .done:
            guard let exhibit = studio.desk.exhibit else { return "" }
            let parts = studio.caption(of: exhibit)
            return [parts.words, parts.facts].filter { !$0.isEmpty }.joined(separator: ". ")
        }
    }

    private func updateProgress() {
        let fraction = job?.reached()
        track.isHidden = fraction == nil
        fill.isHidden = fraction == nil
        if let fraction { layoutProgress(fraction) }
    }

    /// The line over the picture: what it was made from, or how a wait is going, or what is held
    /// dimmed there.
    private func updateCaption() {
        let isBreathing = state.isWorking && status.isHidden
        clockDot.activity = isBreathing ? .working : nil
        clockDot.isHidden = !isBreathing
        caption.stringValue = captionParts.filter { !$0.isEmpty }.joined(separator: "  ·  ")
        guard captionFit?.text != caption.stringValue || captionFit?.dot != isBreathing else { return }
        captionFit = nil
        needsLayout = true
        layoutSubtreeIfNeeded()
    }

    private var captionParts: [String] {
        switch state {
        case .empty:
            guard held == nil else { return backdropParts }
            return [studio.slot.paintsInCloud ? CloudWords.emptyBody : ImageGenWords.emptyBody]
        case .drafting:
            return [studio.slot.references.first.map(ImageGenWords.referenceHint) ?? studio.slot.hint]
        case .waiting, .painting, .finishing:
            guard let job else { return [] }
            let words = status.isHidden ? job.waitingLine() : job.ask.prompt.ellipsized(to: 60)
            return [words, waitNote ?? ""]
        case .done, .failed, .refused:
            guard let exhibit = studio.desk.exhibit else { return held == nil ? [] : backdropParts }
            let parts = studio.caption(of: exhibit)
            return [parts.words.ellipsized(to: 60), arrivalNote(for: exhibit) ?? parts.facts]
        }
    }

    /// How many are on their way when it is more than this one, else why another picture is still
    /// there while this one has nothing to show.
    private var waitNote: String? {
        let out = studio.desk.out.count
        if out > 1 { return ImageGenJobWords.out(out) }
        if job?.endpoint.isCloud == true { return CloudWords.closeNote }
        return sketchLayer.contents == nil ? studio.desk.underNote : nil
    }

    /// Why a picture is still the shelf's small copy of itself.
    private func arrivalNote(for exhibit: ImageGenExhibit) -> String? {
        guard studio.bitmap(for: exhibit) == nil else { return nil }
        guard studio.isUnreadable(exhibit) else { return ImageGenJobWords.collecting }
        return exhibit.cloud == nil
            ? ImageGenJobWords.notAnswering(machine: studio.endpoint.shortName) : CloudWords.gone
    }

    private var backdropParts: [String] {
        guard let newest = studio.newest else { return [] }
        var parts = newest.cloud == nil ? [StudioWords.heldFromShelf(machine: studio.endpoint.shortName)] : []
        let words = studio.caption(of: newest).words
        if !words.isEmpty { parts.append(words.ellipsized(to: 48)) }
        if let date = studio.facts(of: newest)?.modifiedAt { parts.append(ImageGenLibraryWords.ago(date)) }
        return parts
    }

    /// The one thing to try next, where there is one: a first picture's change, the other half of a pair,
    /// or the free picture in Max.
    private func leadingVerb(on exhibit: ImageGenExhibit) -> StudioStageVerb? {
        if let change = studio.firstChange(of: exhibit) { return .change(change) }
        if let other = studio.pair(of: exhibit) { return .compare(other, machine: studio.endpoint.shortName) }
        return studio.offersFreeMax(of: exhibit) ? .freeMax : nil
    }

    private func updateCapsule() {
        let verbs: [StudioStageVerb]
        let lead = state.isWorking ? nil : studio.desk.exhibit.flatMap(leadingVerb)
        switch state {
        case .empty, .drafting: verbs = []
        case .waiting, .painting, .finishing:
            verbs = StudioVerbs.working(
                canStop: job?.canStop != false, out: studio.desk.out.filter(\.canStop).count)
        case .done, .failed, .refused:
            verbs = studio.desk.exhibit.map { StudioVerbs.faces(hasWords: studio.hasWords($0), lead: lead) } ?? []
        }
        capsule.primaryID = state.isWorking ? "" : lead?.id ?? ImageGenAction.reference.rawValue
        capsule.show(verbs)
        capsule.isHidden = verbs.isEmpty
        capsule.setAccessibilityElement(!verbs.isEmpty)
    }
}

/// What moves on its own: the sketch, the clock and the one fade.
extension StudioStageView {
    /// A stage nobody can see draws no sketch and counts no seconds; the sketch that landed while it
    /// was hidden is drawn, and the caption brought up to date, the moment it can be seen.
    private func gateChanged() {
        syncClock()
        guard gate.isOpen else { return }
        updateCaption()
        if sketchDirty { startLink() }
    }

    private func startLink() {
        guard gate.isOpen else { return }
        guard link == nil else {
            link?.isPaused = false
            return
        }
        let fresh = displayLink(target: self, selector: #selector(step(_:)))
        fresh.runAtActivityTempo()
        fresh.add(to: .main, forMode: .common)
        link = fresh
    }

    /// A sketch lands at the pace the machine sends them, but is drawn no faster than the display
    /// asks: the newest one wins, and the link rests until another arrives. Only the first of a render
    /// changes what the stage says around it.
    @objc private func step(_ link: CADisplayLink) {
        link.isPaused = true
        guard sketchDirty else { return }
        sketchDirty = false
        guard let job, let sketch = studio.sketch(of: job) else { return }
        guard sketchLayer.contents != nil, !sketchLayer.isHidden else { return recompute() }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        sketchLayer.contents = sketch
        CATransaction.commit()
    }

    private func syncClock() {
        guard job != nil, gate.isOpen, window != nil else { return stopClock() }
        guard clock == nil else { return }
        clock = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
            MainThread.call { self?.moveOn() }
        }
        clock?.tolerance = 0.2
    }

    private func stopClock() {
        clock?.invalidate()
        clock = nil
    }

    /// The finished picture arrives under the sketch and the sketch lets go of it: one ease-out of
    /// 240 ms on the sketch's opacity, once. The sketch holds the rectangle while it does, so nothing
    /// moves. One that landed before its first sketch fades in by itself.
    private func fade(into id: String) {
        arrival = id
        arrivals += 1
        let mine = arrivals
        if sketchLayer.contents == nil {
            let appearing = CATransition()
            appearing.type = .fade
            appearing.duration = StudioTheme.crossfade
            picture.add(appearing, forKey: "arrival")
        }
        CATransaction.begin()
        CATransaction.setAnimationDuration(StudioTheme.crossfade)
        CATransaction.setAnimationTimingFunction(CAMediaTimingFunction(name: .easeOut))
        CATransaction.setCompletionBlock { [weak self] in
            MainThread.call {
                guard let self, self.arrivals == mine, self.arrival != nil else { return }
                self.cutArrival()
            }
        }
        sketchLayer.opacity = 0
        CATransaction.commit()
        sketchPill.isHidden = true
    }

    /// The fade is over, or something else has taken the stage: the sketch is let go of.
    private func cutArrival() {
        arrival = nil
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        sketchLayer.isHidden = true
        sketchLayer.contents = nil
        sketchLayer.opacity = 1
        CATransaction.commit()
        studio.settleArrival()
    }
}

/// Where everything goes.
extension StudioStageView {
    override func layout() {
        super.layout()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        defer { CATransaction.commit() }
        let area = NSRect(
            x: StudioTheme.stageMargin, y: StudioTheme.captionBand,
            width: max(0, bounds.width - 2 * StudioTheme.stageMargin),
            height: max(0, bounds.height - StudioTheme.captionBand - bottomReserve))
        pictureRect = Self.fit(aspect: shape, in: area)
        for layer in [picture, sketchLayer] { layer.frame = pictureRect }
        dash.frame = pictureRect
        dash.path = CGPath(
            roundedRect: CGRect(origin: .zero, size: pictureRect.size).insetBy(dx: 0.5, dy: 0.5),
            cornerWidth: StudioTheme.pictureRadius, cornerHeight: StudioTheme.pictureRadius,
            transform: nil)
        layoutCaption()
        layoutPills()
        layoutSentences()
        if !capsule.isHidden {
            let size = capsule.fitting(maxWidth: max(0, bounds.width - 2 * StudioTheme.stageMargin))
            capsule.frame = NSRect(
                x: pictureRect.midX - size.width / 2,
                y: pictureRect.maxY - StudioTheme.capsuleLift - size.height, width: size.width,
                height: size.height)
        }
        layoutProgress(job?.reached() ?? 0)
    }

    private func layoutCaption() {
        let height = StudioTheme.height(of: .panelFootnote)
        let dot: CGFloat = clockDot.isHidden ? 0 : 18
        let width = min(bounds.width - 2 * StudioTheme.stageMargin - dot, fittedCaptionWidth() + 14)
        let x = (bounds.width - width - dot) / 2
        let y = (StudioTheme.captionBand - 8 - height) / 2 + 4
        clockDot.frame = NSRect(x: x, y: y - 1, width: dot, height: height + 2)
        caption.frame = NSRect(x: x + dot, y: y, width: width, height: height)
    }

    /// The caption's own width, remembered by its words: the stage is laid out on every frame of a
    /// render, and a sentence that has not changed measures the same as it did last time.
    private func fittedCaptionWidth() -> CGFloat {
        let font = caption.font?.pointSize ?? 0
        if let captionFit, captionFit.text == caption.stringValue, captionFit.font == font {
            return captionFit.width
        }
        let width = ceil(caption.intrinsicContentSize.width)
        captionFit = (text: caption.stringValue, font: font, width: width, dot: !clockDot.isHidden)
        return width
    }

    private func layoutPills() {
        if !sketchPill.isHidden {
            let pill = sketchPill.fittingSize
            sketchPill.frame = NSRect(
                x: pictureRect.minX + 12, y: pictureRect.minY + 12, width: pill.width, height: pill.height)
        }
        if !dropNote.isHidden {
            let note = dropNote.fittingSize
            dropNote.frame = NSRect(
                x: pictureRect.midX - note.width / 2, y: pictureRect.minY + 16, width: note.width,
                height: note.height)
        }
    }

    /// The one sentence in the middle of the stage, whichever it is. A card stands clear of the verbs
    /// of the picture it is about.
    private func layoutSentences() {
        if !invitation.isHidden {
            let size = invitation.fitting(
                NSSize(
                    width: min(max(pictureRect.width - 40, 0), 720),
                    height: max(0, pictureRect.height - 24)))
            invitation.frame = NSRect(
                x: pictureRect.midX - size.width / 2, y: pictureRect.midY - size.height / 2,
                width: size.width, height: size.height)
            invitation.needsLayout = true
        }
        let foot = capsule.isHidden ? 0 : StudioTheme.capsuleHeight + StudioTheme.capsuleLift + 8
        let midY = pictureRect.minY + max(0, pictureRect.height - foot) / 2
        if !status.isHidden {
            let size = status.fitting(width: min(max(bounds.width - 96, 0), 520))
            status.frame = NSRect(
                x: pictureRect.midX - size.width / 2, y: midY - size.height / 2, width: size.width,
                height: size.height)
        }
        if !failure.isHidden {
            let size = failure.fitting(width: min(max(bounds.width - 96, 0), 520))
            failure.frame = NSRect(
                x: pictureRect.midX - size.width / 2,
                y: max(StudioTheme.captionBand, midY - size.height / 2), width: size.width,
                height: size.height)
        }
    }

    private func layoutProgress(_ fraction: Double) {
        let y = pictureRect.maxY - StudioTheme.progressThickness
        track.frame = CGRect(
            x: pictureRect.minX, y: y, width: pictureRect.width, height: StudioTheme.progressThickness)
        fill.frame = CGRect(
            x: pictureRect.minX, y: y, width: pictureRect.width * CGFloat(max(0, min(1, fraction))),
            height: StudioTheme.progressThickness)
    }

    static func fit(aspect: Double, in area: NSRect) -> NSRect {
        guard area.width > 0, area.height > 0, aspect > 0 else { return area }
        var width = area.width
        var height = width / aspect
        if height > area.height {
            height = area.height
            width = height * aspect
        }
        return NSRect(
            x: area.minX + (area.width - width) / 2, y: area.minY + (area.height - height) / 2,
            width: width.rounded(), height: height.rounded())
    }
}

/// Opening and playing what stands on it are on the capsule under it.
extension StudioStageView: KeyTwin {}
