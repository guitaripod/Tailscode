import TailscodeCore
import TailscodeMetal
import UIKit

/// An agent's living face: the house whose model it thinks with as the main character, burning
/// with the aura its chat's effort gives off, and the program itself standing in a disc cut from
/// the face's upper corner where that is another house's; a program thinking with its own house's
/// model stands alone. It breathes, blinks and glances at rest, thinks, works, waves for the
/// person, celebrates, sweats a failure and dozes once settled, every move decided by
/// `FaceMotion` so it acts the same on every desk. The board, an ask, an ending, a peek, the chat
/// header and every chat row wear it, and the unread dot stands in a notch cut from the lower
/// corner. `FaceClock` has all of it printed by the GPU into one picture (`FacePrinter`), every face on
/// screen in one go, and the screen shows that picture as it was drawn. Until the first of them is there, and
/// for a face that holds still, is held up or transforms, the character, its aura and its glow are
/// painted instead, each on a layer of its own. A hot phone draws its faces a third as often, and one
/// at its limit or saving power holds them still.
@MainActor
final class AgentFaceView: UIView {
    enum Size: Equatable {
        case row, card, peek
        /// The face leading an open chat's title.
        case header
        /// The face alone in the middle of a floating bar, its square this wide and its character
        /// filling more of it than any other face's, with the flames kept to what the bar leaves.
        case bar(CGFloat)
        /// Ironwit keeping watch over an empty board.
        case keeper
        /// A chat row's face, as wide as the row's type asks for.
        case list(CGFloat)
        /// An avatar shown off on its pack's page or its own, at whatever size stands there.
        case shown(CGFloat)
        /// The face a transformation lifts out of the chat's header and powers up at this size.
        case stage(CGFloat)
        /// The agent on the keyboard's row of levels, at the size it is held up at over a pressed key.
        case key(CGFloat)

        var side: CGFloat {
            switch self {
            case .row: return 46
            case .card: return 50
            case .peek: return 72
            case .header: return 40
            case .keeper: return 88
            case .list(let side), .stage(let side), .bar(let side), .key(let side), .shown(let side): return side
            }
        }

        /// The place a face this size stands in, whose share of power it wears: the open chat's own,
        /// the one lifted out to transform, the keyboard's, and the lists' for every other.
        var area: PowerArea {
            switch self {
            case .header, .bar: return .chat
            case .stage: return .send
            case .key: return .keys
            case .row, .card, .peek, .keeper, .list, .shown: return .lists
            }
        }

        /// How far the face stands past the side its place is measured by, toward the line above.
        var notch: CGFloat {
            switch self {
            case .bar, .key: return 0
            default: return (side * 0.1).rounded()
            }
        }

        /// The face's whole width and height: its square.
        var whole: CGFloat { side + notch }

        /// How far past its square the face's aura burns.
        var bleed: CGFloat {
            if case .stage = self { return (whole * FaceLift.bleed).rounded(.up) }
            return FacePainter.bleed(side: whole)
        }

        /// The share of the square the character is drawn across.
        var heroShare: CGFloat {
            if case .bar = self { return FacePainter.barHeroShare }
            return FacePainter.heroShare
        }

        /// The room the aura has: what it is painted on, and in a chat's row the card's own edges
        /// and the words beside it.
        var room: AuraBounds {
            let above: CGFloat, left: CGFloat, right: CGFloat
            switch self {
            case .list: (above, left, right) = (Theme.Spacing.s, Theme.Spacing.s, Theme.Spacing.xs - 1)
            case .bar: (above, left, right) = (Theme.Spacing.s, bleed, bleed)
            case .stage:
                let around = (whole * FaceLift.room()).rounded(.up)
                (above, left, right) = (around, around, around)
            default: (above, left, right) = (bleed, bleed, bleed)
            }
            return AuraBounds(side: whole, heroShare: heroShare, above: above, left: left, right: right)
        }
    }

