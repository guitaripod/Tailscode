import TailscodeCore
import UIKit

/// An agent's living face: the house whose model it thinks with as the main character on a tile
/// lit by what it is doing, and the program itself standing in the tile's upper corner where that
/// is another house's; a program thinking with its own house's model stands alone. It breathes,
/// blinks and glances at rest, thinks, works, waves for the person, celebrates, sweats a failure
/// and dozes once settled, every move decided by `FaceMotion` so it acts the same on every desk.
/// The board, an ask, an ending, a peek and every chat row wear it, and the unread dot stands in a
/// notch cut from the tile's lower corner. Each corner is cut out of the tile rather than painted
/// over, so the face sits on a card, a list or glass alike.
@MainActor
final class AgentFaceView: UIView {
    enum Size {
        case row, card, peek
        /// A chat row's face, its tile as wide as the row's type asks for.
        case list(CGFloat)

        var side: CGFloat {
            switch self {
            case .row: return 46
            case .card: return 50
            case .peek: return 72
            case .list(let side): return side
            }
        }

        /// How far the corner marks stand out past the tile.
        var notch: CGFloat { (side * 0.1).rounded() }

        /// The face's whole width and height: the tile and the notch its corners stand out by.
        var whole: CGFloat { side + notch }
    }

    private let size: Size
    private let initialLabel = UILabel()
    private let cornerLabel = UILabel()
    private let unreadDot = UIView()
    private var crest: AgentCrest?
    private var pose = FacePose.idle
    private var unread = false
    private var seed: String?
    private var motion = FaceMotion(seed: "")
    private var current: FaceFrame?
    private var inks: [FaceInk: CGColor] = [:]
    private var lastDrawn = -Double.infinity

