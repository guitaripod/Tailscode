import MidgarCore
import TailscodeCore
import TailscodeMetal
import UIKit

/// A small window into the Colosseum among other things: whichever of its rooms was looked into last, with the agents
/// there is most to see of, and nothing in it to read or to press. What fights in it is true, so it holds the tower,
/// but only while it can really be seen and has been for a moment: under a sheet, behind the shut sidebar or in the
/// background it asks nobody anything and draws nothing, and left alone for a while it lets go of what the GPU kept for
/// it. Its last picture stands in its place meanwhile, so whoever comes back finds the fight and never an empty frame.
/// For whoever asked for less motion, in Low Power Mode and on a hot device it stands still.
@MainActor
final class ColosseumGlimpseView: UIView {
    /// What can cover it while it stays in its window.
    enum Hold: Hashable { case settings, board, studio, sidebar, shut, press }

    /// How long it has to be seen before anybody is asked anything, so passing by costs nothing.
    private static let dwell = Duration.milliseconds(700)
    /// How long the tower stays open once it is out of sight, for whoever only looked away.
    private static let lingers = Duration.seconds(4)
    /// How long what it is drawn from is kept while nobody sees it.
    private static let keeps = Duration.seconds(45)
    /// How long the Colosseum has another room to itself before the window paints that too, and how long it takes over it.
    private static let settles = Duration.seconds(1)
    private static let paints = Duration.seconds(2.5)
    /// How long everything has been at rest before it is painted ahead, and how often it asks whether anything is known yet.
    private static let calms = Duration.milliseconds(1200)
    private static let asks = 12

    static var isAvailable: Bool { ColosseumMetalView.isSupported }

    /// What to keep clear of along each edge.
    var insets = ColosseumScreen.Insets() { didSet { world?.insets = insets } }
    /// Told each time somebody begins or stops to wait for the person.
    var onNeeds: ((Bool) -> Void)?

    /// How much of its foot melts away, for one without an edge there.
    private var melt: CGFloat = 0 {
        didSet {
            guard melt != oldValue else { return }
            world?.melt = Double(melt)
            fadeStill()
        }
    }
    /// What is known of the agents now, for one that is painted ahead of being looked at; it answers nil while there is no
    /// use in that. What the GPU keeps for it then stays for as long as there is.
    var foresees: (() -> ColosseumNews?)?

    /// What is known of the agents that fight in it.
    var news: ColosseumNews { feed.news }
    /// The same once any machine has said something.
    var heard: ColosseumNews? { feed.hasSpoken && feed.news.isHeard ? feed.news : nil }

    private var world: ColosseumMetalView?
    private let feed = ColosseumFeed(isGlimpse: true)
    private var holds: Set<Hold> = []
    private var isActive = true
    private var isSeen = false
    private var needsYou = false
    /// Whether the world has grown out of it and is not back yet.
    private var isOut = false
    /// What it showed last, under the living world.
    private let still = UIImageView()
    private let fade = CAGradientLayer()
    /// Whether its picture is being taken, and who else waits for it.
    private var waiting: [@MainActor (CGImage?) -> Void]?
    /// How round its corners are. Each picture in it is cut to them by itself: a mask over them all would have the
    /// system draw every frame of the fight once more, off the screen. The fight cuts its own as it is drawn, because a
    /// display that is handed its frames directly knows of no corners.
    var corner: CGFloat = 0 {
        didSet {
            guard corner != oldValue else { return }
            for layer in [layer, still.layer, world?.layer] { layer?.cornerRadius = corner }
            world?.round = Double(corner)
        }
    }
    /// The room it was last told to show.
    private var room = ColosseumStyleStore.shown.room
    private var following: Task<Void, Never>?
    private var pending: Task<Void, Never>?
    private var letting: Task<Void, Never>?
    private var preparing: Task<Void, Never>?
    /// Whether it lies across the top of a side bar, which says by the layout margins what its head covers.
    private var isPortal = false
    /// Whether it was told what goes on as it was woken, and need not wait to ask.
    private var knows = false

    /// The one across the top of a side bar: the sky behind the head, the fight under it, and a foot that melts into the
    /// glass. It stands still until it is woken.
    static func portal() -> ColosseumGlimpseView {
        let portal = ColosseumGlimpseView()
        portal.isPortal = true
        portal.backgroundColor = .clear
        portal.still.backgroundColor = dusk
        portal.setHeld(true, by: .shut)
        return portal
    }

    override func layoutMarginsDidChange() {
        super.layoutMarginsDidChange()
        guard isPortal else { return }
        insets = .init(top: Double(layoutMargins.top), bottom: Double(layoutMargins.bottom))
        melt = layoutMargins.bottom
    }