    private var size: Size
    /// The side of the square a face on the stage would need to draw its character as large as this one's.
    var drawnSide: CGFloat { size.whole * size.heroShare / FacePainter.heroShare }
    private var sides: [NSLayoutConstraint] = []
    private let printLayer = CALayer()
    /// What the GPU keeps of the face from one beat to the next, and the pictures it takes turns with.
    private var sitter = FaceSitter()
    private let plates = FacePlates()
    /// Whether what is on the screen was printed.
    private(set) var isPrinted = false
    private let glow = FaceGlowLayer()
    private let auraLayer = CALayer()
    private let characterLayer = CALayer()
    private let frontLayer = CALayer()
    private let initialLabel = UILabel()
    private let cornerLabel = UILabel()
    private let unreadDot = UIView()
    private var hourglass: HourglassView?
    private(set) var crest: AgentCrest?
    private var ironwit = false
    private var pose = FacePose.idle
    private var badge = FaceBadge.none
    private var seed: String?
    private var motion: FaceMotion
    private let power: Power?
    private var watch: PowerWatch?
    private var current: FaceFrame?
    /// The frame the character on screen, or on its way there, was painted from.
    private var painted: FaceFrame?
    private var orderedAura: Int?
    private var hungAura: Int?
    /// Which showing of the face this is: a picture ordered before the face was last told what to
    /// wear is of somebody else and is dropped.
    private var showing = 0
    /// Which one it was when its next picture was sent to be printed.
    private var asked = 0
    private var needsPicture = false
    private var inks: [FaceInk: CGColor] = [:]
    /// The same as the GPU takes them.
    private var dyes: [SIMD4<Float>] = []
    private var lastDrawn = -Double.infinity
    /// Whether the face is transforming, which paints the character across the aura's whole reach
    /// and at the display's own rate until it is done.
    private(set) var evolving = false
    /// Whether a finger holds the face up to be looked at. It is drawn then as a transformation is, as often as
    /// the clock beats, its flames running from one drawing into the next.
    var isHeldUp = false {
        didSet {
            guard isHeldUp != oldValue else { return }
            motion.isFluid = isHeldUp
            showing += 1
            FaceClock.shared.tempoMayHaveChanged()
        }
    }
    /// Whether the face is drawn ahead of the others and more often: held up, or transforming.
    var isHurried: Bool { evolving || isHeldUp }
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
        isUserInteractionEnabled = false
        isAccessibilityElement = false
        isOpaque = false
        backgroundColor = .clear
        translatesAutoresizingMaskIntoConstraints = false
        build()
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    private func build() {
        printLayer.contentsGravity = .resize
        layer.addSublayer(printLayer)
        layer.addSublayer(glow.layer)
        for painted in [auraLayer, characterLayer, frontLayer] {
            painted.contentsGravity = .resize
            layer.addSublayer(painted)
        }
        initialLabel.textAlignment = .center
        cornerLabel.textAlignment = .center
        unreadDot.backgroundColor = Theme.Color.accent
        for view in [initialLabel, cornerLabel, unreadDot] {
            view.isHidden = true
            addSubview(view)
        }
        sides = [
            widthAnchor.constraint(equalToConstant: size.whole),
            heightAnchor.constraint(equalToConstant: size.whole),
        ]
        NSLayoutConstraint.activate(sides)
        registerForTraitChanges([UITraitUserInterfaceStyle.self, ThemeIdentityTrait.self]) {
            (face: AgentFaceView, _) in
            face.resolveInks()
            face.render(at: CACurrentMediaTime())
        }
        NotificationCenter.default.addObserver(
            self, selector: #selector(motionPreferenceChanged),
            name: UIAccessibility.reduceMotionStatusDidChangeNotification, object: nil)
        watch = PowerWatch { [weak self] in self?.dress() }
    }

    /// Draws the face again as power is set now, for one that holds still or was last drawn before
    /// the setting changed.
    func dress() {
        guard current != nil else { return }
        forgetAura()
        render(at: CACurrentMediaTime())
    }

    #if DEBUG
        /// Whether the aura of what the face was last told to wear has been painted and is on it.
        var wearsItsAura: Bool { isPrinted || hungAura != nil }
        /// How many pictures of the character and of its aura have been put on screen.
        private(set) var drawn = (characters: 0, auras: 0)
    #endif

