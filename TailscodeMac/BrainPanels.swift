import AppKit
import TailscodeCore

/// The type of Ironwit's panels: the ramp at its normal size. A panel is laid out in points of its
/// own and magnified whole (`BrainPanelView`), so a size of its own, the chat's and the window's
/// zoom are in the magnification, and a font that answered to them too would be enlarged twice.
@MainActor
enum BrainType {
    static func font(_ role: TypeRole) -> NSFont { MacTheme.Ramp.font(role, scale: TypeScale.standard) }

    static func attributes(
        _ role: TypeRole, color: NSColor = MacTheme.Color.label
    ) -> [NSAttributedString.Key: Any] {
        MacTheme.Ramp.attributes(role, color: color, scale: TypeScale.standard)
    }
}

/// The person's setup of Ironwit worked out for this window. Every open row asks on every layout,
/// so the answer is held until a size, the zoom or the setup itself changes.
@MainActor
enum BrainPanels {
    private static var held: NeuralPanels?
    private static var watches: [NSObjectProtocol] = []
    /// A check sets this so what it measures is the design, whatever the machine holds.
    static var override: NeuralPanels? { didSet { forget() } }

    static var current: NeuralPanels {
        if let held { return held }
        watch()
        let made = override ?? NeuralPanelStore.current().resolved(
            zoom: Double(MacTheme.UIScale.zoom), chat: { TypeScaleStore.scale($0) })
        held = made
        return made
    }

    static func forget() { held = nil }

    private static func watch() {
        guard watches.isEmpty else { return }
        for name in [NeuralPanelStore.didChange, TypeScaleStore.didChange] {
            watches.append(
                NotificationCenter.default.addObserver(forName: name, object: nil, queue: nil) { _ in
                    MainThread.call { forget() }
                })
        }
    }
}

/// The place one panel of Ironwit stands in: a rectangle of the row whose inside is measured in the
/// panel's own points. The panel fills it at its normal size and AppKit draws it magnified, words
/// and lines at the pixels they land on, so nothing inside knows it is being looked at closer.
@MainActor
final class BrainPanelView: NSView {
    private(set) var zoom: CGFloat = 1

    init(_ panel: NSView? = nil) {
        super.init(frame: .zero)
        wantsLayer = true
        if let panel { addSubview(panel) }
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    nonisolated override var isFlipped: Bool { true }

    /// Stands the panel at `rect` of its superview, magnified by `zoom`.
    func place(_ rect: CGRect, zoom next: Double) {
        let scale = CGFloat(next)
        let inside = CGSize(width: rect.width / scale, height: rect.height / scale)
        let changed = abs(scale - zoom) > 0.0001
        zoom = scale
        if frame != rect { frame = rect }
        if bounds.size != inside || bounds.origin != .zero { bounds = CGRect(origin: .zero, size: inside) }
        for view in subviews where view.frame != bounds { view.frame = bounds }
        if changed { redraw(self) }
    }

    /// Everything inside draws again at the pixels it now covers.
    private func redraw(_ view: NSView) {
        view.needsDisplay = true
        for child in view.subviews { redraw(child) }
    }

    override func hitTest(_ point: NSPoint) -> NSView? {
        let hit = super.hitTest(point)
        return hit === self ? nil : hit
    }
}

extension NSView {
    /// How many pixels one point of this view covers: the display's scale and the magnification of
    /// every panel around it. What a picture or a hand-made text layer is made at.
    var pixelsPerPoint: CGFloat {
        let backing = window?.backingScaleFactor ?? 2
        guard window != nil else { return backing }
        let across = convert(NSSize(width: 1, height: 1), to: nil).width
        return backing * max(across, 0.1)
    }
}
