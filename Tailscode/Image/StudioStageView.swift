import MidgarCore
import TailscodeCore
import TailscodeMetal
import UIKit

/// The room: all of the screen, with an opening in it that pictures come out of.
///
/// At rest the opening breathes and says what can be asked for. It takes the shape of what is being written
/// about, swallows whatever stood there when a render sets out, shows the picture coming up out of it a step
/// at a time, and breaks when it is done. Then the picture itself stands there, from edge to edge and under
/// everything else on the screen, and the opening costs nothing until it is wanted again.
///
/// Where there is a shelf to go along, a picture is dragged sideways to the one beside it, the way a photo is.
/// Where there is none on the stage, a finger goes through the light instead.
///
/// Frames are placed by hand rather than by constraints because the rectangle a render lands in is arithmetic
/// on the room there is and the shape asked for (`StudioOpening`), and a sketch replacing the last one must
/// change pixels and nothing else.
final class StudioStageView: UIView {
    var onOpen: (() -> Void)?
    var onStarter: ((Int) -> Void)?
    var onRemedy: ((Int) -> Void)?
    /// A press on a stage with nothing to open: somebody is done with the keyboard, or wants it.
    var onPress: (() -> Void)?
    /// A flick down on any stage: somebody is done with the keyboard.
    var onAside: (() -> Void)?
    /// Takes the stage one along the shelf. Without somebody to ask, the stage is not dragged.
    var onStep: ((Int) -> Void)?
    /// Whether there is anything that way.
    var canStep: ((Int) -> Bool)?
    /// A clip that came through the opening is the client's own to play from here on.
    var onRevealed: (() -> Void)?
    /// A clip's player, drawn in the same rectangle as the picture would be.
    let overlay = UIView()

    /// The part of the screen it has, as whoever stands the other parts on it says.
    var opening: StudioOpening? {
        didSet { if opening != oldValue { setNeedsLayout() } }
    }
    /// The open gallery lies over it, or the page there is before there is a machine. Nothing is drawn for nobody.
    var isUnderGallery = false { didSet { portal?.isUnseen = isCovered } }
    var isUnderPage = false { didSet { portal?.isUnseen = isCovered } }
    var isCovered: Bool { isUnderGallery || isUnderPage }

    static let cardRadius: CGFloat = 20
    private static let paintedRadius = 26.0
    private static let widestWords: CGFloat = 560
    /// Under this height the lines about a picture would take more than they say: the picture has it all.
    private static let wordsRoom: CGFloat = 190
    /// Under this one they are a line each, over a picture that has no height to give.
    private static let lowRoom: CGFloat = 340
    /// How far over the words the ground begins to come up.
    private static let rise: CGFloat = 84
    private static let workingGround: CGFloat = 0.82
    /// How much further from the words than from anything else a picture that is being painted keeps, for the
    /// light round it.
    private static let halo: CGFloat = 10