    /// How far past its square the face's aura may be drawn.
    var bleed: CGFloat { size.bleed }

    /// Has the face stand at another size, for one whose bar grows, shrinks or gains a title.
    func stand(at size: Size) {
        guard size != self.size else { return }
        self.size = size
        for side in sides { side.constant = size.whole }
        moveAnew()
        forgetAura()
        render(at: CACurrentMediaTime())
    }

    /// Starts the motion over, for a face that stands for another conversation or at another size.
    private func moveAnew() {
        motion = FaceMotion(seed: seed ?? "", room: size.room, area: size.area, power: power)
        motion.isFluid = isHeldUp
        lastDrawn = -.infinity
    }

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
            badge: FaceBadge.read(icon, unread: unread), seed: seed, finishedAt: finishedAt)
    }

    /// Wears Ironwit, who keeps watch over the board, acting out `pose`.
    func showIronwit(_ pose: FacePose, seed: String = "ironwit") {
        wear(nil, ironwit: true, pose: pose, badge: .none, seed: seed, finishedAt: nil)
    }

    private func wear(
        _ crest: AgentCrest?, ironwit: Bool, pose: FacePose, badge: FaceBadge, seed: String?, finishedAt: Date?
    ) {
        let seed = seed ?? crest?.name ?? ""
        if seed != self.seed {
            self.seed = seed
            moveAnew()
        }
        if let finishedAt { motion.finished(ago: Date().timeIntervalSince(finishedAt)) }
        let changed =
            crest != self.crest || ironwit != self.ironwit || pose != self.pose || badge != self.badge
            || current == nil
        let isSomebodyElse = crest != self.crest || ironwit != self.ironwit || seed != self.seed
        if isSomebodyElse || badge != self.badge { forgetAura() }
        self.pose = pose
        self.badge = badge
        self.ironwit = ironwit
        if crest != self.crest {
            self.crest = crest
            resolveInks()
        }
        unreadDot.isHidden = badge != .unread
        turnHourglass()
        initialLabel.isHidden = ironwit || crest?.hero != nil
        initialLabel.text = crest?.initial ?? "·"
        cornerLabel.isHidden = ironwit || crest?.cornerInitial == nil
        cornerLabel.text = crest?.cornerInitial
        setNeedsLayout()
        guard changed else { return }
        if isSomebodyElse { takeDown() }
        render(at: CACurrentMediaTime())
    }

    func prepareForReuse() {
        crest = nil
        ironwit = false
        seed = nil
        current = nil
        takeDown()
        forgetAura()
        badge = .none
        turnHourglass()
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
        mark.isHidden = false
        mark.color = badge.tone.color
        mark.runs = badge == .hourglass(runs: true)
    }

    /// A screen that is come back to brings all its faces into the window at once, in the first frame
    /// of the way back. One whose inks are what they were keeps the picture it left with, and the
    /// clock moves it on from there; only the others are painted again.
    override func didMoveToWindow() {
        super.didMoveToWindow()
        if window == nil {
            FaceClock.shared.remove(self)
            plates.rest()
        } else {
            if resolveInks() || (painted == nil && !isPrinted) { render(at: CACurrentMediaTime()) }
            FaceClock.shared.add(self)
        }
    }

    @objc private func motionPreferenceChanged() {
        render(at: CACurrentMediaTime())
    }

    /// Shows the face as it stands now that the phone asks for stillness, or no longer does.
    func stillnessChanged() {
        render(at: CACurrentMediaTime())
    }

    /// A finer page of the sculptures has come: the character is drawn again with it, now if it holds still and
    /// otherwise with its next frame.
    func sculptureCame() {
        painted = nil
        sitter = FaceSitter()
        guard holdsStill else { return }
        needsPicture = true
        setNeedsLayout()
    }

    /// Whether the face holds one resting picture. A transformation is a moment somebody asked for, and so is a
    /// face held up, so only Reduce Motion holds one of those.
    private var holdsStill: Bool {
        #if DEBUG
            if HeatBench.isWithout(.faces) { return true }
        #endif
        return UIAccessibility.isReduceMotionEnabled || (FaceClock.shared.isCalm && size.area != .send && !isHeldUp)
    }

    /// The next picture the face wants, when it is on screen, its pose's tempo says a frame is due,
    /// every beat of the clock while it is hurried, and the frame would look any different from the
    /// one on screen.
    func order(at now: TimeInterval) -> FaceOrder? {
        let rate = isHurried ? FaceFrame.evolutionFrameRate : FaceClock.shared.rate(for: pose) ?? FaceMotion.frameRate(pose)
        guard !holdsStill, isOnScreen, geometry.box.width > 0,
            ActivityTuning.wantsFrame(at: now, lastDrawn: lastDrawn, rate: rate)
        else { return nil }
        advance(to: now)
        return order()
    }

    /// Whether the GPU draws it from its next beat on. One that is held up or transforming is painted at twice the tempo,
    /// one out of sight at once, and one that holds still only once.
    var isPrintable: Bool { FaceClock.shared.prints && !isHurried && size.area != .send && isDrawn && !holdsStill }

    /// The same as `order(at:)` for a face that is printed: where it stands next is worked out with the printing.
    func ask(at now: TimeInterval) -> FacePrinter.Order? {
        let rate = FaceClock.shared.rate(for: pose) ?? FaceMotion.frameRate(pose)
        guard isOnScreen, geometry.box.width > 0, !dyes.isEmpty, ActivityTuning.wantsFrame(at: now, lastDrawn: lastDrawn, rate: rate) else { return nil }
        lastDrawn = now
        asked = showing
        return FacePrinter.Order(
            ask: FaceAsk(
                sitter: sitter, motion: motion, time: now * pace, pose: pose, cast: cast, dark: dark, seat: seat, inks: dyes, showing: showing),
            plates: plates)
    }

    /// Where the face stands in its picture, in the picture's pixels.
    private var seat: FaceSeat {
        let geometry = geometry, canvas = canvas, scale = max(1, traitCollection.displayScale)
        func round(_ disc: CGRect) -> FaceSeat.Round {
            FaceSeat.Round(x: (disc.midX - canvas.minX) * scale, y: (disc.midY - canvas.minY) * scale, radius: disc.width / 2 * scale)
        }
        return FaceSeat(
            width: Int((canvas.width * scale).rounded(.up)), height: Int((canvas.height * scale).rounded(.up)), x: (geometry.box.minX - canvas.minX) * scale,
            y: (geometry.box.minY - canvas.minY) * scale, side: geometry.box.width * scale, heroShare: size.heroShare, disc: geometry.disc.map(round),
            notches: geometry.badge.map { [round($0.disc)] } ?? [])
    }

    /// Whether anybody could see it: in a window, nothing round it hidden, and inside the glass.
    var isOnScreen: Bool {
        guard isDrawn, let window else { return false }
        return window.bounds.intersects(convert(bounds, to: window))
    }

    private var dark: Bool { traitCollection.userInterfaceStyle == .dark }

    private var hasCorner: Bool { !ironwit && (crest?.corner != nil || crest?.cornerInitial != nil) }

    /// Where the face's square, the corner mark's disc and what stands in the lower corner are.
    private var geometry: (box: CGRect, disc: CGRect?, badge: (mark: CGFloat, disc: CGRect)?) {
        let layout = FacePainter.layout(side: size.whole, corner: hasCorner)
        return (layout.box, layout.disc, FacePainter.badge(badge, side: size.whole))
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let geometry = geometry
        let side = geometry.box.width
        guard side > 0 else { return }
        layCanvas()
        let big = UIFont.systemFont(ofSize: (side * 0.42).rounded(), weight: .bold)
        if initialLabel.font != big { initialLabel.font = big }
        let small = UIFont.systemFont(ofSize: max(6, (side * 0.24).rounded()), weight: .bold)
        if cornerLabel.font != small { cornerLabel.font = small }
        initialLabel.sizeToFit()
        initialLabel.center = CGPoint(x: geometry.box.midX, y: geometry.box.midY)
        let disc = geometry.disc ?? FacePainter.layout(side: side, corner: true).disc ?? .zero
        cornerLabel.sizeToFit()
        cornerLabel.center = CGPoint(x: disc.midX, y: disc.midY)
        if let badge = geometry.badge {
            for mark in [unreadDot, hourglass].compactMap({ $0 }) {
                mark.bounds = CGRect(x: 0, y: 0, width: badge.mark, height: badge.mark)
                mark.center = CGPoint(x: badge.disc.midX, y: badge.disc.midY)
            }
            unreadDot.layer.cornerRadius = badge.mark / 2
        }
        if needsPicture { paintNow() }
    }

    /// Has the layers the aura is painted on stand where the face's size puts them.
    private func layCanvas() {
        let canvas = canvas
        guard auraLayer.frame != canvas else { return }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        glow.layer.frame = canvas
        auraLayer.frame = canvas
        frontLayer.frame = canvas
        CATransaction.commit()
        forgetAura()
        needsPicture = true
    }

    private var cast: FaceCast { ironwit ? .ironwit : .agent(crest) }

    /// Moves the face to `now` outside the clock's beat, for what it wears or stands on having
    /// changed: painted once, with the layout that comes before it is next seen.
    ///
    /// One that was printed keeps that picture for the beat or two until the next, rather than be painted meanwhile
    /// without its fire.
    private func render(at now: TimeInterval) {
        showing += 1
        guard !isPrinted || !isPrintable else {
            lastDrawn = -.infinity
            return setNeedsLayout()
        }
        orderedAura = hungAura
        painted = nil
        advance(to: now)
        needsPicture = true
        setNeedsLayout()
        paintHidden()
    }

    /// Paints a face hidden in its window without waiting for a layout, which a hidden view is not given: the
    /// title's, out powering up, would come back in the fire it left until its aura had been painted.
    private func paintHidden() {
        guard window != nil, !isDrawn else { return }
        layCanvas()
        paintNow()
    }

    private func advance(to now: TimeInterval) {
        lastDrawn = now
        current =
            holdsStill
            ? FaceMotion.still(pose, cast: cast, dark: dark, room: size.room, area: size.area, power: power)
            : motion.frame(at: now * pace, pose: pose, cast: cast, dark: dark, seen: isDrawn)
        evolving = current?.evolving ?? false
    }

    private func forgetAura() {
        orderedAura = nil
        hungAura = nil
    }

    /// What is left to paint of the frame the face stands at, or nothing when the one on screen
    /// looks the same: the character once some part of it has moved a quarter of a pixel, and the
    /// aura once its drawing changed.
    private func order() -> FaceOrder? {
        guard let frame = current else { return nil }
        let scale = max(1, traitCollection.displayScale)
        let place = evolving ? canvas : faceRect
        let character = painter(in: place)
        let still = painted.map { frame.looksLike($0, within: 0.25 / Double(character.unit * scale)) } ?? false
        if !still { painted = frame }
        var plate: FaceAuraPress.Plate?
        if frame.aura.drawing != orderedAura {
            orderedAura = frame.aura.drawing
            let painter = painter(in: canvas)
            plate = FaceAuraPress.Plate(
                size: canvas.size, scale: FaceAuraPress.scale(for: scale), box: painter.box, disc: painter.disc,
                notches: painter.notches, heroShare: painter.heroShare, dark: dark, glows: false)
        }
        guard !still || plate != nil else { return nil }
        return FaceOrder(
            frame: frame, painter: still ? nil : character, place: place, scale: scale, plate: plate, showing: showing)
    }

    /// Paints the character here and now, so a face is never seen without one, and has its aura
    /// follow from off the main thread. A beat of the clock may have ordered this very frame already,
    /// before the face was laid out, and its picture is then still on its way.
    private func paintNow() {
        needsPicture = false
        painted = nil
        guard let order = order() else { return }
        hang(order.character())
        guard let plate = order.plate, !isPrintable else { return }
        FaceAuraPress.shared.paint(order.frame.aura, on: plate) { [weak self, showing] picture in
            guard let self, showing == self.showing, picture.drawing == self.orderedAura else { return }
            self.hang(aura: picture, of: order.frame, on: plate)
        }
    }

    /// Puts a printed picture on screen and takes the painted one off, and moves the face on to where it stands in it,
    /// unless it has been told something else since or is painted again by now.
    func hang(_ print: FacePrinter.Print) {
        guard asked == showing, isPrintable, !print.failed else {
            if let plate = print.plate { plates.drop(plate) }
            sitter = FaceSitter()
            return
        }
        motion = print.answer.motion
        evolving = print.answer.evolves
        fade(to: Float(print.answer.opacity))
        guard let plate = print.plate else { return }
        let scale = max(1, traitCollection.displayScale)
        printLayer.frame = CGRect(origin: canvas.origin, size: CGSize(width: CGFloat(plate.width) / scale, height: CGFloat(plate.height) / scale))
        printLayer.contents = plate.surface
        plates.hang(plate)
        #if DEBUG
            drawn.characters += 1
            drawn.auras += 1
        #endif
        guard !isPrinted else { return }
        isPrinted = true
        for layer in [characterLayer, auraLayer, frontLayer] { layer.contents = nil }
        glow.show([])
        forgetAura()
        painted = nil
    }

    /// Takes the printed picture off the screen, for one that is painted in its place.
    private func takeDown() {
        guard isPrinted else { return }
        isPrinted = false
        sitter = FaceSitter()
        plates.clear()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        printLayer.contents = nil
        CATransaction.commit()
        forgetAura()
    }

    /// Lets go of every picture but the one on the screen.
    func relieve() { plates.rest() }

    /// How far the whole face steps back. What is painted of the character has it in the picture.
    private func fade(to opacity: Float) {
        guard auraLayer.opacity != opacity || printLayer.opacity != opacity else { return }
        for faded in [printLayer, auraLayer, frontLayer, glow.layer] { faded.opacity = opacity }
        initialLabel.alpha = CGFloat(opacity)
        cornerLabel.alpha = CGFloat(opacity)
    }

    /// Puts a painted picture on screen, unless the face has been told something else since.
    func hang(_ picture: FacePicture) {
        guard picture.order.showing == showing else { return }
        let order = picture.order
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        takeDown()
        if order.painter != nil {
            characterLayer.frame = order.place
            characterLayer.contents = picture.character
            #if DEBUG
                drawn.characters += 1
            #endif
        }
        fade(to: Float(order.frame.opacity))
        if let aura = picture.aura, let plate = order.plate { hang(aura: aura, of: order.frame, on: plate) }
        CATransaction.commit()
    }

    private func hang(aura picture: FaceAuraPress.Picture, of frame: FaceFrame, on plate: FaceAuraPress.Plate) {
        hungAura = picture.drawing
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        glow.show(painter(in: canvas).glowCircles(frame.aura))
        auraLayer.contents = picture.behind
        frontLayer.contents = picture.front
        #if DEBUG
            drawn.auras += 1
        #endif
        CATransaction.commit()
    }

    /// Reads the inks for the traits it stands in, and says whether any of them is another than before.
    @discardableResult
    private func resolveInks() -> Bool {
        let traits = traitCollection
        var resolved: [FaceInk: CGColor] = [:]
        for ink in FaceInk.allCases { resolved[ink] = ink.color(crest: crest, traits: traits).cgColor }
        guard resolved != inks else { return false }
        inks = resolved
        dyes = FaceInk.allCases.map { resolved[$0]?.dye ?? SIMD4(1, 1, 1, 1) }
        let hue = crest.map(Theme.Color.crest) ?? Theme.Color.secondaryLabel
        initialLabel.textColor = hue.resolvedColor(with: traits)
        cornerLabel.textColor = Theme.Color.label.resolvedColor(with: traits)
        forgetAura()
        return true
    }

    /// What the aura is painted on: the face's square and as far past it as the aura burns.
    private var canvas: CGRect { geometry.box.insetBy(dx: -size.bleed, dy: -size.bleed) }

    /// Where the character is painted: the face's square, and above it the room what flies off the
    /// character's head rises into.
    private var faceRect: CGRect {
        let box = geometry.box
        let lift = (box.height * 0.12).rounded(.up)
        return CGRect(x: box.minX, y: box.minY - lift, width: box.width, height: box.height + lift)
    }

    /// The painter for a layer standing at `place` in the face.
    private func painter(in place: CGRect) -> FacePainter {
        let geometry = geometry
        let shift = CGAffineTransform(translationX: -place.minX, y: -place.minY)
        var painter = FacePainter(
            box: geometry.box.applying(shift), disc: geometry.disc?.applying(shift),
            notches: geometry.badge.map { [$0.disc.applying(shift)] } ?? [],
            ink: { [inks, plain = UIColor.label.cgColor] in inks[$0] ?? plain }, dark: dark)
        painter.heroShare = size.heroShare
        return painter
    }
}

