import AppKit
import TailscodeCore

/// A way in to the Studio that wears the state of what it opens as light round its own edge.
///
/// A lane reached through a menu item alone is a preference; reached through a control that sits with the
/// window's other primary actions it is what it actually is: an action, the same weight as starting a
/// chat. While the other machine is working the control says how far it is, so a person who closed the
/// Studio can still see it, and it stays lit after it ends until the ending has been looked at. A tooltip
/// is not read aloud, so what it promises goes into the accessibility label as well, and the ring says
/// where the work is only to somebody who can see it.
@MainActor
class StudioMarkButton: NSButton {
    private let ring = ForgeRingView()

    init(symbol: String, title: String, target: AnyObject?, action: Selector) {
        super.init(frame: .zero)
        image = NSImage(systemSymbolName: symbol, accessibilityDescription: title)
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
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    func wear(_ light: ForgeLight, tip: String, label: String) {
        ring.show(light)
        toolTip = tip
        setAccessibilityLabel(label)
    }

    /// Says how things stand now.
    func render() {}

    /// The ring itself, for a harness that proves what the light says without a picture of it.
    var ringView: ForgeRingView { ring }
}

/// The toolbar's way in to video. Every word and the symbol are `ForgeEntryPoint`'s, and every frame of
/// the light is `ForgeLight`'s.
@MainActor
final class ForgeMarkButton: StudioMarkButton {
    init(target: AnyObject?, action: Selector) {
        super.init(
            symbol: ForgeEntryPoint.symbol, title: ForgeEntryPoint.title, target: target,
            action: action)
    }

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

    override func render() {
        let light = ForgeRunner.shared.light
        wear(
            light,
            tip: ForgeEntryPoint.tooltip(
                configured: ForgeRunner.shared.endpoint != nil, light: light),
            label: ForgeEntryPoint.accessibilityLabel(light: light))
    }
}

/// The toolbar's way in to pictures, which wears what every surface has asked for: the Studio's own and
/// each pane's that paints.
@MainActor
final class ImageMarkButton: StudioMarkButton {
    init(target: AnyObject?, action: Selector) {
        super.init(
            symbol: ImageGenEntryPoint.symbol, title: ImageGenEntryPoint.title, target: target,
            action: action)
        for name in [
            MacStudioNotices.lightDidChange, ForgeStore.didChange, ImageGenStore.didChange,
        ] {
            NotificationCenter.default.addObserver(
                self, selector: #selector(lightMoved), name: name, object: nil)
        }
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if window != nil { render() }
    }

    @objc private func lightMoved() { render() }

    override func render() {
        let notices = MacStudioNotices.shared
        let spoken = ImageGenEntryPoint.spoken(notices.light, out: notices.out)
        wear(
            notices.light,
            tip: spoken ?? ImageGenEntryPoint.tooltip(configured: ImageGenDoor.current().isOpen),
            label: spoken ?? ImageGenEntryPoint.title)
    }
}
