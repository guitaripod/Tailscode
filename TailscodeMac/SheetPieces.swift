import AppKit
import TailscodeCore

/// What the sheet's motion is applied to. AppKit owns the `transform` of a view's own layer — it resets
/// it from the view's frame rotation whenever the frame changes — so the sheet is moved by this
/// carrier's `sublayerTransform`, which nothing else writes. It passes every press through to whatever
/// is under it where it has nothing of its own.
@MainActor
final class SheetCarrier: NSView {
    override var isFlipped: Bool { true }

    override func hitTest(_ point: NSPoint) -> NSView? {
        let hit = super.hitTest(point)
        return hit === self ? nil : hit
    }

    /// A press the sheet's own content did not take is still the sheet's: AppKit offers an unhandled
    /// press to the view behind it, which here is the scrim, and answering that offer would close the
    /// sheet under a click that landed squarely inside it. Presses outside the sheet never come
    /// through the carrier at all, so the scrim keeps every press that is really the scrim's.
    override func mouseDown(with event: NSEvent) {}
}

/// A plain top-down view: the sheet's body and its clipped face lay their children out from the top,
/// as the rest of the Studio does.
@MainActor
final class SheetCanvas: NSView {
    override var isFlipped: Bool { true }
}

/// The hairline in the rule token along the sheet's top and sides, open at the bottom where the sheet is
/// flush with the window and a line would only sit on its edge. It is drawn rather than a shape layer
/// so that it is part of every picture the window gives of itself.
@MainActor
final class SheetEdge: NSView {
    override var isFlipped: Bool { true }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    override func draw(_ dirtyRect: NSRect) {
        let width = CGFloat(StudioSheetMotion.edgeHairlineWidth)
        let radius = CGFloat(StudioSheetMetrics.cornerRadius)
        let rect = bounds.insetBy(dx: width / 2, dy: width / 2)
        let path = NSBezierPath()
        path.move(to: NSPoint(x: rect.minX, y: bounds.maxY))
        path.line(to: NSPoint(x: rect.minX, y: rect.minY + radius))
        path.appendArc(
            withCenter: NSPoint(x: rect.minX + radius, y: rect.minY + radius), radius: radius,
            startAngle: 180, endAngle: 270)
        path.line(to: NSPoint(x: rect.maxX - radius, y: rect.minY))
        path.appendArc(
            withCenter: NSPoint(x: rect.maxX - radius, y: rect.minY + radius), radius: radius,
            startAngle: 270, endAngle: 360)
        path.line(to: NSPoint(x: rect.maxX, y: bounds.maxY))
        path.lineWidth = width
        MacTheme.Color.separator.setStroke()
        path.stroke()
    }
}

/// What takes the press behind the sheet and answers it with a dismissal — nothing is lost by a stray
/// click, since a draft and a render survive the sheet. It fills the window so that every press the
/// sheet does not hold is the sheet's to answer; the plain black dim it wears is its own child, because
/// a sheet stacked on another dims only the one beneath while still owning every press.
@MainActor
final class SheetScrim: NSView {
    var onPress: (() -> Void)?
    let dim = SheetDim()

    override var isFlipped: Bool { true }

    init() {
        super.init(frame: .zero)
        dim.wantsLayer = true
        dim.layer?.masksToBounds = true
        addSubview(dim)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func hitTest(_ point: NSPoint) -> NSView? {
        bounds.contains(convert(point, from: superview)) ? self : nil
    }

    override func mouseDown(with event: NSEvent) {
        onPress?()
    }

    override func accessibilityPerformPress() -> Bool {
        onPress?()
        return true
    }
}

/// The dim itself: a plain black layer whose opacity is the sheet's presence.
@MainActor
final class SheetDim: NSView {
    override var isFlipped: Bool { true }
}

/// The row a viewer's sheet carries in place of a title bar: controls leading, the title in the middle
/// and controls trailing, placed by frame on the sheet's canvas. The Studio's own row is a different
/// arrangement of the same idea.
@MainActor
final class SheetToolbarView: NSView {
    var leading: [NSView] = [] {
        didSet { replace(oldValue, with: leading) }
    }
    var title: NSView? {
        didSet {
            oldValue?.removeFromSuperview()
            if let title { addSubview(title) }
            needsLayout = true
        }
    }
    var trailing: [NSView] = [] {
        didSet { replace(oldValue, with: trailing) }
    }

    private static let edge: CGFloat = 12
    private static let spacing: CGFloat = 8

    override var isFlipped: Bool { true }

    private func replace(_ old: [NSView], with new: [NSView]) {
        old.forEach { $0.removeFromSuperview() }
        new.forEach { addSubview($0) }
        needsLayout = true
    }

    private func size(of view: NSView) -> NSSize {
        let intrinsic = view.intrinsicContentSize
        let natural =
            intrinsic.width >= 0 && intrinsic.height >= 0 ? intrinsic : view.fittingSize
        return NSSize(width: ceil(max(natural.width, Self.wordsWidth(of: view))), height: ceil(natural.height))
    }

    /// The width a label's own words take in the faces they are set in. A label's intrinsic width
    /// can be measured before its faces are settled and come back short, which clips the title.
    private static func wordsWidth(of view: NSView) -> CGFloat {
        guard let label = view as? NSTextField, !label.isEditable, !label.isBezeled else { return 0 }
        let words = label.attributedStringValue
        guard words.length > 0 else { return 0 }
        return words.size().width + 6
    }

    override func layout() {
        super.layout()
        let midY = bounds.height / 2
        var left = Self.edge
        for view in leading where !view.isHidden {
            let size = size(of: view)
            view.frame = NSRect(x: left, y: midY - size.height / 2, width: size.width, height: size.height)
            left = view.frame.maxX + Self.spacing
        }
        var right = bounds.width - Self.edge
        for view in trailing.reversed() where !view.isHidden {
            let size = size(of: view)
            view.frame = NSRect(
                x: right - size.width, y: midY - size.height / 2, width: size.width, height: size.height)
            right = view.frame.minX - Self.spacing
        }
        guard let title else { return }
        let room = max(0, right - left - Self.spacing)
        let natural = size(of: title)
        let width = min(natural.width, room)
        let centred = (bounds.width - width) / 2
        let x = min(max(centred, left + Self.spacing), right - width)
        title.frame = NSRect(x: x, y: midY - natural.height / 2, width: width, height: natural.height)
    }
}

extension SheetCarrier: KeyTwin {}

extension SheetScrim: KeyTwin {}
