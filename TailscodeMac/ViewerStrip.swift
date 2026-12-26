import AppKit
import MidgarCore
import TailscodeCore

/// The filmstrip under the viewer's page: every picture it holds as a small tile, the one being shown
/// wider in the middle, a press or a drag along it turning to any of them.
///
/// It is one view that draws the tiles near the page (`ViewerFilmstrip`) from the small copies already
/// held, so a feed of five hundred pictures costs the dozen tiles in sight. It slides to the next page
/// rather than jumping there, unless motion is reduced.
@MainActor
final class ViewerStrip: NSView {
    static let height: CGFloat = 60

    /// What a tile draws, or nil while it has nothing to draw.
    var picture: ((Int) -> NSImage?)?
    /// Asks for a picture a tile in sight does not have.
    var ask: ((Int) -> Void)?
    /// A tile was pressed or dragged to.
    var chosen: ((Int) -> Void)?
    var motionAllowed: () -> Bool = { StudioTheme.motionAllowed }

    private(set) var count = 0
    private(set) var index = 0
    /// The page the strip is centred on as it is drawn, which follows `index` a frame at a time.
    private var drawn = 0.0
    private var link: CADisplayLink?
    private var lastFrame = 0.0
    private var pressed: CGFloat = 0
    private var dragStart = 0
    private var wheel: CGFloat = 0

    init() {
        super.init(frame: .zero)
        isHidden = true
        setAccessibilityElement(false)
        setAccessibilityHidden(true)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    override var isFlipped: Bool { true }

    /// Shows `count` pictures with the page at `index`. `settled` puts the strip there at once, for other
    /// pictures than the ones it held.
    func show(count: Int, index: Int, settled: Bool) {
        self.count = count
        self.index = index
        isHidden = count < 2
        let isFar = abs(Double(index) - drawn) > Double(ViewerFilmstrip.reach)
        if settled || isFar || window == nil || !motionAllowed() {
            rest()
        } else if drawn != Double(index) {
            slide()
        }
        needsDisplay = true
    }

    private func rest() {
        drawn = Double(index)
        link?.invalidate()
        link = nil
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if window == nil { rest() }
    }

    private func slide() {
        guard link == nil else { return }
        lastFrame = CACurrentMediaTime()
        let made = displayLink(target: self, selector: #selector(step(_:)))
        made.preferredFrameRateRange = MidgarFrameRate.motion.range(on: self)
        made.add(to: .main, forMode: .common)
        link = made
    }

    /// Follows the page a frame at a time and stops once it is there.
    @objc private func step(_ link: CADisplayLink) {
        let now = CACurrentMediaTime()
        let elapsed = min(0.05, now - lastFrame)
        lastFrame = now
        drawn += (Double(index) - drawn) * (1 - exp(-elapsed * 16))
        if abs(Double(index) - drawn) < 0.004 { rest() }
        needsDisplay = true
    }

    /// A tile's place with the page `drawn` of the way between two: the wide one shrinks as the next
    /// grows, so the strip's length never changes.
    private func place(of at: Int) -> NSRect {
        let near = max(0, 1 - abs(Double(at) - drawn))
        let extra = ViewerFilmstrip.chosen - ViewerFilmstrip.tile
        let wide = ViewerFilmstrip.tile + extra * near
        let away = Double(at) - drawn
        let middle =
            Double(bounds.width) / 2 + away * (ViewerFilmstrip.tile + ViewerFilmstrip.gap)
            + min(1, max(-1, away)) * extra / 2
        return NSRect(
            x: middle - wide / 2, y: (Double(bounds.height) - ViewerFilmstrip.tile) / 2, width: wide,
            height: ViewerFilmstrip.tile)
    }

    private func tile(at x: CGFloat) -> Int? {
        ViewerFilmstrip.window(count: count, index: index).first {
            let place = place(of: $0).insetBy(dx: -ViewerFilmstrip.gap / 2, dy: 0)
            return x >= place.minX && x < place.maxX
        }
    }

    override func draw(_ dirtyRect: NSRect) {
        guard count > 1 else { return }
        let ground = NSColor(srgbRed: 0.16, green: 0.16, blue: 0.18, alpha: 1)
        let radius = CGFloat(ViewerFilmstrip.radius)
        for at in ViewerFilmstrip.window(count: count, index: Int(drawn.rounded())) {
            let place = place(of: at)
            guard place.maxX > 0, place.minX < bounds.width else { continue }
            if at == index {
                MacTheme.Color.accent.setFill()
                NSBezierPath(roundedRect: place.insetBy(dx: -2, dy: -2), xRadius: radius + 2, yRadius: radius + 2)
                    .fill()
            }
            ground.setFill()
            NSBezierPath(roundedRect: place, xRadius: radius, yRadius: radius).fill()
            guard let held = picture?(at) else {
                ask?(at)
                continue
            }
            PictureTilePaint.draw(held, in: place, radius: radius, ground: ground, alpha: at == index ? 1 : 0.62)
        }
    }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func mouseDown(with event: NSEvent) {
        pressed = convert(event.locationInWindow, from: nil).x
        dragStart = index
        guard let hit = tile(at: pressed) else { return }
        dragStart = hit
        if hit != index { chosen?(hit) }
    }

    override func mouseDragged(with event: NSEvent) {
        let along = convert(event.locationInWindow, from: nil).x - pressed
        guard abs(along) > 6 else { return }
        let step = Int((Double(along) / (ViewerFilmstrip.tile + ViewerFilmstrip.gap)).rounded())
        let next = min(max(0, dragStart + step), count - 1)
        if next != index { chosen?(next) }
    }

    override func mouseUp(with event: NSEvent) {}

    /// A wheel's notch is a page and a trackpad turns one for each tile's worth of travel.
    override func scrollWheel(with event: NSEvent) {
        let moved = abs(event.scrollingDeltaX) > abs(event.scrollingDeltaY) ? event.scrollingDeltaX : event.scrollingDeltaY
        guard moved != 0 else { return }
        var pages = moved > 0 ? -1 : 1
        if event.hasPreciseScrollingDeltas {
            wheel -= moved
            pages = Int(wheel / CGFloat(ViewerFilmstrip.tile))
            wheel -= CGFloat(pages) * CGFloat(ViewerFilmstrip.tile)
        }
        let next = min(max(0, index + pages), count - 1)
        if next != index { chosen?(next) }
    }
}

extension ViewerStrip: KeyTwin {}