/// The glow an aura throws, lit by radial gradient layers the GPU draws, so the softest and widest
/// part of an aura costs the main thread nothing to paint.
@MainActor
private final class FaceGlowLayer {
    let layer = CALayer()
    private var lit: [CAGradientLayer] = []

    func show(_ circles: [(center: CGPoint, radius: CGFloat, color: CGColor, alpha: CGFloat)]) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        while lit.count < circles.count {
            let gradient = CAGradientLayer()
            gradient.type = .radial
            gradient.startPoint = CGPoint(x: 0.5, y: 0.5)
            gradient.endPoint = CGPoint(x: 1, y: 1)
            gradient.locations = FacePainter.glowStops.map { NSNumber(value: Double($0.location)) }
            layer.addSublayer(gradient)
            lit.append(gradient)
        }
        for (index, gradient) in lit.enumerated() {
            guard index < circles.count else {
                gradient.isHidden = true
                continue
            }
            let circle = circles[index]
            gradient.isHidden = false
            gradient.frame = CGRect(
                x: circle.center.x - circle.radius, y: circle.center.y - circle.radius, width: 2 * circle.radius,
                height: 2 * circle.radius)
            gradient.colors = FacePainter.glowStops.map { stop -> Any in
                circle.color.copy(alpha: circle.alpha * stop.share) ?? circle.color
            }
        }
        CATransaction.commit()
    }
}