    init(size: Size) {
        self.size = size
        super.init(frame: .zero)
        isUserInteractionEnabled = false
        isAccessibilityElement = false
        isOpaque = false
        backgroundColor = .clear
        contentMode = .redraw
        translatesAutoresizingMaskIntoConstraints = false
        build()
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    private func build() {
        let side = size.side
        initialLabel.font = .systemFont(ofSize: (side * 0.42).rounded(), weight: .bold)
        initialLabel.textAlignment = .center
        cornerLabel.font = .systemFont(ofSize: (side * 0.26).rounded(), weight: .bold)
        cornerLabel.textAlignment = .center
        let dot = FacePainter.dot(side: side, notch: size.notch)
        unreadDot.backgroundColor = Theme.Color.accent
        unreadDot.layer.cornerRadius = dot.dot / 2
        for view in [initialLabel, cornerLabel, unreadDot] {
            view.translatesAutoresizingMaskIntoConstraints = false
            view.isHidden = true
            addSubview(view)
        }
        let disc = FacePainter.layout(side: side, notch: size.notch, corner: true).disc ?? .zero
        NSLayoutConstraint.activate([
            widthAnchor.constraint(equalToConstant: size.whole),
            heightAnchor.constraint(equalToConstant: size.whole),
            initialLabel.centerXAnchor.constraint(equalTo: leadingAnchor, constant: side / 2),
            initialLabel.centerYAnchor.constraint(equalTo: topAnchor, constant: size.notch + side / 2),
            cornerLabel.centerXAnchor.constraint(equalTo: leadingAnchor, constant: disc.midX),
            cornerLabel.centerYAnchor.constraint(equalTo: topAnchor, constant: disc.midY),
            unreadDot.widthAnchor.constraint(equalToConstant: dot.dot),
            unreadDot.heightAnchor.constraint(equalToConstant: dot.dot),
            unreadDot.centerXAnchor.constraint(equalTo: leadingAnchor, constant: dot.disc.midX),
            unreadDot.centerYAnchor.constraint(equalTo: topAnchor, constant: dot.disc.midY),
        ])
        registerForTraitChanges([UITraitUserInterfaceStyle.self, ThemeIdentityTrait.self]) {
            (face: AgentFaceView, _) in
            face.resolveInks()
            face.render(at: CACurrentMediaTime())
        }
        NotificationCenter.default.addObserver(
            self, selector: #selector(motionPreferenceChanged),
            name: UIAccessibility.reduceMotionStatusDidChangeNotification, object: nil)
    }

    /// Wears `crest` acting out `icon`, or sitting at rest with the unread dot when nothing is
    /// going on and something is new; a settled agent dozes. `seed` (a conversation's id) keeps two
    /// faces side by side from moving in step, and `finishedAt` lets one first shown done celebrate
    /// only if its agent has only just finished.
    func show(
        _ crest: AgentCrest?, icon: ActivityIcon?, settled: Bool = false, unread: Bool = false, seed: String? = nil,
        finishedAt: Date? = nil
    ) {
        let pose = FacePose.read(icon, settled: settled)
        let seed = seed ?? crest?.name ?? ""
        if seed != self.seed {
            self.seed = seed
            motion = FaceMotion(seed: seed)
            lastDrawn = -.infinity
        }
        if let finishedAt { motion.finished(ago: Date().timeIntervalSince(finishedAt)) }
        let changed = crest != self.crest || pose != self.pose || unread != self.unread || current == nil
        self.pose = pose
        self.unread = unread
        if crest != self.crest {
            self.crest = crest
            resolveInks()
        }
        unreadDot.isHidden = !unread
        initialLabel.isHidden = crest?.hero != nil
        initialLabel.text = crest?.initial ?? "·"
        cornerLabel.isHidden = crest?.cornerInitial == nil
        cornerLabel.text = crest?.cornerInitial
        if changed { render(at: CACurrentMediaTime()) }
    }

    func prepareForReuse() {
        crest = nil
        seed = nil
        current = nil
        unread = false
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        if window == nil {
            FaceClock.shared.remove(self)
        } else {
            resolveInks()
            render(at: CACurrentMediaTime())
            FaceClock.shared.add(self)
        }
    }

    @objc private func motionPreferenceChanged() {
        render(at: CACurrentMediaTime())
    }

    /// Draws the next frame when the face is on screen and its pose's tempo says one is due.
    func tick(_ now: TimeInterval) {
        guard !UIAccessibility.isReduceMotionEnabled, isOnScreen,
            ActivityTuning.wantsFrame(at: now, lastDrawn: lastDrawn, rate: FaceMotion.frameRate(pose))
        else { return }
        render(at: now)
    }

    private var isOnScreen: Bool {
        guard let window, !window.isHidden else { return false }
        var view: UIView? = self
        while let at = view, at !== window {
            if at.isHidden || at.alpha < 0.01 { return false }
            view = at.superview
        }
        return window.bounds.intersects(convert(bounds, to: window))
    }

    private var dark: Bool { traitCollection.userInterfaceStyle == .dark }

    private func render(at now: TimeInterval) {
        lastDrawn = now
        current =
            UIAccessibility.isReduceMotionEnabled
            ? FaceMotion.still(pose, crest: crest, dark: dark)
            : motion.frame(at: now, pose: pose, crest: crest, dark: dark)
        let opacity = CGFloat(current?.tile.opacity ?? 1)
        initialLabel.alpha = opacity
        cornerLabel.alpha = opacity
        setNeedsDisplay()
    }

    private func resolveInks() {
        let traits = traitCollection
        var resolved: [FaceInk: CGColor] = [:]
        for ink in FaceInk.allCases { resolved[ink] = ink.color(crest: crest, traits: traits).cgColor }
        inks = resolved
        let hue = crest.map(Theme.Color.crest) ?? Theme.Color.secondaryLabel
        initialLabel.textColor = hue.resolvedColor(with: traits)
        cornerLabel.textColor = Theme.Color.label.resolvedColor(with: traits)
    }

    override func draw(_ rect: CGRect) {
        guard let frame = current, let context = UIGraphicsGetCurrentContext() else { return }
        let corner = crest?.corner != nil || crest?.cornerInitial != nil
        let layout = FacePainter.layout(side: size.side, notch: size.notch, corner: corner)
        let painter = FacePainter(
            tile: layout.tile, disc: layout.disc,
            notches: unread ? [FacePainter.dot(side: size.side, notch: size.notch).disc] : [],
            ink: { [inks] in inks[$0] ?? UIColor.label.cgColor }, dark: dark)
        painter.paint(frame, in: context)
    }
}

/// One display link for every living face on screen, at the tempo every mark in the app moves at,
/// running only while a face is in a window.
@MainActor
final class FaceClock: NSObject {
    static let shared = FaceClock()

    private let faces = NSHashTable<AgentFaceView>.weakObjects()
    private var link: CADisplayLink?

    func add(_ face: AgentFaceView) {
        faces.add(face)
        guard link == nil else { return }
        let link = CADisplayLink(target: self, selector: #selector(tick(_:)))
        link.runAtActivityTempo()
        link.add(to: .main, forMode: .common)
        self.link = link
    }

    func remove(_ face: AgentFaceView) {
        faces.remove(face)
        guard faces.allObjects.isEmpty else { return }
        link?.invalidate()
        link = nil
    }

    @objc private func tick(_ link: CADisplayLink) {
        let now = link.targetTimestamp
        for face in faces.allObjects { face.tick(now) }
    }
}

extension FaceInk {
    /// What this ink is under `traits` for a face wearing `crest`: live work in the colour every
    /// live mark in the app wears, the rest in the theme's own registers.
    func color(crest: AgentCrest?, traits: UITraitCollection) -> UIColor {
        switch self {
        case .crest: return (crest.map(Theme.Color.crest) ?? Theme.Color.secondaryLabel).resolvedColor(with: traits)
        case .hero:
            guard let crest, crest.inksHero, let hero = crest.hero else { return Theme.Color.label.resolvedColor(with: traits) }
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
        case .sweat:
            let canvas = traits.palette?.canvas ?? (traits.userInterfaceStyle == .dark ? "#1c1c1e" : "#ffffff")
            return UIColor.cached(hex: FaceInk.sweat(onCanvas: canvas)) ?? .systemBlue
        }
    }
}
