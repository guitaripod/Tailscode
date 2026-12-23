import MidgarCore
import TailscodeCore
import TailscodeMetal
import UIKit

/// A small window into the Colosseum among other things: whichever of its rooms was looked into last, with the agents
/// there is most to see of, and nothing in it to read or to press. What fights in it is true, so it holds the tower,
/// but only while it can really be seen and has been for a moment: under a sheet, behind the shut sidebar or in the
/// background it asks nobody anything and draws nothing, and left alone for a while it lets go of what the GPU kept for
/// it. For whoever asked for less motion, in Low Power Mode and on a hot device it stands still.
@MainActor
final class ColosseumGlimpseView: UIView {
    /// What can cover it, or have put it away, while it stays in its window.
    enum Hold: Hashable { case settings, board, sidebar, shut, away }

    /// How long it has to be seen before anybody is asked anything, so passing by costs nothing.
    private static let dwell = Duration.milliseconds(700)
    /// How long the tower stays open once it is out of sight, for whoever only looked away.
    private static let lingers = Duration.seconds(4)
    /// How long what it is drawn from is kept while nobody sees it.
    private static let keeps = Duration.seconds(45)

    static var isAvailable: Bool { ColosseumMetalView.isSupported }

    /// What to keep clear of along each edge.
    var insets = ColosseumScreen.Insets() { didSet { world?.insets = insets } }
    /// Told each time somebody begins or stops to wait for the person.
    var onNeeds: ((Bool) -> Void)?

    private var world: ColosseumMetalView?
    private let feed = ColosseumFeed(isGlimpse: true)
    private var holds: Set<Hold> = []
    private var isActive = true
    private var isSeen = false
    private var needsYou = false
    private var pending: Task<Void, Never>?
    private var letting: Task<Void, Never>?

    /// The one in a side bar, whose name and words stand on the earth under the fight.
    static func portal() -> ColosseumGlimpseView {
        let portal = ColosseumGlimpseView()
        portal.insets.bottom = 34
        return portal
    }

    override init(frame: CGRect) {
        super.init(frame: frame)
        isUserInteractionEnabled = false
        accessibilityElementsHidden = true
        clipsToBounds = true
        backgroundColor = Self.dusk
        feed.onNews = { [weak self] in self?.read() }
        observe()
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    /// The sky before there is one.
    private static let dusk = UIColor(red: 0.10, green: 0.10, blue: 0.20, alpha: 1)

    override func didMoveToWindow() {
        super.didMoveToWindow()
        isActive = window?.windowScene.map { $0.activationState != .background } ?? false
        settle()
    }

    override var isHidden: Bool { didSet { if isHidden != oldValue { settle() } } }

    override func layoutSubviews() {
        super.layoutSubviews()
        world?.frame = bounds
        settle()
    }

    /// Each that covers it holds it for itself, so one leaving never wakes it under another.
    func setHeld(_ held: Bool, by hold: Hold) {
        if held { holds.insert(hold) } else { holds.remove(hold) }
        settle()
    }

    /// Draws and asks for as long as it can be seen, and no longer.
    private func settle() {
        let seen = window != nil && !isHidden && isActive && holds.isEmpty && bounds.width > 1 && bounds.height > 1
        guard seen != isSeen else { return }
        isSeen = seen
        pending?.cancel()
        letting?.cancel()
        guard seen else { return rest() }
        wake()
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
        world?.isUnseen = true
        guard isActive else { return leave() }
        pending = Task { [weak self] in
            try? await Task.sleep(for: Self.lingers)
            guard !Task.isCancelled else { return }
            self?.feed.suspend()
        }
        letting = Task { [weak self] in
            try? await Task.sleep(for: Self.keeps)
            guard !Task.isCancelled else { return }
            self?.letGo()
        }
    }

    /// The app is on its way to the background, where nothing may be asked and what the GPU keeps is held against it.
    private func leave() {
        feed.suspend()
        letGo()
    }

    private func letGo() {
        guard !isSeen else { return }
        world?.stop()
        world?.removeFromSuperview()
        world = nil
    }

    /// A new world comes up out of the dusk once it has all been painted, never strip by strip.
    private func build() {
        let world = ColosseumMetalView(
            frame: bounds, pace: MidgarFilmPace.factor, ledger: AgentsHub.shared.isDemo ? RaidLedger() : .device, glimpse: true)
        world.insets = insets
        world.accessibilityElementsHidden = true
        world.alpha = 0
        world.onStanding = { [weak self, weak world] standing in
            guard standing == .open, let world, world === self?.world else { return }
            UIView.animate(withDuration: 0.45, delay: 0.1, options: [.allowUserInteraction, .beginFromCurrentState]) { world.alpha = 1 }
        }
        insertSubview(world, at: 0)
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
        var style = ColosseumStyleStore.current
        style.dimAfter = nil
        if holdsStill { style.fight = .still }
        world.show(wall: feed.news.wall, hour: nil, theme: ThemeSelection.theme, style: style)
    }

    private var holdsStill: Bool {
        let info = ProcessInfo.processInfo
        return UIAccessibility.isReduceMotionEnabled || info.isLowPowerModeEnabled || info.thermalState == .serious || info.thermalState == .critical
    }

    private func observe() {
        let center = NotificationCenter.default
        for (name, action) in [
            (UIScene.didEnterBackgroundNotification, #selector(sceneLeft(_:))), (UIScene.willEnterForegroundNotification, #selector(sceneCame(_:))),
            (UIScene.didActivateNotification, #selector(sceneCame(_:))), (UIApplication.didReceiveMemoryWarningNotification, #selector(memoryIsShort)),
            (UIAccessibility.reduceMotionStatusDidChangeNotification, #selector(styleChanged)), (ColosseumStyleStore.didChange, #selector(styleChanged)),
            (ThemeSelection.didChange, #selector(styleChanged)), (AgentsPresenter.boardCoverDidChange, #selector(boardCovers(_:))),
        ] { center.addObserver(self, selector: action, name: name, object: nil) }
    }

    private func isMine(_ note: Notification) -> Bool { (note.object as? UIScene).map { $0 === window?.windowScene } ?? false }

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
    }

    /// The Colosseum itself is in front of this view's screen, or has left it: heard too while the view is in no window,
    /// or a chat opened from up there would leave it held for good.
    @objc private func boardCovers(_ note: Notification) {
        guard let covered = note.userInfo?["covered"] as? Bool, isMine(note) || (!covered && window == nil) else { return }
        setHeld(covered, by: .board)
    }

    @objc private func memoryIsShort() { letGo() }

    @objc private func styleChanged() { if isSeen { show() } }
}

/// The globe comes out of the window and goes home into it, and the window is not to be seen meanwhile.
extension ColosseumGlimpseView: ColosseumDoorway {
    func globeLeft() {
        UIView.animate(withDuration: 0.18, delay: 0, options: [.beginFromCurrentState]) { self.alpha = 0 }
    }

    func globeCameHome() {
        UIView.animate(withDuration: 0.26, delay: 0, options: [.beginFromCurrentState, .allowUserInteraction]) { self.alpha = 1 }
        guard !UIAccessibility.isReduceMotionEnabled, window != nil else { return }
        Theme.Haptics.land(strength: 0.5)
    }
}