    let portal: PortalView?
    /// What a sideways drag moves: the picture alone. The light stays where it is.
    let carrier = UIView()
    let content = UIView()
    private let held = UIImageView()
    private let scrim = UIView()
    private let brow = StudioVeil(.top, most: 0.72)
    private let floor = StudioVeil(.bottom, most: 0.9)
    private let words = UIView()
    private let headline = UILabel()
    private let detail = UILabel()
    private let column = StudioStageColumn()
    private(set) lazy var slide = UIPanGestureRecognizer(target: self, action: #selector(slid))
    private(set) var state = StudioStageState()
    var light = StudioStageLight()
    var show = StudioStageShow()
    /// Where the opening is a circle, the frame a picture is painted in, and the one it ends up in.
    private var circle = CGRect.zero
    private var frameline = CGRect.zero
    private var place = StudioOpening.Place()

    /// The rectangle the picture is drawn in, for whatever takes hold of it: a menu, a drag, or the
    /// viewer it flies out to.
    var pictureView: UIView { content }
    var pictureCorner: CGFloat { content.layer.cornerRadius }

    override init(frame: CGRect) {
        portal = PortalView.isSupported ? PortalView(seed: .random(in: .min ... .max)) : nil
        super.init(frame: frame)
        backgroundColor = Theme.Color.background
        clipsToBounds = true

        content.clipsToBounds = true
        content.layer.cornerCurve = .continuous
        held.contentMode = .scaleAspectFill
        held.isAccessibilityElement = false
        scrim.backgroundColor = Theme.Color.background
        scrim.alpha = 0
        scrim.isUserInteractionEnabled = false
        overlay.isHidden = true
        [held, scrim, overlay].forEach(content.addSubview)
        content.isHidden = true

        headline.textAlignment = .center
        detail.textAlignment = .center
        detail.numberOfLines = 1
        words.isUserInteractionEnabled = false
        words.addSubview(headline)
        words.addSubview(detail)
        column.onStarter = { [weak self] index in self?.onStarter?(index) }
        column.onRemedy = { [weak self] index in self?.onRemedy?(index) }

        if let portal { addSubview(portal) }
        addSubview(carrier)
        carrier.addSubview(content)
        [brow, floor, words, column].forEach(addSubview)
        takeGestures()
        registerForTraitChanges([UITraitUserInterfaceStyle.self, ThemeIdentityTrait.self]) { (stage: Self, _) in
            stage.dress()
            stage.apply(stage.state)
        }
        dress()
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    #if DEBUG
        /// Says every second what the light cost, where `TAILSCODE_PORTAL_TALLY` asks for it.
        override func didMoveToWindow() {
            super.didMoveToWindow()
            guard window != nil, let portal, ProcessInfo.processInfo.environment["TAILSCODE_PORTAL_TALLY"] != nil
            else { return }
            Task { [weak self] in
                while self?.window != nil {
                    try? await Task.sleep(for: .seconds(1))
                    let cost = portal.tally(), frames = Double(max(cost.frames, 1))
                    MidgarLog.info(
                        "portal \(cost.frames) frames, \(cost.missed) missed, gpu \((cost.gpu / frames * 1e5).rounded() / 100) ms, cpu \((cost.cpu / frames * 1e5).rounded() / 100) ms, slowest \((cost.slowest * 1e5).rounded() / 100) ms, \(self?.state.face as Any)",
                        category: .ui)
                }
            }
        }
    #endif

    override func layoutSubviews() {
        super.layoutSubviews()
        portal?.frame = bounds
        brow.isHidden = bounds.isEmpty
        let room = opening ?? StudioOpening(clear: ColosseumRect(bounds), reach: ColosseumRect(bounds))
        let clear = CGRect(room.clear)
        let said = placeWords(in: clear)
        place = room.picture(ratio: Double(state.ratio), over: Double(said))
        frameline = CGRect(room.frame(ratio: Double(state.ratio), over: Double(said > 0 ? said + Self.halo : 0)))
        carrier.setFrameKeepingTransform(bounds)
        content.setFrameKeepingTransform(CGRect(place.rect))
        content.layer.cornerRadius = place.isCard ? Self.cardRadius : 0
        for part in [held, scrim, overlay] { part.frame = content.bounds }
        column.frame = bounds
        let calm = CGRect(room.calm(over: Double(said)))
        let left = column.isHidden ? calm : column.place(in: calm, frame: frameline)
        circle = left
        brow.frame = CGRect(x: 0, y: 0, width: bounds.width, height: clear.minY + Theme.Spacing.xl)
        let rise = min(Self.rise, clear.height * 0.2)
        let top = clear.maxY - said - rise
        floor.reach = rise + said * 0.3
        floor.frame = CGRect(x: 0, y: top, width: bounds.width, height: max(0, bounds.maxY - top))
        tellPortal()
    }

    /// Stands the words at the foot of the clear part and says how much of it they take.
    private func placeWords(in clear: CGRect) -> CGFloat {
        let isShort = clear.height < Self.wordsRoom && !state.isWorking
        let hasWords = !(headline.isHidden && detail.isHidden) && !isShort
        let isNew = words.isHidden
        words.isHidden = !hasWords
        guard hasWords else { return 0 }
        headline.numberOfLines = clear.height < Self.lowRoom ? 1 : 2
        let width = max(1, min(clear.width - 2 * Theme.Spacing.l, Self.widestWords))
        let room = CGSize(width: width, height: .greatestFiniteMagnitude)
        var top: CGFloat = 0
        UIView.performWithoutAnimation {
            for label in [headline, detail] where !label.isHidden {
                let height = ceil(label.sizeThatFits(room).height)
                label.frame = CGRect(x: 0, y: top, width: width, height: height)
                top += height + 2
            }
        }
        let height = top - 2
        let foot = CGRect(
            x: clear.midX - width / 2, y: clear.maxY - height - Theme.Spacing.s, width: width, height: height)
        guard isNew else {
            words.stand(in: foot)
            return height + Theme.Spacing.s + Theme.Spacing.xs
        }
        UIView.performWithoutAnimation { words.frame = foot }
        if window != nil, !show.isLanding {
            words.layer.opacity = 0
            hush(false)
        }
        return height + Theme.Spacing.s + Theme.Spacing.xs
    }

    func apply(_ next: StudioStageState) {
        let previous = state
        state = next
        write(next)
        column.apply(next)
        take(next, after: previous)
        shine()
        slide.isEnabled = onStep != nil && next.holdsPicture
        let isInteractive = next.face == .empty || next.face == .failed
        isAccessibilityElement = !isInteractive
        accessibilityLabel = next.spoken ?? next.sentence ?? next.caption
        accessibilityTraits = next.isOpenable
            ? [.image, .button] : (next.isWorking ? .updatesFrequently : .staticText)
        setNeedsLayout()
    }

    /// Takes in the size somebody reads at.
    func restyle() {
        column.restyle()
        apply(state)
    }

    /// One place for everything that is said about what is on the stage: what a finished picture was made from
    /// and what it cost, or what a render is doing and what for. A line that counts keeps its width.
    private func write(_ next: StudioStageState) {
        let line: String?
        let under: String?
        var ink = Theme.Color.label
        switch next.face {
        case .finished: (line, under) = (next.caption, next.facts)
        case .waiting: (line, under) = (next.sentence, next.note ?? next.caption)
        case .painting: (line, under) = (next.sentence, next.caption)
        case .stopped:
            (line, under) = (next.sentence, nil)
            ink = Theme.Color.warning
        case .empty, .failed: (line, under) = (nil, nil)
        }
        headline.isHidden = (line ?? "").isEmpty
        detail.isHidden = (under ?? "").isEmpty
        var face = Theme.Ramp.attributes(
            next.face == .finished ? .rowTitle : .rowTitleStrong, color: ink, alignment: .center)
        if next.isWorking, let font = face[.font] as? UIFont { face[.font] = font.monospacedDigits() }
        headline.attributedText = NSAttributedString(string: line ?? "", attributes: face)
        headline.lineBreakMode = .byTruncatingTail
        detail.attributedText = NSAttributedString(
            string: under ?? "",
            attributes: Theme.Ramp.attributes(.panelFootnote, color: Theme.Color.secondaryLabel, alignment: .center))
        detail.lineBreakMode = .byTruncatingTail
    }

    /// Puts pixels on the stage without a word about how they got there.
    func hold(_ picture: UIImage?) {
        if !Self.isSame(held.image, picture) { held.image = picture }
        held.isHidden = picture == nil
        overlay.isHidden = !state.overlayVisible
        scrim.alpha = picture == nil ? 0 : state.dim
        sinkLight()
    }

    /// The middle of the opening a render sets out from.
    var openingCentre: CGPoint { CGPoint(x: circle.midX, y: circle.midY) }

    /// Whether there is a picture under the bars and the words, which then need their ground. Words over a render
    /// that is out need less of it: what shines there is light, and it is to be seen going by.
    func sinkLight(animated: Bool = true) {
        let isUnder = !content.isHidden && !show.isLanding && !place.isCard
        let isOver = state.isWorking && !words.isHidden && !show.isLanding
        let moves = animated && window != nil
        brow.show(isUnder ? 1 : 0, animated: moves)
        floor.show(isUnder ? 1 : isOver ? Self.workingGround : 0, animated: moves)
    }

    /// Whether two images draw the same decoded picture, whichever wrapper each came in.
    static func isSame(_ one: UIImage?, _ other: UIImage?) -> Bool {
        if one === other { return true }
        guard let mine = one?.cgImage, let theirs = other?.cgImage else { return false }
        return mine === theirs
    }

    /// The words step back while a picture comes through, and are there again once it stands.
    func hush(_ isHushed: Bool) {
        words.layer.glide("opacity", to: Float(isHushed ? 0 : 1), in: window == nil ? 0 : isHushed ? 0.12 : 0.3)
    }

    /// Says to the opening where everything is now.
    private func tellPortal() {
        guard let portal, !bounds.isEmpty else { return }
        portal.read(
            PortalReading(
                phase: phase, seed: state.render.map(PortalTemper.seed) ?? 0, progress: show.progress(of: state),
                step: state.step, others: state.others,
                frame: phase == .holding ? place.rect : ColosseumRect(frameline),
                corner: phase == .holding ? (place.isCard ? Double(Self.cardRadius) : 0) : Self.paintedRadius,
                room: ColosseumRect(circle),
                well: ColosseumPoint(
                    x: opening.map { $0.clear.midX } ?? Double(bounds.midX), y: Double(wellHeight)),
                width: Double(bounds.width), height: Double(bounds.height),
                isStill: UIAccessibility.isReduceMotionEnabled))
        sinkLight()
    }

    /// Where the words are written, which is what falls into the opening once they are sent.
    private var wellHeight: CGFloat {
        guard let opening else { return bounds.maxY }
        return CGFloat(min(opening.reach.maxY + 56, Double(bounds.maxY)))
    }

    private var phase: PortalReading.Phase {
        switch state.face {
        case .empty: return state.isFramed ? .framed : .calling
        case .waiting: return state.render == nil ? .framed : state.isRipening ? .ripening : .summoning
        case .painting: return state.isRipening ? .ripening : .painting
        case .finished: return .holding
        case .failed: return state.picture == nil ? .spent : .holding
        case .stopped: return state.picture == nil ? .closed : .holding
        }
    }
}
