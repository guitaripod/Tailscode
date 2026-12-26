import AppKit
import TailscodeCore

/// Where a lane's stage, shelf and dock are put in relation to each other — one arrangement for the
/// sheet and for a pane in the grid, so a pane IS the Studio's lane at pane size rather than a
/// second implementation of it. The stage fills the room with the dock floating over its foot, the
/// shelf is a rail beside it, and when the room is narrow the rail folds into a strip above the dock
/// and the dock's chips fold into one Settings control; where even a strip would leave no picture
/// worth showing, it stands aside. Nothing here names a lane: a lane hands over a stage, a dock and a
/// shelf and answers the keys.
@MainActor
final class StudioWorkspaceView: NSView {
    var onChange: ((StudioLaneChange) -> Void)?
    var onLaneKey: ((StudioLaneID) -> Void)?

    private(set) var lane: (any StudioLane)?
    private var shelf: StudioShelfView?
    private var cover: NSView?
    /// Whether something stands in place of the lane because there is no machine to talk about yet.
    var isCovered: Bool { cover != nil }
    let notice = StudioNotice()
    private var monitor: Any?
    private let scoped: Bool
    private(set) var folded = false

    /// Room left clear above the stage, for a host that floats something of its own over the top
    /// edge — a pane's identity strip, or the gap under the sheet's toolbar.
    var topPadding: CGFloat = 0 {
        didSet { needsLayout = true }
    }

    /// Height the host carries beside the workspace — the sheet's toolbar — so the folds are measured
    /// against the whole sheet rather than the part of it the workspace fills.
    var hostChromeHeight: CGFloat = 0 {
        didSet { needsLayout = true }
    }

    /// Whether the workspace paints the window's ground under everything it holds. The sheet paints
    /// its own opaque canvas, and a second fill over it would be a second colour.
    var paintsGround = true {
        didSet { restyle() }
    }

    /// Called when Esc is pressed with nothing standing over the stage to put away first. A pane has
    /// nothing to leave and sets none, so there the key goes on to the window.
    var onEscape: (() -> Void)?

    /// How many times `layout()` has run, so a check can show that the sheet's motion never makes the
    /// Studio lay itself out: the motion moves one layer and nothing inside it.
    private(set) var layoutPasses = 0

    /// - Parameter scoped: a workspace inside a pane answers the Studio's keys only while the key
    ///   window's focus is inside it, because the window holds a conversation's keys too; the sheet
    ///   answers them whenever it is up, because it owns the keyboard until it leaves.
    init(scoped: Bool) {
        self.scoped = scoped
        super.init(frame: .zero)
        wantsLayer = true
        addSubview(notice)
        setAccessibilityRole(.group)
        restyle()
        NotificationCenter.default.addObserver(
            self, selector: #selector(themeChanged), name: MacTheme.Chrome.didRepaint, object: nil)
    }

    @objc private func themeChanged() { restyle() }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        restyle()
    }

