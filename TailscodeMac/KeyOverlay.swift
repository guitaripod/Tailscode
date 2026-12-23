import AppKit
import TailscodeCore

/// The letters and keys of one window, drawn over everything in it, its toolbar included, and in
/// nobody's way: nothing moves to make room for them and no click ever lands on them.
///
/// Each one is a small view of its own. A single view as large as the window would cost a picture as
/// large as the window every time one letter goes.
@MainActor
final class KeyOverlay: NSView {
    /// One cap and what it says.
    struct Face: Equatable {
        let frame: SplitRect
        let text: String
        /// How many of its letters have been typed.
        var typed = 0
        let isHint: Bool
    }

    private var caps: [KeyCapFace] = []
    private var shown: [Face] = []
    private let ring = KeyRing()

    private init(over root: NSView) {
        super.init(frame: root.bounds)
        autoresizingMask = [.width, .height]
        setAccessibilityElement(false)
        addSubview(ring)
        NotificationCenter.default.addObserver(
            self, selector: #selector(repaint), name: MacTheme.Chrome.didRepaint, object: nil)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    override var isFlipped: Bool { true }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    /// The window's own, made the first time it is asked for and always on top of what came later.
    static func over(_ window: NSWindow) -> KeyOverlay? {
        guard let root = KeyFinder.root(of: window) else { return nil }
        if let known = known(over: window) {
            if root.subviews.last !== known { root.addSubview(known, positioned: .above, relativeTo: nil) }
            return known
        }
        let made = KeyOverlay(over: root)
        root.addSubview(made, positioned: .above, relativeTo: nil)
        return made
    }

    static func known(over window: NSWindow) -> KeyOverlay? {
        KeyFinder.root(of: window)?.subviews.last { $0 is KeyOverlay } as? KeyOverlay
    }

    /// Something of the window's, where the overlay draws.
    func place(_ frame: NSRect) -> SplitRect {
        let here = convert(frame, from: nil)
        return SplitRect(x: here.minX, y: here.minY, width: here.width, height: here.height)
    }

    var room: SplitRect { SplitRect(x: 0, y: 0, width: bounds.width, height: bounds.height) }

    func show(_ faces: [Face]) {
        guard faces != shown else { return }
        shown = faces
        while caps.count < faces.count {
            let cap = KeyCapFace()
            caps.append(cap)
            addSubview(cap)
        }
        for (index, cap) in caps.enumerated() {
            cap.isHidden = index >= faces.count
            if index < faces.count { cap.show(faces[index]) }
        }
    }

    var isEmpty: Bool { shown.isEmpty && ring.isHidden }

    /// Marks where the keyboard is in something that has no mark of its own for it.
    func circle(_ frame: NSRect?) {
        ring.stand(around: frame.map { convert($0, from: nil).insetBy(dx: -3, dy: -3) })
    }

    @objc private func repaint() {
        for cap in caps { cap.needsDisplay = true }
        ring.needsDisplay = true
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        repaint()
    }
}

/// One cap: the letters of a hint on the accent, or a key on the ground of a raised surface with the
/// edge a real one has.
@MainActor
final class KeyCapFace: NSView {
    private var face = KeyOverlay.Face(frame: SplitRect(x: 0, y: 0, width: 0, height: 0), text: "", isHint: true)

    init() {
        super.init(frame: .zero)
        wantsLayer = true
        setAccessibilityElement(false)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    override var isFlipped: Bool { true }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    /// The room its shadow and its edge take past the cap itself.
    private static let around: CGFloat = 2

    func show(_ next: KeyOverlay.Face) {
        let around = Self.around
        frame = NSRect(
            x: next.frame.x - around, y: next.frame.y - around, width: next.frame.width + around * 2,
            height: next.frame.height + around * 2)
        if next.text != face.text || next.typed != face.typed || next.isHint != face.isHint { needsDisplay = true }
        face = next
    }

    override func setFrameSize(_ newSize: NSSize) {
        if newSize != frame.size { needsDisplay = true }
        super.setFrameSize(newSize)
    }

    override func draw(_ dirtyRect: NSRect) {
        let cap = bounds.insetBy(dx: Self.around, dy: Self.around)
        face.isHint ? drawHint(in: cap) : drawKey(in: cap)
    }

    private func drawHint(in cap: NSRect) {
        NSColor.black.withAlphaComponent(0.35).setFill()
        NSBezierPath(roundedRect: cap.insetBy(dx: -1, dy: -1).offsetBy(dx: 0, dy: 1), xRadius: 5, yRadius: 5).fill()
        MacTheme.Color.accent.setFill()
        NSBezierPath(roundedRect: cap, xRadius: 4, yRadius: 4).fill()
        let words = NSMutableAttributedString(
            string: face.text,
            attributes: [.font: Self.font(isHint: true), .foregroundColor: MacTheme.Color.onAccent])
        words.addAttribute(
            .foregroundColor, value: MacTheme.Color.onAccent.withAlphaComponent(0.45),
            range: NSRange(location: 0, length: min(face.typed, words.length)))
        write(words, in: cap)
    }

    private func drawKey(in cap: NSRect) {
        let edge = MacTheme.Color.secondaryLabel
        let shape = NSBezierPath(roundedRect: cap, xRadius: 4, yRadius: 4)
        edge.withAlphaComponent(0.9).setFill()
        NSBezierPath(roundedRect: cap.offsetBy(dx: 0, dy: 1), xRadius: 4, yRadius: 4).fill()
        MacTheme.Color.windowGround.setFill()
        shape.fill()
        MacTheme.Color.canvasRaised.setFill()
        shape.fill()
        edge.withAlphaComponent(0.8).setStroke()
        NSBezierPath(roundedRect: cap.insetBy(dx: 0.5, dy: 0.5), xRadius: 3.5, yRadius: 3.5).stroke()
        write(
            NSAttributedString(
                string: face.text,
                attributes: [.font: Self.font(isHint: false), .foregroundColor: MacTheme.Color.label]), in: cap)
    }

    private func write(_ words: NSAttributedString, in cap: NSRect) {
        let size = words.size()
        words.draw(at: NSPoint(x: cap.midX - size.width / 2, y: cap.midY - size.height / 2))
    }

    /// A hint is read at a glance across the window, a key only when it is looked for.
    private static func font(isHint: Bool) -> NSFont {
        .systemFont(ofSize: ((isHint ? 11.5 : 9.5) * MacTheme.UIScale.factor).rounded(), weight: isHint ? .bold : .semibold)
    }

    /// How large a cap has to be for what it says, at least as wide as it is high.
    static func size(of text: String, isHint: Bool) -> KeyCapLayout.Size {
        let words = (text as NSString).size(withAttributes: [.font: font(isHint: isHint)])
        let height = ceil(words.height)
        return KeyCapLayout.Size(width: max(height, ceil(words.width) + height * 0.45), height: height)
    }
}

/// Where the keyboard is among things the system draws no ring around, or on ground its half clear ring
/// is lost on.
@MainActor
final class KeyRing: NSView {
    private let radius: CGFloat

    init(radius: CGFloat = 6) {
        self.radius = radius
        super.init(frame: .zero)
        wantsLayer = true
        isHidden = true
        setAccessibilityElement(false)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    /// Goes round `frame`, where its superview has it, and away for nil.
    func stand(around frame: NSRect?) {
        if isHidden != (frame == nil) { isHidden = frame == nil }
        guard let frame, self.frame != frame else { return }
        self.frame = frame
        needsDisplay = true
    }

    override var wantsUpdateLayer: Bool { true }

    override func updateLayer() {
        guard let layer else { return }
        layer.borderWidth = 2.5
        layer.cornerRadius = min(radius, bounds.height / 2)
        layer.cornerCurve = .continuous
        layer.borderColor = MacTheme.Color.accent.cgColor
    }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }
}
