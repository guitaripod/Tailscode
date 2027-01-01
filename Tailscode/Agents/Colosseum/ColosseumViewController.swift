import MidgarCore
import TailscodeCore
import TailscodeMetal
import UIKit

/// The Colosseum on an iPhone or an iPad: every agent this device knows of at war with the others,
/// each blow the work it is doing, in a world Metal draws edge to edge. The world draws all there
/// is to see, its own buttons among it, and clear ones lie over those. It holds the tower only
/// while somebody can see it, and what it stands over rests until it goes.
@MainActor
final class ColosseumViewController: UIViewController {
    let world: ColosseumMetalView
    let buttons = ColosseumButtons()
    let feed = ColosseumFeed()
    /// Whether it is all there is in a window of its own.
    let standalone: Bool

    var door: ColosseumDoor
    /// What the person chose, and the room they see, which is another for as long as the raid is on its way here.
    var style = ColosseumStyleStore.current
    private(set) var seen = ColosseumStyleStore.shown.room
    let arrival = RaidArrivalView()
    var passage = Passage()
    var gateInFlight = false
    weak var peek: AgentPeekViewController?
    var peekWatch: Task<Void, Never>?
    var touchedAt = Date()
    private let speaker = RaidSpeaker(log: { MidgarLog.info($0, category: .performance) })
    private let awake = ColosseumAwake()
    private let tilt = ColosseumTilt()
    private var isAwake = false

    /// Where it is on its way in and out.
    struct Passage {
        var hasEntered = false
        /// Whether a finger has it.
        var isHeld = false
        var isLeaving = false
        var isGone = false
        /// Whether the button it goes home to is out of sight for it.
        var isOut = false
        /// What is out of sight and at rest under it.
        var covered: [UIView] = []
        var hidesStatus = false
        var whenGone: [() -> Void] = []
        var watch: Task<Void, Never>?
        var status: Task<Void, Never>?
    }

    init(door: ColosseumDoor, standalone: Bool = false) {
        self.door = door
        self.standalone = standalone
        world = ColosseumMetalView(
            frame: .zero, pace: MidgarFilmPace.factor, mixer: speaker.mixer, ledger: AgentsHub.shared.isDemo ? RaidLedger() : .device)
        super.init(nibName: nil, bundle: nil)
        modalPresentationStyle = .overFullScreen
        modalPresentationCapturesStatusBarAppearance = true
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    override var prefersStatusBarHidden: Bool { passage.hidesStatus }

    override var preferredStatusBarUpdateAnimation: UIStatusBarAnimation { .fade }

    override var prefersHomeIndicatorAutoHidden: Bool { true }

    override var canBecomeFirstResponder: Bool { HardwareKeys.shared.areAttached }

    override var inputView: UIView? { HardwareKeys.shared.blank(for: self) }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = standalone ? .black : .clear
        view.accessibilityViewIsModal = true
        world.frame = view.bounds
        world.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        world.accessibilityElementsHidden = true
        furnish()
        world.onControls = { [weak self] in self?.buttons.show($0) }
        world.onStall = { MidgarLog.notice("colosseum frames stalled", category: .performance) }
        world.onStanding = { [weak self] in self?.stand($0) }
        world.onLanded = { [weak self] in self?.land() }
        view.addSubview(world)
        buttons.frame = view.bounds
        buttons.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        buttons.isUserInteractionEnabled = false
        buttons.handlers = ColosseumButtons.Handlers(
            press: { [weak self] in self?.press($0) },
            hint: { [weak self] in self?.answer(.hint, for: $0.agent, ask: $0.ask) },
            touch: { [weak self] in
                self?.world.press($0, holds: $1)
                self?.uncover(for: $0)
            },
            hover: { [weak self] in self?.world.hover($0) },
            menu: { [weak self] in self?.menu() ?? UIMenu() })
        view.addSubview(buttons)
        view.addSubview(arrival)
        installPulls()
        feed.onNews = { [weak self] in self?.read() }
        observe()
        registerForTraitChanges([UITraitPreferredContentSizeCategory.self]) { (it: ColosseumViewController, _) in it.measure() }
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        resume()
    }