extension FaceInk {
    /// What this ink is under `traits` for a face wearing `crest`: live work in the colour every
    /// live mark in the app wears, the rest in the theme's own registers.
    func color(crest: AgentCrest?, traits: UITraitCollection) -> UIColor {
        switch self {
        case .crest: return (crest.map(Theme.Color.crest) ?? Theme.Color.secondaryLabel).resolvedColor(with: traits)
        case .hero:
            guard let crest, crest.inksHero, let hero = crest.hero else {
                return traits.palette.flatMap { UIColor.cached(hex: $0.faceInk) } ?? Theme.Color.label.resolvedColor(with: traits)
            }
            return Theme.Color.brandMark(hero).resolvedColor(with: traits)
        case .corner:
            guard let corner = crest?.corner else { return Theme.Color.label.resolvedColor(with: traits) }
            return Theme.Color.brandMark(corner).resolvedColor(with: traits)
        case .accent: return Theme.Color.success.resolvedColor(with: traits)
        case .accentDim:
            return traits.palette.flatMap { UIColor.cached(hex: $0.accentDim) } ?? UIColor.systemTeal.resolvedColor(with: traits)
        case .warn: return Theme.Color.warning.resolvedColor(with: traits)
        case .danger: return Theme.Color.danger.resolvedColor(with: traits)
        case .text: return Theme.Color.label.resolvedColor(with: traits)
        case .textDim: return Theme.Color.secondaryLabel.resolvedColor(with: traits)
        case .info: return Theme.Color.info.resolvedColor(with: traits)
        case .special: return Theme.Color.special.resolvedColor(with: traits)
        case .sweat, .iron, .ember:
            let canvas = traits.palette?.canvas ?? (traits.userInterfaceStyle == .dark ? "#1c1c1e" : "#ffffff")
            return held(onCanvas: canvas).flatMap(UIColor.cached(hex:)) ?? .systemBlue
        }
    }
}