    /// The ground the stage and the shelf sit on: what a window is filled with beneath everything it
    /// holds, so the Studio is the same colour as the window around it under every theme.
    private func restyle() {
        effectiveAppearance.performAsCurrentDrawingAppearance {
            layer?.backgroundColor = paintsGround ? MacTheme.Color.windowGround.cgColor : nil
        }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    override var isFlipped: Bool { true }

    isolated deinit {
        EventLine.remove(monitor)
        lane?.unwatch(self)
    }

    /// Puts a lane in the workspace. Its stage and dock replace the last lane's, and the shelf is
    /// rebuilt over its tiles — the toolbar and the machine pill, which are the shell's, stay put.
    func setLane(_ next: any StudioLane) {
        if let lane {
            lane.unwatch(self)
            lane.stage.removeFromSuperview()
            lane.dock.removeFromSuperview()
        }
        cover?.removeFromSuperview()
        cover = nil
        shelf?.removeFromSuperview()
        lane = next
        next.onNotice = { [weak self] line, offer in self?.say(line, offer: offer) }
        addSubview(next.stage, positioned: .below, relativeTo: notice)
        let rail = StudioShelfView(lane: next)
        shelf = rail
        addSubview(rail, positioned: .below, relativeTo: notice)
        addSubview(next.dock, positioned: .below, relativeTo: notice)
        next.dock.onHeightChange = { [weak self] in self?.needsLayout = true }
        next.watch(self) { [weak self] change in self?.laneChanged(change) }
        needsLayout = true
        next.prepare()
        rail.reload(animated: false)
        arrangeCover()
    }

    /// Puts the lane's cover over everything of its own, or takes it away once there is a machine.
    private func arrangeCover() {
        let next = lane?.cover
        guard next !== cover else { return }
        cover?.removeFromSuperview()
        cover = next
        for part in [lane?.stage, lane?.dock, shelf] as [NSView?] { part?.isHidden = next != nil }
        if let next { addSubview(next, positioned: .above, relativeTo: nil) }
        needsLayout = true
    }

    private func laneChanged(_ change: StudioLaneChange) {
        arrangeCover()
        switch change {
        case .everything, .shelf:
            let wasBare = shelf?.isBare
            shelf?.reload()
            shelf?.refreshSelection()
            if shelf?.isBare != wasBare { needsLayout = true }
        case .tile(let id):
            shelf?.refreshTile(id)
        case .sketch, .progress:
            shelf?.refreshJobs()
        }
        onChange?(change)
    }

    /// One line from the lane that is not part of any state (a picture saved, copied, hidden) on a
    /// pill that stands over the foot of the stage for a moment, with what can be done about it.
    func say(_ line: String, offer: StudioOffer? = nil) {
        notice.say(line, offer: offer)
        needsLayout = true
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        EventLine.remove(monitor)
        monitor = nil
        guard window != nil else { return }
        monitor = EventLine.add(.keyDown) { [weak self] event in
            guard let self else { return event }
            nonisolated(unsafe) let pressed = event
            let consumed = MainThread.call { self.handle(pressed) }
            return consumed ? nil : event
        }
        needsLayout = true
    }

    override func layout() {
        super.layout()
        layoutPasses += 1
        guard let lane, let shelf else { return }
        let dock = lane.dock
        let top = max(0, safeAreaInsets.top) + topPadding
        let inset: CGFloat = scoped ? 8 : 12
        if let cover {
            cover.frame = NSRect(x: 0, y: top, width: bounds.width, height: max(0, bounds.height - top))
            return
        }
        let gap: CGFloat = 10
        let rail = Double(bounds.width) >= StudioFolding.metrics.railMinimumWidth
        let stageWidth = max(
            0, bounds.width - 2 * inset - (rail ? gap + StudioTheme.shelfWidth : 0))
        let dockWidth = max(0, stageWidth - 2 * StudioTheme.dockInset)
        let dockHeight = dock.preferredHeight(forWidth: dockWidth)
        let arrangement = StudioFolding.arrange(
            width: Double(bounds.width), height: Double(bounds.height + hostChromeHeight),
            chrome: Double(hostChromeHeight + top + inset), dock: Double(dockHeight + StudioTheme.dockInset),
            isBare: shelf.isBare)
        folded = arrangement.shelf != .rail

        let stage = NSRect(
            x: inset, y: top, width: stageWidth, height: max(0, bounds.height - top - inset))
        lane.stage.frame = stage
        dock.frame = NSRect(
            x: stage.minX + StudioTheme.dockInset, y: stage.maxY - StudioTheme.dockInset - dockHeight,
            width: dockWidth, height: dockHeight)
        var reserve = dockHeight + StudioTheme.dockInset + 12
        shelf.isHidden = arrangement.shelf == .away
        switch arrangement.shelf {
        case .rail:
            shelf.orientation = .rail
            shelf.frame = NSRect(
                x: stage.maxX + gap, y: stage.minY, width: StudioTheme.shelfWidth, height: stage.height)
        case .strip:
            shelf.orientation = .strip
            reserve += StudioTheme.stripHeight + 8
            shelf.frame = NSRect(
                x: stage.minX + 8, y: dock.frame.minY - 8 - StudioTheme.stripHeight,
                width: max(0, stage.width - 16), height: StudioTheme.stripHeight)
        case .away:
            break
        }
        lane.stage.bottomReserve = reserve

        let foot = arrangement.shelf == .strip ? shelf.frame.minY : dock.frame.minY
        let size = notice.fitting(width: max(0, stage.width - 32))
        notice.frame = NSRect(
            x: (stage.midX - size.width / 2).rounded(), y: foot - 12 - size.height, width: size.width,
            height: size.height)
    }

    /// The keys the Studio answers while it is in front. In a pane they are resolved here rather than
    /// by the menu bar, because a pane's window holds a conversation's keys too and some of the
    /// Studio's chords are a conversation's verbs (⌘↩ sends, ⌘. stops a turn, ⌘E archives, ⌘⇧E lists
    /// the archive): while focus is in the pane they are the Studio's and never fall through to a chat
    /// nobody is looking at. In the sheet the conversation's menu items are disabled while it is up, so
    /// the menu bar answers the Studio's ⌘ chords and only what it cannot is taken here: Esc, the
    /// arrows, Space and Delete, and the chords the conversation's items still hold first: AppKit
    /// stops at the first item that wears a chord even when that item is disabled, so Generate would
    /// never be reached. The keys that write are only the Studio's while no text is being edited, and
    /// neither they nor Space are while a button has the keyboard, which presses itself with it.
    private func handle(_ event: NSEvent) -> Bool {
        guard let window, event.window === window, let lane, hasTheKeys else { return false }
        let editing = window.firstResponder is NSText || window.firstResponder is NSControl
        guard let key = StudioKeys.match(event, editing: editing) else { return false }
        if !scoped {
            guard !key.chord.command || key.sharesChordWithConversation else { return false }
        }
        switch key {
        case .close:
            return escape(lane)
        case .imageLane, .videoLane:
            guard let onLaneKey else { return false }
            onLaneKey(key == .imageLane ? .image : .video)
            return true
        case _ where cover != nil: return false
        case .generate, .several, .stop, .enhance, .editThis, .save, .again:
            if lane.offers(key) { lane.perform(key) }
            return true
        case .previousTile, .nextTile, .open, .copy, .remove:
            guard lane.offers(key) else { return false }
            lane.perform(key)
            return true
        }
    }

    /// Whether the Studio's keys are read here now: in a pane while the keyboard is somewhere in it, in
    /// the sheet while that has the window's keyboard to itself.
    var hasTheKeys: Bool {
        guard let window else { return false }
        guard scoped else { return StudioWindowController.shared.sheetOwnsKeys(in: window) }
        return (window.firstResponder as? NSView)?.isDescendant(of: self) == true
    }

    /// The Studio a control belongs to, when it is part of one.
    static func around(_ view: NSView) -> StudioWorkspaceView? {
        sequence(first: view, next: \.superview).lazy.compactMap { $0 as? StudioWorkspaceView }.first
    }

    /// What Esc does: it puts away the card that stands over the stage, else it leaves. It never stops
    /// a render, because with several on their way leaving must not be what takes one back.
    @discardableResult
    private func escape(_ lane: any StudioLane) -> Bool {
        if lane.dock.putAwayCard() { return true }
        guard let onEscape else { return false }
        onEscape()
        return true
    }

    /// Esc as the key monitor would hand it over, for a check that has no keyboard.
    func pressEscape() { lane.map { _ = escape($0) } }

    /// Whether the lane answers a menu item for `key` right now, for the menu bar's validation.
    func offers(_ key: StudioKey) -> Bool {
        switch key {
        case .imageLane, .videoLane: return onLaneKey != nil
        default: return cover == nil && lane?.offers(key) ?? false
        }
    }

    func perform(_ key: StudioKey) {
        switch key {
        case .imageLane: onLaneKey?(.image)
        case .videoLane: onLaneKey?(.video)
        default: lane?.perform(key)
        }
    }

    /// The workspace the key window's focus is in, for a menu bar that has to act on whichever
    /// Studio is in front — the sheet's while it is up, else a pane's. With no key window, which is an
    /// application that is not active, the sheet answers for the window it is in.
    static func current(in window: NSWindow?) -> StudioWorkspaceView? {
        guard let window = window ?? StudioWindowController.shared.sheet?.host else { return nil }
        if let sheet = StudioWindowController.shared.sheetWorkspace(in: window) { return sheet }
        var view = window.firstResponder as? NSView
        while let held = view {
            if let workspace = held as? StudioWorkspaceView { return workspace }
            view = held.superview
        }
        return nil
    }
}

/// What the services menu and a nearby iPhone hand to whatever is in front: AppKit walks up from the
/// focused view asking who takes pictures, and here it is the Studio, wherever inside it the keyboard
/// is.
extension StudioWorkspaceView: @MainActor NSServicesMenuRequestor {
    override func validRequestor(
        forSendType sendType: NSPasteboard.PasteboardType?, returnType: NSPasteboard.PasteboardType?
    ) -> Any? {
        if sendType == nil, let returnType, lane != nil, NSImage.imageTypes.contains(returnType.rawValue) {
            return self
        }
        return super.validRequestor(forSendType: sendType, returnType: returnType)
    }

