import AppKit
import MidgarCore
import TailscodeCore
import TailscodeMetal

/// The Agents window's Arena lens: every agent as a fighter on a stage Metal draws on its own
/// thread, each move the work it is doing and its health the share of its window left, with the
/// roster over it holding the approvals. A press on a fighter or a card puts its peek in the
/// inspector. It reads its own wall from the boards the window is handed and draws only while the
/// lens is showing and the window is watched.
@MainActor
final class AgentsArenaViewController: NSViewController {
    var onSelect: ((String?) -> Void)?
    var onOpenChat: (() -> Void)?

    private let arena = ArenaMetalView(frame: .zero)
    let roster = AgentsArenaRoster()
    private let headline = NSTextField(labelWithString: "")
    private let actions: AgentsActions
    private var board = AgentBoard.empty
    private var selected: String?
    private var previous: AgentWall?
    private(set) var wall = AgentWall.empty
    private var isLive = false
    private var readSize = CGSize.zero
    private var scripted: Task<Void, Never>?
    private var observers: [NSObjectProtocol] = []

    /// Whether the fight is the demo world's scripted cast rather than the boards it is handed.
    var isScripted = false

    init(actions: AgentsActions) {
        self.actions = actions
        super.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    isolated deinit {
        scripted?.cancel()
        for token in observers { NotificationCenter.default.removeObserver(token) }
    }

    override func loadView() {
        let root = ArenaRoot()
        root.onKey = { [weak self] event in self?.key(event) ?? false }
        root.wantsLayer = true
        root.layer?.backgroundColor = WallPalette.current(theme: ThemeSelection.theme).deep.watchColor().cgColor
        arena.translatesAutoresizingMaskIntoConstraints = false
        arena.setAccessibilityElement(false)
        arena.onHUD = { [weak self] hud in self?.show(hud) }
        root.addSubview(arena)
        headline.font = .systemFont(ofSize: 13, weight: .semibold)
        headline.textColor = NSColor.white.withAlphaComponent(0.78)
        headline.alignment = .center
        headline.lineBreakMode = .byTruncatingTail
        headline.setAccessibilityRole(.staticText)
        roster.onPeek = { [weak self] key in self?.onSelect?(key) }
        roster.onDecide = { [weak self] key, allow in self?.decide(key, allow: allow) }
        roster.onOption = { [weak self] key, option in self?.choose(key, option: option) }
        roster.onAnswer = { [weak self] key in self?.actions.openChat(key) }
        for part in [headline, roster] as [NSView] {
            part.translatesAutoresizingMaskIntoConstraints = false
            root.addSubview(part)
        }
        NSLayoutConstraint.activate([
            arena.leadingAnchor.constraint(equalTo: root.leadingAnchor),
            arena.trailingAnchor.constraint(equalTo: root.trailingAnchor),
            arena.topAnchor.constraint(equalTo: root.topAnchor),
            arena.bottomAnchor.constraint(equalTo: root.bottomAnchor),
            headline.topAnchor.constraint(equalTo: root.safeAreaLayoutGuide.topAnchor, constant: 10),
            headline.centerXAnchor.constraint(equalTo: root.centerXAnchor),
            headline.widthAnchor.constraint(lessThanOrEqualTo: root.widthAnchor, constant: -40),
            roster.topAnchor.constraint(equalTo: headline.bottomAnchor, constant: 10),
            roster.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: 16),
            roster.trailingAnchor.constraint(lessThanOrEqualTo: root.trailingAnchor, constant: -16),
        ])
        let press = NSClickGestureRecognizer(target: self, action: #selector(pressed(_:)))
        arena.addGestureRecognizer(press)
        view = root
        paint()
        observers.append(
            NotificationCenter.default.addObserver(forName: MacTheme.Chrome.didRepaint, object: nil, queue: .main) {
                [weak self] _ in MainThread.call { self?.paint() }
            })
        observers.append(
            NSWorkspace.shared.notificationCenter.addObserver(
                forName: NSWorkspace.accessibilityDisplayOptionsDidChangeNotification, object: nil, queue: .main
            ) { [weak self] _ in MainThread.call { self?.paint() } })
    }

    override func viewDidLayout() {
        super.viewDidLayout()
        let below = view.isFlipped ? roster.frame.minY : view.bounds.height - roster.frame.maxY
        arena.chromeTop = below + roster.reserve + 8
        guard view.bounds.size != readSize else { return }
        readSize = view.bounds.size
        if isLive, !isScripted { reread() }
    }

    private func paint() {
        let palette = WallPalette.current(theme: ThemeSelection.theme)
        view.layer?.backgroundColor = palette.deep.watchColor().cgColor
        arena.paint(palette: ThemeSelection.theme.dark, wall: palette, dark: true)
        arena.hold(still: NSWorkspace.shared.accessibilityDisplayShouldReduceMotion)
    }

    /// Draws while the lens shows and somebody can see the window; lets the GPU and the tower rest
    /// otherwise.
    func setLive(_ on: Bool) {
        guard on != isLive else { return }
        isLive = on
        if on {
            arena.start()
            if isScripted { startScript() } else { reread() }
        } else {
            scripted?.cancel()
            scripted = nil
            arena.stop()
        }
    }

    func apply(board next: AgentBoard) {
        board = next
        guard isLive, !isScripted else { return }
        reread()
    }

    /// The clock moved: the wall's ages and the cooling of what ended move with it.
    func tick() {
        guard isLive, !isScripted else { return }
        reread()
    }

    func actionsChanged() {
        roster.asks(wall.tiles, actions: actions)
    }

    private func reread() {
        let size = view.bounds.size
        let aspect = size.height > 0 ? Double(size.width / size.height) : 1.5
        let next = AgentWall.read(
            board: board, hour: nil, now: Date(), aspect: aspect, gridAspect: aspect, pages: false,
            previous: previous)
        previous = next
        take(next)
    }

    private func take(_ next: AgentWall) {
        wall = next
        arena.show(next)
        roster.asks(next.tiles, actions: actions)
        let stands = ArenaStands.seats(next)
        roster.seats(stands.seats, more: stands.more)
    }

    private func startScript() {
        scripted?.cancel()
        scripted = Task { [weak self] in
            var beat = 0
            while !Task.isCancelled {
                guard let self else { return }
                self.take(AgentDemo.arenaWall(now: Date(), beat: beat))
                beat += 1
                try? await Task.sleep(for: .seconds(AgentDemo.arenaBeat))
            }
        }
    }

    /// The fighter whose peek the inspector holds, lit on the roster.
    func select(key: String?) {
        selected = key
        roster.highlight(key)
    }

    /// The arrows step through the roster, Return opens the chat of the one selected, and Escape
    /// lets it go.
    private func key(_ event: NSEvent) -> Bool {
        let order = roster.order
        switch event.keyCode {
        case 123, 124:
            guard !order.isEmpty else { return false }
            let at = selected.flatMap { order.firstIndex(of: $0) }
            let step = event.keyCode == 124 ? 1 : -1
            let next = at.map { ($0 + step + order.count) % order.count } ?? (step > 0 ? 0 : order.count - 1)
            onSelect?(order[next])
            return true
        case 36, 76:
            guard selected != nil else { return false }
            onOpenChat?()
            return true
        case 53:
            guard selected != nil else { return false }
            onSelect?(nil)
            return true
        default:
            return false
        }
    }

    private func show(_ hud: ArenaHUD) {
        roster.show(hud.roster)
        headline.stringValue = hud.headline
        headline.isHidden = hud.headline.isEmpty
    }

    private func decide(_ key: String, allow: Bool) {
        guard let ask = wall.tiles.first(where: { $0.id == key })?.ask else { return }
        guard ask.isApproval else {
            actions.openChat(key)
            return
        }
        actions.decide(key, ask: ask, allow: allow)
    }

    private func choose(_ key: String, option: String) {
        guard let ask = wall.tiles.first(where: { $0.id == key })?.ask else { return }
        actions.choose(key, ask: ask, option: option)
    }

    @objc private func pressed(_ press: NSClickGestureRecognizer) {
        guard let key = arena.fighter(at: press.location(in: arena)) else { return }
        onSelect?(key)
    }

    /// Where a fighter stands in this view, for a self-test and a peek to stand beside.
    func box(of key: String) -> CGRect? {
        guard let box = arena.hud.fighters.first(where: { $0.id == key })?.box else { return nil }
        return CGRect(x: box.x, y: box.y, width: box.width, height: box.height)
    }
}

/// The lens's ground, which takes the keyboard so the arrows can walk the roster.
@MainActor
private final class ArenaRoot: NSView {
    var onKey: ((NSEvent) -> Bool)?

    override var acceptsFirstResponder: Bool { true }

    override func keyDown(with event: NSEvent) {
        if onKey?(event) == true { return }
        super.keyDown(with: event)
    }
}
