import AppKit
import TailscodeCore

/// Every sheet that is up in this app, in the order they were raised: the one the keyboard belongs to,
/// whether the conversation's chords are on, and how many may stand on one another
/// (`StudioSheetMetrics.maximumDepth`). Esc, ⌘W, Done and a press on the scrim reach only the top one,
/// because a sheet beneath is by construction not what anyone is looking at.
@MainActor
final class SheetStack {
    static let shared = SheetStack()

    private(set) var presenters: [SheetPresenter] = []

    /// The conversation's chords are on only when no sheet holds the keyboard: a sheet that has started
    /// to leave has already given it back.
    var conversationChordsEnabled: Bool {
        presenters.allSatisfy { $0.state.conversationChordsEnabled }
    }

    /// The sheet that owns the keyboard: the topmost one that has not started to leave.
    var keyOwner: SheetPresenter? {
        presenters.last { $0.state.capturesKeys }
    }

    /// The sheets that are standing or rising, which are the ones the limit counts.
    var live: [SheetPresenter] {
        presenters.filter { $0.state.capturesKeys }
    }

    func canRaise(_ presenter: SheetPresenter) -> Bool {
        presenters.contains { $0 === presenter } || live.count < StudioSheetMetrics.maximumDepth
    }

    func raise(_ presenter: SheetPresenter) {
        if !presenters.contains(where: { $0 === presenter }) { presenters.append(presenter) }
        renumber()
    }

    func remove(_ presenter: SheetPresenter) {
        presenters.removeAll { $0 === presenter }
        renumber()
        keyOwner?.sheet.refreshKeyLoop()
    }

    /// Takes every sheet but `presenter` away with no motion, for the moment something is raised that
    /// would otherwise end up under a sheet it has nothing to do with.
    func teardownOthers(than presenter: SheetPresenter) {
        for other in presenters where other !== presenter { other.teardown() }
    }

    /// Closes the top sheet when `chord` is ⌘W (or Ctrl+W where `command` is false) and the key window
    /// is the one the sheet is in. The sheet beneath, the window and every other window are not
    /// touched: the next press is theirs.
    func closesTop(chord: KeyChord, command: Bool, keyWindow: NSWindow?) -> Bool {
        guard let top = keyOwner, StudioSheetKeys.closes(chord, command: command),
            keyWindow == nil || keyWindow === top.sheet.host
        else { return false }
        top.dismiss()
        return true
    }

    private func renumber() {
        for (index, presenter) in presenters.enumerated() { presenter.sheet.depth = index }
    }
}

/// One sheet's life in a window: Core's `StudioSheetState` run over what the host does — rise, change
/// content, leave — and everything that has to be true around it. The keyboard is the sheet's while it
/// is up, the opener gets focus back the moment it starts to leave, and the conversation's chords are
/// off until then. Closing a sheet closes nothing else: what it showed lives above it.
@MainActor
final class SheetPresenter {
    let sheet: SheetView
    let stack: SheetStack
    private(set) var state: StudioSheetState = .closed
    var reducedMotion: () -> Bool = { !StudioTheme.motionAllowed }
    var onDismissed: (() -> Void)?
    var onClosed: (() -> Void)?

    private weak var opener: NSResponder?
    private var closeObserver: NSObjectProtocol?

    init(sheet: SheetView, stack: SheetStack = .shared) {
        self.sheet = sheet
        self.stack = stack
        sheet.onScrimPress = { [weak self] in self?.dismiss() }
    }

    /// Whether this sheet is up and holds the keyboard.
    var ownsKeys: Bool { state.capturesKeys && stack.keyOwner === self }

    /// Raises the sheet in `target`, or, when it is already up, tells the caller so it can change what
    /// it holds. `prepare` runs once the sheet is in the window and before it takes the keyboard, `ready`
    /// once it holds it. Raising over a stack that is already full does nothing and says so.
    @discardableResult
    func show(in target: NSWindow, lane: StudioLaneKind = .image, prepare: () -> Void = {}, ready: () -> Void = {})
        -> StudioSheetEffect
    {
        guard target.contentView != nil else { return .none }
        if state != .closed, let host = sheet.host, host !== target { move(to: target) }
        guard state != .closed || stack.canRaise(self) else { return .none }
        let (next, effect) = state.reduced(by: .show(lane: lane))
        state = next
        guard case .animateIn = effect else { return effect }
        stack.raise(self)
        if !sheet.holds(target.firstResponder as? NSView) { opener = target.firstResponder }
        sheet.install(in: target)
        watchClose(of: target)
        prepare()
        sheet.capture()
        ready()
        sheet.layoutSubtreeIfNeeded()
        sheet.animate(opening: true, reduced: reducedMotion()) { [weak self] in self?.motionFinished() }
        return effect
    }

