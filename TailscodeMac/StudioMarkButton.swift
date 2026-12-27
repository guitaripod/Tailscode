import AppKit
import TailscodeCore

/// The toolbar's way in to the Studio, wearing how both its lanes stand as light round its own edge.
///
/// A place reached through a menu item alone is a preference; reached through a control that sits with the
/// window's other primary actions it is what it actually is: an action, the same weight as starting a
/// chat. While the other machine is working the control says how far it is, so a person who closed the
/// Studio can still see it, and it stays lit after it ends until the ending has been looked at. One light
/// speaks for pictures and clips (``StudioDoorLight``), and a press opens the lane it speaks for. A tooltip
/// is not read aloud, so what it promises goes into the accessibility label as well, and the ring says
/// where the work is only to somebody who can see it.
@MainActor
final class StudioMarkButton: NSButton {
    private let ring = ForgeRingView()

    init(target: AnyObject?, action: Selector) {
        super.init(frame: .zero)
        image = NSImage(
            systemSymbolName: StudioEntryPoint.symbol, accessibilityDescription: StudioEntryPoint.title)
        setButtonType(.momentaryPushIn)
        bezelStyle = .toolbar
        isBordered = true
        self.target = target
        self.action = action
        ring.translatesAutoresizingMaskIntoConstraints = false
        addSubview(ring)
        NSLayoutConstraint.activate([
            ring.leadingAnchor.constraint(equalTo: leadingAnchor),
            ring.trailingAnchor.constraint(equalTo: trailingAnchor),
            ring.topAnchor.constraint(equalTo: topAnchor),
            ring.bottomAnchor.constraint(equalTo: bottomAnchor),
        ])
        for name in [
            MacStudioNotices.lightDidChange, ForgeStore.didChange, ImageGenStore.didChange,
        ] {
            NotificationCenter.default.addObserver(
                self, selector: #selector(lightMoved), name: name, object: nil)
        }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    /// The mark follows the window, not the process. Watching from `init` and never letting go left
    /// every control ever built being called back for the life of the app — invisible while it only
    /// costs a call, and not invisible at all once the runner's table, which is keyed by the
    /// object's address, hands a dead button's slot to whatever is allocated there next. A toolbar
    /// takes an item's view out of the hierarchy and puts it back, so this is the hook that says
    /// when the ring is worth keeping current: on the way in it watches and draws itself at once,
    /// on the way out it lets go.
    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        guard window != nil else {
            ForgeRunner.shared.unwatch(self)
            return
        }
        ForgeRunner.shared.watch(self) { [weak self] in self?.render() }
        render()
    }

    @objc private func lightMoved() { render() }

    /// Says how things stand now.
    func render() {
        let reading = StudioDoorLight.now
        ring.show(reading.light)
        toolTip = reading.tooltip(configured: StudioDoorLight.isConfigured)
        setAccessibilityLabel(reading.label())
    }

    /// The ring itself, for a harness that proves what the light says without a picture of it.
    var ringView: ForgeRingView { ring }
}

extension StudioDoorLight {
    /// How both lanes stand on this Mac now.
    @MainActor
    static var now: StudioDoorLight {
        let pictures = MacStudioNotices.shared
        return read(
            image: pictures.light, out: pictures.out, video: ForgeRunner.shared.light, last: StudioLaneMemory.lane())
    }

    /// Whether a machine that makes pictures or clips is known.
    @MainActor
    static var isConfigured: Bool { ImageGenDoor.current().isOpen || ForgeRunner.shared.endpoint != nil }
}
