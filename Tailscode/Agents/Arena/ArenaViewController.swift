import MidgarCore
import TailscodeCore
import TailscodeMetal
import UIKit

/// The Agents arena: every agent this device knows of as a fighter on a stage Metal draws, each move
/// the work it is doing, its health the share of its model's window it has left, frozen in crystal
/// while it waits on the person. The roster over it says who is who and holds the approvals; a press
/// on a fighter or a card opens its peek. It holds the tower only while it is on screen in a
/// foreground scene, as the wall does, and keeps the screen on by the wall's own setting.
@MainActor
final class ArenaViewController: UIViewController {
    let arena = ArenaMetalView(frame: .zero)
    let roster = ArenaRosterView()
    let headline = UILabel()
    let closeButton = UIButton(type: .system)
    let watchButton = UIButton(type: .system)

    var wall = AgentWall.empty
    var actions: [String: WatchAction] = [:]
    var gateInFlight = false
    weak var peek: AgentPeekViewController?

    let feed: WatchFeed
    private var isRunning = false
    private var isWatchingBattery = false
    private var readSize = CGSize.zero
    private var demoTask: Task<Void, Never>?

    init() {
        feed = WatchFeed(origin: .live)
        super.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    deinit {
        demoTask?.cancel()
        let id = ObjectIdentifier(self)
        Task { @MainActor in WatchAwake.drop(id) }
    }

    override var prefersStatusBarHidden: Bool { true }

    override var prefersHomeIndicatorAutoHidden: Bool { true }

    override var canBecomeFirstResponder: Bool { true }

    override var keyCommands: [UIKeyCommand]? {
        let close = UIKeyCommand(input: UIKeyCommand.inputEscape, modifierFlags: [], action: #selector(closeFromKeys))
        close.wantsPriorityOverSystemBehavior = true
        return [close]
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        let palette = WallPalette.current(theme: ThemeSelection.theme)
        view.backgroundColor = palette.deep.color()
        view.accessibilityViewIsModal = true
        arena.frame = view.bounds
        arena.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        arena.isAccessibilityElement = false
        arena.accessibilityElementsHidden = true
        arena.paint(palette: ThemeSelection.theme.dark, wall: palette, dark: true)
        arena.hold(still: UIAccessibility.isReduceMotionEnabled)
        arena.onHUD = { [weak self] hud in self?.show(hud) }
        view.addSubview(arena)
        buildChrome()
        roster.onPeek = { [weak self] id in self?.presentPeek(id) }
        roster.onAllow = { [weak self] id in self?.approve(id) }
        roster.onDeny = { [weak self] id in self?.deny(id) }
        roster.onAnswer = { [weak self] id in self?.openChat(tile: id) }
        let press = UITapGestureRecognizer(target: self, action: #selector(pressed(_:)))
        arena.addGestureRecognizer(press)
        feed.onBoard = { [weak self] in self?.read() }
        feed.onTick = { [weak self] in self?.tick() }
        feed.onHour = { [weak self] in self?.read() }
        observe()
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        resume()
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        MidgarSignals.noteScreen("agents", feature: true)
        becomeFirstResponder()
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        guard isBeingDismissed || navigationController?.isBeingDismissed == true else { return }
        suspend()
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        arena.chromeTop = roster.frame.minY + roster.reserve + Theme.Spacing.s
        guard view.bounds.size != readSize else { return }
        readSize = view.bounds.size
        if isRunning { read() }
    }

    func resume() {
        guard !isRunning else { return }
        isRunning = true
        MidgarLog.info("agents arena shown", category: .ui)
        arena.pace = MidgarFilmPace.factor
        arena.start()
        if AgentsHub.shared.isDemo {
            startDemo()
        } else {
            feed.resume()
            read()
        }
        beginBattery()
        updateAwake()
    }

    func suspend() {
        guard isRunning else { return }
        isRunning = false
        MidgarLog.info("agents arena hidden", category: .ui)
        demoTask?.cancel()
        demoTask = nil
        feed.suspend()
        arena.stop()
        WatchAwake.set(self, wants: false)
        endBattery()
    }

    /// Reads the wall from what the tower last said and hands it to the fight.
    func read() {
        guard isRunning, !AgentsHub.shared.isDemo else { return }
        let size = view.bounds.size
        let aspect = size.height > 0 ? Double(size.width / size.height) : 1
        let read = feed.read(
            shape: WatchShape(aspect: aspect, gridAspect: aspect, pages: false), style: WatchStyleStore.current,
            now: Date())
        feed.prune()
        take(read.wall)
        peek?.update(board: feed.board)
    }

    private func tick() {
        read()
        updateAwake()
    }

    func take(_ next: AgentWall) {
        wall = next
        let live = Set(next.tiles.compactMap { $0.ask?.id == nil ? nil : $0.id })
        actions = actions.filter { live.contains($0.key) || !$0.value.isBusy }
        arena.show(next)
        roster.asks(next.tiles, actions: actions)
        let stands = ArenaStands.seats(next)
        roster.seats(stands.seats, more: stands.more)
    }

    private func show(_ hud: ArenaHUD) {
        roster.show(hud.roster)
        headline.text = hud.headline
        headline.isHidden = hud.headline.isEmpty
    }

    /// The demo world's fight: the scripted cast of `AgentDemo`, a beat at a time, with no tower and
    /// no network.
    private func startDemo() {
        demoTask?.cancel()
        demoTask = Task { [weak self] in
            var beat = 0
            while !Task.isCancelled {
                guard let self else { return }
                self.take(AgentDemo.arenaWall(now: Date(), beat: beat))
                beat += 1
                try? await Task.sleep(for: MidgarFilmPace.stretched(.seconds(AgentDemo.arenaBeat)))
            }
        }
    }

    @objc private func pressed(_ press: UITapGestureRecognizer) {
        guard let id = arena.fighter(at: press.location(in: arena)) else { return }
        presentPeek(id)
    }

    @objc private func closeFromKeys() {
        guard presentedViewController == nil else { return }
        close()
    }

    func close(then completion: (() -> Void)? = nil) {
        suspend()
        let host: UIViewController = navigationController ?? self
        guard host.presentingViewController != nil else {
            completion?()
            return
        }
        host.dismiss(animated: true, completion: completion)
    }

    func updateAwake() {
        let state = WatchPower.keepsAwake(WatchStyleStore.current.keepAwake)
        let foreground = view.window?.windowScene?.activationState == .foregroundActive
        WatchAwake.set(self, wants: state.awake && isRunning && foreground)
    }

    private func beginBattery() {
        guard !isWatchingBattery else { return }
        isWatchingBattery = true
        WatchAwake.beginWatchingBattery()
    }

    private func endBattery() {
        guard isWatchingBattery else { return }
        isWatchingBattery = false
        WatchAwake.endWatchingBattery()
    }

    override func accessibilityPerformEscape() -> Bool {
        guard presentedViewController == nil else { return false }
        close()
        return true
    }
}
