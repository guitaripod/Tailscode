import AppKit
import TailscodeCore
import TailscodeMetal

/// The glass the world is seen through: the world itself, which Metal draws edge to edge, the clear
/// buttons over what it draws to be pressed, and everything a hand does that is not a press: the
/// pointer leans the world, a drag on open ground moves the window, a pinch carries the globe and a
/// key does what a key does.
@MainActor
final class ColosseumStageView: NSView {
    struct Hand {
        /// A key nothing in the world took; false lets it go on.
        var key: @MainActor (NSEvent) -> Bool = { _ in false }
        /// Fingers that pinch, with how far apart they are against where they began.
        var pinch: @MainActor (Pinch) -> Void = { _ in }
        /// Somebody is there.
        var stir: @MainActor () -> Void = {}
        /// Whether a click on the world itself does anything, and what it does.
        var takesClicks: @MainActor () -> Bool = { false }
        var click: @MainActor () -> Void = {}
    }

    enum Pinch {
        case moved(scale: Double)
        case ended(scale: Double, speed: Double)
    }

    let world: ColosseumMetalView
    let buttons: ColosseumButtons
    var hand = Hand()
    /// Whether the pointer leans the world.
    var leans = true
    private var tracking: NSTrackingArea?
    private var hovered: ColosseumControl?
    private var pinched: (scale: Double, speed: Double, at: TimeInterval)?

    /// The raid is heard through `mixer`, and how far it has come is kept in `ledger`.
    init(frame: NSRect, mixer: RaidMixer? = nil, ledger: RaidLedger = RaidLedger()) {
        world = ColosseumMetalView(frame: frame, pace: 1, mixer: mixer, ledger: ledger)
        buttons = ColosseumButtons(frame: frame)
        super.init(frame: frame)
        keepsTab()
        wantsLayer = true
        for view in [world, buttons] as [NSView] {
            view.autoresizingMask = [.width, .height]
            addSubview(view)
        }
        world.setAccessibilityElement(false)
        setAccessibilityLabel("Colosseum")
        world.insets = ColosseumScreen.Insets()
        world.onControls = { [weak self] in self?.offer($0) }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    override var isFlipped: Bool { true }
    override var acceptsFirstResponder: Bool { true }

    private func offer(_ controls: [ColosseumControl]) {
        buttons.show(controls)
        guard let window, window.isKeyWindow || hovered != nil else { return }
        point(at: convert(window.mouseLocationOutsideOfEventStream, from: nil))
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let tracking { removeTrackingArea(tracking) }
        let area = NSTrackingArea(rect: .zero, options: [.mouseMoved, .mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self)
        addTrackingArea(area)
        tracking = area
    }

    override func mouseMoved(with event: NSEvent) {
        hand.stir()
        let point = convert(event.locationInWindow, from: nil)
        self.point(at: point)
        guard leans, bounds.width > 1, bounds.height > 1 else { return }
        world.leans(Double(point.x / bounds.width) * 2 - 1, Double(point.y / bounds.height) * 2 - 1)
    }

    override func mouseExited(with event: NSEvent) {
        point(at: nil)
        world.leans(0, 0)
    }

    /// What lies under the pointer is lit, and the pointer says it can be pressed.
    private func point(at point: NSPoint?) {
        let control = point.flatMap { bounds.contains($0) ? buttons.button(at: $0)?.control : nil }
        guard control != hovered else { return }
        let was = hovered?.id
        hovered = control
        guard control?.id != was else { return }
        world.hover(control?.id)
        (control == nil ? NSCursor.arrow : NSCursor.pointingHand).set()
    }

    override func mouseDown(with event: NSEvent) {
        hand.stir()
        window?.makeFirstResponder(self)
        if event.clickCount == 2, convert(event.locationInWindow, from: nil).y < Self.titleBar { return titleBarAction() }
        if hand.takesClicks(), isClick(event) { hand.click() } else { window?.performDrag(with: event) }
    }

    /// Whether the button comes up again before the pointer has gone anywhere.
    private func isClick(_ event: NSEvent) -> Bool {
        let from = event.locationInWindow
        while let next = window?.nextEvent(matching: [.leftMouseUp, .leftMouseDragged]) {
            if next.type == .leftMouseUp { return true }
            if hypot(next.locationInWindow.x - from.x, next.locationInWindow.y - from.y) > 3 { return false }
        }
        return false
    }

    /// How far down a double click is one on the window's title bar.
    private static let titleBar: CGFloat = 32

    /// What the person chose a double click on a title bar to do.
    private func titleBarAction() {
        switch UserDefaults.standard.string(forKey: "AppleActionOnDoubleClick") {
        case "Minimize": window?.performMiniaturize(nil)
        case "None": break
        default: window?.performZoom(nil)
        }
    }

    /// Any key brings the light back, which is all the one that dims the world does in the dark.
    override func keyDown(with event: NSEvent) {
        let wasDark = world.isResting
        hand.stir()
        if wasDark, event.charactersIgnoringModifiers == "d" { return }
        if !hand.key(event) { super.keyDown(with: event) }
    }

    override func magnify(with event: NSEvent) {
        switch event.phase {
        case .began:
            pinched = (1, 0, event.timestamp)
        case .changed:
            guard let last = pinched else { return }
            let scale = max(0, last.scale + Double(event.magnification)), since = max(0.001, event.timestamp - last.at)
            pinched = (scale, last.speed * 0.6 + (scale - last.scale) / since * 0.4, event.timestamp)
            hand.pinch(.moved(scale: scale))
        case .ended, .cancelled:
            guard let last = pinched else { return }
            pinched = nil
            hand.pinch(.ended(scale: last.scale, speed: event.phase == .ended ? last.speed : 0))
        default:
            break
        }
    }
}

/// A press on the world where nothing stands takes hold of its window, which no letter could.
extension ColosseumStageView: KeyAnswering {
    var answersPress: Bool { false }
}