    func readSelection(from pboard: NSPasteboard) -> Bool { lane?.take(from: pboard) ?? false }
}

/// The keys of the Studio, matched from an event. Kept apart from the view so `--selftest` can prove
/// the table without a window.
enum StudioKeys {
    static func match(_ event: NSEvent, editing: Bool) -> StudioKey? {
        let flags = event.modifierFlags.intersection([.command, .shift, .option, .control])
        let character = event.charactersIgnoringModifiers?.lowercased() ?? ""
        return match(
            keyCode: event.keyCode, character: character, command: flags.contains(.command),
            shift: flags.contains(.shift), other: flags.contains(.option) || flags.contains(.control),
            editing: editing)
    }

    static func match(
        keyCode: UInt16, character: String, command: Bool, shift: Bool, other: Bool, editing: Bool
    ) -> StudioKey? {
        guard !other else { return nil }
        let isReturn = keyCode == 36 || keyCode == 76
        if command {
            if isReturn { return shift ? .several : .generate }
            switch (character, shift) {
            case (".", false): return .stop
            case ("e", false): return .enhance
            case ("e", true): return .editThis
            case ("r", true): return .again
            case ("1", false): return .imageLane
            case ("2", false): return .videoLane
            case ("s", false): return .save
            default: return nil
            }
        }
        if shift { return nil }
        switch keyCode {
        case 53: return .close
        case 51, 117: return editing ? nil : .remove
        case 123: return editing ? nil : .previousTile
        case 124: return editing ? nil : .nextTile
        case 49: return editing ? nil : .open
        default: return nil
        }
    }
}