    /// The world comes out from behind the window, where it was painted.
    override func viewIsAppearing(_ animated: Bool) {
        super.viewIsAppearing(animated)
        guard world.superview !== view else { return }
        world.frame = view.bounds
        view.insertSubview(world, at: 0)
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        MidgarSignals.noteScreen("agents", feature: true)
        seizeKeys()
        enter()
        #if DEBUG
            stageIfAsked()
        #endif
    }

    override func viewDidDisappear(_ animated: Bool) {
        super.viewDidDisappear(animated)
        guard isBeingDismissed || standalone || view.window == nil else { return }
        suspend()
        cover(false)
        if !passage.isGone { door.set(isOut: false, over: view) }
        world.stop()
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        measure()
    }

    /// A turned device lays the world out anew at once, so the way it stood fades over it while the
    /// glass comes round.
    override func viewWillTransition(to size: CGSize, with coordinator: any UIViewControllerTransitionCoordinator) {
        super.viewWillTransition(to: size, with: coordinator)
        guard coordinator.isAnimated, passage.hasEntered, isAnotherGlass(size), let last = world.snapshotView(afterScreenUpdates: false) else { return }
        last.frame = view.bounds
        view.insertSubview(last, aboveSubview: world)
        world.awaitTurn()
        coordinator.animate { _ in
            last.center = CGPoint(x: size.width / 2, y: size.height / 2)
            last.alpha = 0
        } completion: { _ in
            last.removeFromSuperview()
        }
    }

    /// Whether the glass is about to be so unlike what it was that one picture has to give way to the
    /// other; a window that only snaps to its place is laid out anew under the hand that let go of it.
    private func isAnotherGlass(_ size: CGSize) -> Bool {
        let was = view.bounds.size
        return abs(size.width - was.width) > was.width * 0.12 || abs(size.height - was.height) > was.height * 0.12
    }

    /// Has the world read and painted at the back of `window`, under everything there, for a way in that may be asked for
    /// any moment.
    func prepare(behind window: UIWindow) {
        loadViewIfNeeded()
        guard let step = door.wayIn(window), let port = step.window else { return }
        world.frame = window.bounds
        window.insertSubview(world, at: 0)
        measure()
        world.ready(on: step.rect, of: port)
        world.isUnseen = false
        feed.resume()
    }

    /// Lets go of what was made ready for nothing.
    func discard() {
        feed.suspend()
        world.stop()
        world.removeFromSuperview()
    }

    /// Reads and draws for as long as somebody can see it.
    func resume() {
        guard !isAwake, !passage.isGone else { return }
        isAwake = true
        MidgarLog.info("colosseum shown", category: .ui)
        world.isUnseen = false
        feed.resume()
        awake.begin()
        lean()
        listen()
        if style.room == .raid { RaidArrival.shared.fetch() }
    }

    func suspend() {
        guard isAwake else { return }
        isAwake = false
        MidgarLog.info("colosseum hidden", category: .ui)
        feed.suspend()
        buttons.letGo()
        awake.end()
        tilt.stop()
        speaker.close()
        world.isInHand = false
        world.isUnseen = true
    }

    /// The raid is heard, and has a controller's stick, for as long as somebody looks into it.
    private func listen() {
        let isIn = isAwake && seen == .raid
        world.isInHand = isIn
        if isIn { speaker.open(AppPreferences.raidSound) } else { speaker.close() }
    }

    /// What stands in the corner of the room that is looked into.
    func furnish() {
        world.tools = ColosseumControl.Kind.corner(of: style.room, sound: seen == .raid ? AppPreferences.raidSound : nil, own: [.more, .close])
        tellArrival()
    }

    /// Says how far the raid is for as long as somebody looks into the whole world and waits for it.
    func tellArrival() {
        arrival.isWanted = world.standing == .open && !passage.isLeaving && style.room == .raid && seen != .raid
    }

    /// The raid's arrival is told under the world's own headline, where its boss will stand over the plates nobody may
    /// lose sight of.
    private func placeArrival() {
        let head = world.header, most = view.bounds.width - view.safeAreaInsets.right - head.minX - Theme.Spacing.l
        arrival.stand(at: CGPoint(x: head.minX, y: head.maxY + Theme.Spacing.s), most: most)
    }