    /// Puts a sheet that is not up in its window, laid out and out of sight, for a show that will
    /// only have to uncover it.
    func standBy(in target: NSWindow) {
        guard state == .closed, target.contentView != nil else { return }
        sheet.depth = 0
        sheet.standBy(in: target)
        watchClose(of: target)
    }

    /// Draws what stands by, then hides it.
    func drawAhead() {
        guard state == .closed else { return }
        sheet.displayIfNeeded()
        sheet.park()
    }

    /// Whether the sheet stands by in this window, laid out for the size the window has.
    func stands(in target: NSWindow) -> Bool {
        sheet.host === target && sheet.isParked && sheet.frame.size == target.contentView?.bounds.size
    }

    /// Starts the sheet leaving. The conversation's chords and its accessibility tree are back at
    /// once — the motion is a courtesy, not a state anything waits on. The animation is handed to the
    /// compositor before the opener's focus is restored (`CATransaction.flush`), because making the
    /// composer first responder is tens of milliseconds of AppKit work and it used to sit between
    /// the press and the first frame the sheet moved.
    func dismiss() {
        let (next, effect) = state.reduced(by: .dismiss)
        state = next
        guard effect == .animateOut else { return }
        let trace = Pace.traceStart()
        sheet.release()
        Pace.traceEnd("dismiss.release", trace)
        stack.keyOwner?.sheet.refreshKeyLoop()
        let leaving = Pace.traceStart()
        onDismissed?()
        Pace.traceEnd("dismiss.leaving", leaving)
        let motion = Pace.traceStart()
        sheet.animate(opening: false, reduced: reducedMotion()) { [weak self] in self?.motionFinished() }
        CATransaction.flush()
        Pace.traceEnd("dismiss.animate", motion)
        let focus = Pace.traceStart()
        restoreOpenerFocus()
        Pace.traceEnd("dismiss.focus", focus)
    }

    /// The motion ended: a rising sheet is at rest, a leaving one is parked out of sight with its
    /// overlay kept for the next show.
    func motionFinished() {
        let (next, _) = state.reduced(by: .finished)
        state = next
        guard next == .closed else { return }
        let trace = Pace.traceStart()
        sheet.park()
        Pace.traceEnd("dismiss.park", trace)
        stack.remove(self)
        let closed = Pace.traceStart()
        onClosed?()
        Pace.traceEnd("dismiss.closed", closed)
    }

    /// Takes the sheet away at once, with no motion to wait for: its window is closing, or something
    /// else has to stand where it was.
    func teardown() {
        let wasUp = state != .closed
        state = .closed
        opener = nil
        sheet.uninstall()
        if let closeObserver { NotificationCenter.default.removeObserver(closeObserver) }
        closeObserver = nil
        stack.remove(self)
        if wasUp { onClosed?() }
    }

    #if DEBUG
        /// Stops the motion where it stands and holds the sheet at `progress` of it, rising or leaving,
        /// so a frame in the middle of the move can be photographed. The state is the one the motion
        /// was in, so the keys and the menu answer as they would at that moment.
        func hold(at progress: Double, closing: Bool) {
            if closing {
                if state.capturesKeys {
                    sheet.release()
                    restoreOpenerFocus()
                }
                state = .closing
            } else {
                state = .opening
            }
            sheet.cancelMotion(settingPresence: progress, leaving: closing)
        }
    #endif

    /// Opening from another window takes the sheet out of the first one, with everything it held, and
    /// puts it in the second at rest.
    private func move(to window: NSWindow) {
        sheet.uninstall()
        sheet.install(in: window)
        sheet.apply(presence: 1)
        sheet.capture()
        opener = window.firstResponder
        if state == .opening { state = state.reduced(by: .finished).state }
        watchClose(of: window)
    }

    /// A window that closes with the sheet in it takes the sheet with it, with no motion to wait for.
    private func watchClose(of window: NSWindow) {
        if let closeObserver { NotificationCenter.default.removeObserver(closeObserver) }
        closeObserver = NotificationCenter.default.addObserver(
            forName: NSWindow.willCloseNotification, object: window, queue: .main
        ) { [weak self] _ in
            MainThread.call { self?.teardown() }
        }
    }

    /// Focus goes back to whatever held it when the sheet opened, or to nothing when that is gone.
    private func restoreOpenerFocus() {
        guard let window = sheet.host else { return }
        if let opener, window.makeFirstResponder(opener) { return }
        window.makeFirstResponder(nil)
    }
}