    /// The picture that is left behind melts as the world does. It does not move, so a mask costs it nothing.
    private func fadeStill() {
        still.layer.mask = melt > 0 ? fade : nil
        guard melt > 0, bounds.height > 0 else { return }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        fade.frame = bounds
        fade.colors = [UIColor.black.cgColor, UIColor.black.cgColor, UIColor.clear.cgColor]
        fade.locations = [0, NSNumber(value: Double(1 - melt / bounds.height)), 1]
        CATransaction.commit()
    }

    /// Goes on at once from what is known elsewhere, with nothing to wait for.
    func wake(knowing news: ColosseumNews?) {
        if let news {
            feed.news = news
            knows = true
        }
        setHeld(false, by: .shut)
        knows = false
    }

    /// Has the world painted while nobody sees it, once everything is calm and the agents are known, and then leaves it
    /// standing, so that whoever looks finds it under way.
    func prepare() {
        preparing?.cancel()
        guard foresees != nil else { return }
        preparing = Task { [weak self] in
            for _ in 0..<Self.asks {
                try? await Task.sleep(for: Self.calms)
                guard !Task.isCancelled, let self, !self.isSeen, self.world == nil else { return }
                guard self.isActive, self.window != nil, self.bounds.width > 1, let news = self.foresees?() else { continue }
                self.letting?.cancel()
                self.feed.news = news
                self.build()
                self.show()
                self.world?.isUnseen = false
                break
            }
            try? await Task.sleep(for: Self.paints)
            guard !Task.isCancelled, let self, !self.isSeen else { return }
            self.remember()
            self.world?.isUnseen = true
        }
    }

    /// Lets go of what the GPU keeps after a while, unless it may be looked at any moment by then.
    func letGoSoon() {
        letting?.cancel()
        letting = Task { [weak self] in
            try? await Task.sleep(for: Self.keeps)
            guard !Task.isCancelled, self?.foresees?() == nil else { return }
            self?.letGo()
        }
    }