    /// The device's own turning leans the world, but for whoever asked for less motion.
    private func lean() {
        guard isAwake, !UIAccessibility.isReduceMotionEnabled, style.fight != .still else { return tilt.stop() }
        tilt.start(world.leans)
    }

    func restyle() {
        let was = seen
        style = ColosseumStyleStore.current
        seen = ColosseumStyleStore.shown.room
        awake.keep = style.keepAwake
        lean()
        furnish()
        if seen != was { listen() }
        if isAwake, style.room == .raid { RaidArrival.shared.fetch() }
        show()
    }

    private func read() {
        for tile in feed.news.read(now: Date()) where passage.hasEntered {
            Theme.Haptics.needsYou()
            UIAccessibility.post(notification: .announcement, argument: String(localized: "\(tile.title) needs you"))
        }
        show()
        peek?.update(board: feed.news.board)
    }

    /// Hands the world what is known now.
    func show() {
        let news = feed.news
        var shown = style
        shown.room = seen
        if UIAccessibility.isReduceMotionEnabled { shown.fight = .still }
        world.show(wall: news.wall, hour: news.hour, theme: ThemeSelection.theme, style: shown, answers: news.answers)
        buttons.headline = [news.wall.headline, news.wall.watchLine].filter { !$0.isEmpty }.joined(separator: ", ")
    }

    /// Tells the world what glass it is looked at through.
    private func measure() {
        let body = UIFontMetrics(forTextStyle: .body).scaledValue(for: 100, compatibleWith: glass.traitCollection)
        world.textScale = Double(body / 100)
        world.fold = fold
        world.rail = rail
        world.insets = keepOut
        world.corner = windowButtons
        placeArrival()
        if let orientation = glass.window?.windowScene?.effectiveGeometry.interfaceOrientation { tilt.turn(to: orientation) }
    }

    /// What says how the glass is: the window while the world is made ready behind it, and its own view from then on.
    private var glass: UIView { view.window == nil ? world.window ?? view : view }

    private var fold: ColosseumScreen.Fold? {
        guard let reading = FoldReading.read(in: glass), reading.isActive else { return nil }
        return reading.axis == .vertical
            ? .book(Double(reading.frame.minX)...Double(reading.frame.maxX)) : .laptop(Double(reading.frame.minY)...Double(reading.frame.maxY))
    }

    /// The strip an iPhone Duo's outer display keeps down one side for its camera, which the system
    /// itself puts a screen's buttons in.
    private var rail: ColosseumScreen.Rail? {
        let safe = glass.safeAreaInsets
        guard VerticalBar.isPresent(in: glass.traitCollection), abs(safe.left - safe.right) >= 60 else { return nil }
        return ColosseumScreen.Rail(isLeft: safe.left > safe.right, camera: Self.cameraReach)
    }

    /// How far down that strip the camera and the clock beside it reach.
    private static let cameraReach = 120.0

    /// What the hardware keeps, as it will be once the status bar has gone, so nothing is laid out
    /// twice on the way in: where only that bar stood at the top, nothing does.
    private var keepOut: ColosseumScreen.Insets {
        let safe = glass.safeAreaInsets
        let isBarAlone = traitCollection.userInterfaceIdiom == .pad || safe.bottom == 0
        let top = isBarAlone && !passage.hidesStatus ? 0 : safe.top
        return ColosseumScreen.Insets(top: Double(top), left: Double(safe.left), bottom: Double(safe.bottom), right: Double(safe.right))
    }

    /// How far an iPad window's own buttons reach into its corner.
    private var windowButtons: Double {
        guard #available(iOS 26.0, *) else { return 0 }
        let clear = view.edgeInsets(for: .safeArea(cornerAdaptation: .horizontal)).left
        return clear > view.safeAreaInsets.left + 1 ? Double(clear) + 10 : 0
    }

    override func accessibilityPerformMagicTap() -> Bool { rally() }

    override func accessibilityPerformEscape() -> Bool {
        guard presentedViewController == nil else { return false }
        leave()
        return true
    }
}