    override init(frame: CGRect) {
        super.init(frame: frame)
        isUserInteractionEnabled = false
        accessibilityElementsHidden = true
        backgroundColor = Self.dusk
        still.contentMode = .scaleAspectFill
        still.clipsToBounds = true
        still.frame = bounds
        still.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        addSubview(still)
        feed.onNews = { [weak self] in self?.read() }
        observe()
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    /// The sky before there is one.
    private static let dusk = UIColor(red: 0.10, green: 0.10, blue: 0.20, alpha: 1)

    /// A chat pushed over its screen takes it out of the window for as long as that chat is read. That is out of sight,
    /// not away, so what it is drawn from is kept for whoever comes straight back.
    override func didMoveToWindow() {
        super.didMoveToWindow()
        if let scene = window?.windowScene { isActive = scene.activationState != .background }
        settle()
    }

    override var isHidden: Bool { didSet { if isHidden != oldValue { settle() } } }

    override func layoutSubviews() {
        super.layoutSubviews()
        world?.frame = bounds
        if melt > 0 { fadeStill() }
        settle()
    }

    /// Each that covers it holds it for itself, so one leaving never wakes it under another.
    func setHeld(_ held: Bool, by hold: Hold) {
        if held { holds.insert(hold) } else { holds.remove(hold) }
        settle()
    }

    /// Draws and asks for as long as it can be seen, and no longer.
    private func settle() {
        var seen = window != nil && !isHidden && isActive && holds.isEmpty && bounds.width > 1 && bounds.height > 1
        #if DEBUG
            if HeatBench.isWithout(.window) { seen = false }
        #endif
        guard seen != isSeen else { return }
        isSeen = seen
        pending?.cancel()
        letting?.cancel()
        guard seen else { return rest() }
        preparing?.cancel()
        wake()
        guard !knows else { return feed.resume() }
        pending = Task { [weak self] in
            try? await Task.sleep(for: Self.dwell)
            guard !Task.isCancelled else { return }
            self?.feed.resume()
        }
    }

    private func wake() {
        if world == nil { build() }
        world?.rejoin()
        show()
        world?.isUnseen = false
        #if DEBUG
            ColosseumBench.startGlimpseIfAsked(on: { [weak self] in self?.world }, stand: { [weak self] in self?.stand($0) }) {
                MidgarLog.info($0, category: .performance)
            }
        #endif
    }

    #if DEBUG
        /// There as it is on Home, or not there at all: what the bench compares.
        private func stand(_ isThere: Bool) {
            setHeld(!isThere, by: .shut)
            if !isThere { leave() }
        }
    #endif

    private func rest() {
        remember()
        world?.isUnseen = true
        guard isActive else { return leave() }
        pending = Task { [weak self] in
            try? await Task.sleep(for: Self.lingers)
            guard !Task.isCancelled else { return }
            self?.feed.suspend()
        }
        letGoSoon()
    }

    /// Leaves the world as it stands behind the living one, for as long as that is still or gone.
    private func remember(_ done: (@MainActor (CGImage?) -> Void)? = nil) {
        guard let world, world.standing == .open else { done?(last); return }
        guard waiting == nil else {
            if let done { waiting?.append(done) }
            return
        }
        waiting = done.map { [$0] } ?? []
        world.picture { [weak self] picture in
            DispatchQueue.main.async {
                guard let self else { return }
                if let picture { self.still.image = UIImage(cgImage: picture) }
                let waiting = self.waiting ?? []
                self.waiting = nil
                for tell in waiting { tell(self.last) }
            }
        }
    }

    /// The picture that was left behind last.
    private var last: CGImage? { still.image?.cgImage }

    /// The app is on its way to the background, where nothing may be asked and what the GPU keeps is held against it.
    private func leave() {
        feed.suspend()
        preparing?.cancel()
        letGo()
    }

    private func letGo() {
        guard !isSeen else { return }
        still.isHidden = false
        world?.stop()
        world?.removeFromSuperview()
        world = nil
    }

    /// A new world comes up out of the dusk, or out of the last picture of the one before it, once it has all been
    /// painted, never strip by strip.
    private func build() {
        let world = ColosseumMetalView(
            frame: bounds, pace: MidgarFilmPace.factor, ledger: AgentsHub.shared.isDemo ? RaidLedger() : .device, glimpse: true)
        world.insets = insets
        world.accessibilityElementsHidden = true
        world.alpha = 0
        world.clipsToBounds = true
        world.layer.cornerRadius = corner
        world.round = Double(corner)
        world.melt = Double(melt)
        world.onStanding = { [weak self, weak world] standing in
            guard let world, world === self?.world else { return }
            guard standing == .open else {
                world.layer.removeAnimation(forKey: "opacity")
                world.alpha = 0
                self?.still.isHidden = false
                return
            }
            UIView.animate(withDuration: 0.35, delay: 0, options: [.allowUserInteraction, .beginFromCurrentState]) { world.alpha = 1 } completion: { _ in
                if world === self?.world, world.alpha == 1 { self?.still.isHidden = true }
            }
        }
        insertSubview(world, aboveSubview: still)
        self.world = world
    }

    private func read() {
        feed.news.read(now: Date())
        let needs = feed.news.wall.tiles.contains { $0.state.isNeedsYou }
        if needs != needsYou {
            needsYou = needs
            onNeeds?(needs)
        }
        show()
    }

    private func show() {
        guard let world else { return }
        RaidArrival.shared.prepare()
        var style = ColosseumStyleStore.shown
        style.dimAfter = nil
        if holdsStill { style.fight = .still }
        room = style.room
        world.show(wall: feed.news.wall, hour: nil, theme: ThemeSelection.theme, style: style)
    }

    private var holdsStill: Bool {
        let info = ProcessInfo.processInfo
        return UIAccessibility.isReduceMotionEnabled || info.isLowPowerModeEnabled || info.thermalState == .serious || info.thermalState == .critical
    }

    private func observe() {
        let center = NotificationCenter.default
        for (name, action) in [
            (UIScene.willDeactivateNotification, #selector(sceneRests(_:))), (UIScene.didEnterBackgroundNotification, #selector(sceneLeft(_:))),
            (UIScene.willEnterForegroundNotification, #selector(sceneCame(_:))),
            (UIScene.didActivateNotification, #selector(sceneCame(_:))), (UIApplication.didReceiveMemoryWarningNotification, #selector(memoryIsShort)),
            (UIAccessibility.reduceMotionStatusDidChangeNotification, #selector(styleChanged)), (ColosseumStyleStore.didChange, #selector(styleChanged)),
            (ThemeSelection.didChange, #selector(styleChanged)), (AgentsPresenter.boardCoverDidChange, #selector(boardCovers(_:))),
        ] { center.addObserver(self, selector: action, name: name, object: nil) }
    }

    private func isMine(_ note: Notification) -> Bool { (note.object as? UIScene).map { $0 === window?.windowScene } ?? false }

    /// The background may follow, where the GPU may not be asked for a picture any more.
    @objc private func sceneRests(_ note: Notification) {
        guard isMine(note), isSeen else { return }
        remember()
    }

    /// One nobody saw to begin with, under a sheet or a chat, lets go of everything too.
    @objc private func sceneLeft(_ note: Notification) {
        guard isMine(note) || window == nil else { return }
        isActive = false
        settle()
        leave()
    }

    @objc private func sceneCame(_ note: Notification) {
        guard isMine(note) else { return }
        isActive = true
        settle()
        if !isSeen, world == nil { prepare() }
    }

    /// The Colosseum itself is in front of this view's screen, or has left it: heard too while the view is in no window,
    /// or a chat opened from up there would leave it held for good.
    @objc private func boardCovers(_ note: Notification) {
        guard let covered = note.userInfo?["covered"] as? Bool, isMine(note) || (!covered && window == nil) else { return }
        guard covered || !isOut else { return }
        setHeld(covered, by: .board)
    }

    @objc private func memoryIsShort() {
        preparing?.cancel()
        letGo()
    }

    @objc private func styleChanged() {
        if isSeen { return show() }
        if isOut, ColosseumStyleStore.shown.room != room { follow() }
    }

    /// The Colosseum went to another room: the window goes there too, behind it and once that has settled, so what the
    /// world goes home into is the room it comes from.
    private func follow() {
        following?.cancel()
        following = Task { [weak self] in
            try? await Task.sleep(for: Self.settles)
            guard !Task.isCancelled, let self, self.isOut, self.isActive, self.world != nil else { return }
            self.show()
            self.world?.isUnseen = false
            try? await Task.sleep(for: Self.paints)
            guard !Task.isCancelled, self.isOut else { return }
            self.remember()
            self.world?.isUnseen = true
        }
    }
}

/// The world grows out of the window and shrinks back into it. The window stands still from the moment it has: what
/// it showed last is what the world begins and ends with, so neither is ever seen to take the place of the other.
extension ColosseumGlimpseView: ColosseumDoorway {
    var glass: ColosseumPort? {
        guard !UIAccessibility.isReduceMotionEnabled else { return nil }
        var tint: (CGFloat, CGFloat, CGFloat, CGFloat) = (1, 1, 1, 0)
        layer.borderColor.map(UIColor.init(cgColor:))?.getRed(&tint.0, green: &tint.1, blue: &tint.2, alpha: &tint.3)
        return ColosseumPort(
            corner: Double(isFramed ? superview?.layer.cornerRadius ?? 0 : corner), line: Double(layer.borderWidth), tint: SIMD4(Float(tint.0), Float(tint.1), Float(tint.2), Float(tint.3)))
    }

    /// Whether its corners are those of a card it lies in rather than its own.
    private var isFramed: Bool { corner == 0 }

    /// Under a finger it stands still, and its picture has been taken or is on its way.
    func look(_ seen: @escaping @MainActor (CGImage?) -> Void) {
        guard holds.contains(.press) else { return remember(seen) }
        if waiting == nil { seen(last) } else { waiting?.append(seen) }
    }

    /// It is taken away from under the world a moment after that has set out, which covers it from the first frame on.
    func globeLeft() {
        isOut = true
        setHeld(false, by: .press)
        UIView.animate(withDuration: 0.08, delay: 0.06, options: [.beginFromCurrentState]) { self.alpha = 0 }
    }

    func globeCameHome() {
        let wasOut = isOut
        isOut = false
        following?.cancel()
        layer.removeAnimation(forKey: "opacity")
        alpha = 1
        if wasOut { liven() }
        guard !UIAccessibility.isReduceMotionEnabled, window != nil else { return }
        Theme.Haptics.land(strength: 0.5)
        guard !isFramed else { return }
        UIView.animate(withDuration: 0.09, delay: 0, options: [.curveEaseOut, .allowUserInteraction, .beginFromCurrentState]) {
            self.transform = CGAffineTransform(scaleX: 0.97, y: 0.94)
        } completion: { _ in
            UIView.animate(
                withDuration: 0.5, delay: 0, usingSpringWithDamping: 0.5, initialSpringVelocity: 0, options: [.allowUserInteraction, .beginFromCurrentState]
            ) { self.transform = .identity }
        }
    }

    /// The fight goes on where it is by now, out of the picture the world has just come home as.
    private func liven() {
        if let last {
            let cover = UIImageView(image: UIImage(cgImage: last))
            cover.contentMode = .scaleAspectFill
            cover.clipsToBounds = true
            cover.layer.cornerRadius = corner
            cover.frame = bounds
            cover.autoresizingMask = [.flexibleWidth, .flexibleHeight]
            addSubview(cover)
            UIView.animate(withDuration: 0.4, delay: 0.1, options: [.allowUserInteraction]) { cover.alpha = 0 } completion: { _ in cover.removeFromSuperview() }
        }
        setHeld(false, by: .board)
    }
}
