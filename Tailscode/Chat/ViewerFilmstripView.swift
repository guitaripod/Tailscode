import MidgarCore
import TailscodeCore
import UIKit

/// The filmstrip under the viewer's page: every picture it holds as a small tile, the one being
/// shown wider in the middle. It follows the page under a finger, a press turns to a tile, and a drag
/// along it runs through the pictures and settles on one, as Photos does.
///
/// Only the tiles near the page exist (`ViewerFilmstrip`), so a feed of five hundred pictures costs
/// the few dozen round the one being read.
final class ViewerFilmstripView: UIView {
    static let height: CGFloat = 52

    /// A tile's picture where it is at hand, and how to get it where it is not.
    var held: ((Int) -> UIImage?)?
    var fetch: ((Int) async -> UIImage?)?
    /// A tile was pressed or run to.
    var onChoose: ((Int) -> Void)?

    private final class Tile: UIImageView {
        var isAsked = false
    }

    private var tiles: [Int: Tile] = [:]
    private var count = 0
    /// Which set of pictures the strip stands for: a picture that arrives for another is dropped.
    private var generation = 0
    private var position: CGFloat = 0
    private var chosen = 0
    private var dragStart: CGFloat = 0
    private var slide: CADisplayLink?
    private var target: CGFloat = 0
    /// Whether the strip was thrown, and so turns the page with every tile it passes.
    private var isThrown = false
    /// Whether a hand on the strip, or the strip settling, is what moves the page.
    var isDriving: Bool { slide != nil || pan.state == .began || pan.state == .changed }

    private lazy var pan = UIPanGestureRecognizer(target: self, action: #selector(dragged))

    override init(frame: CGRect) {
        super.init(frame: frame)
        clipsToBounds = false
        isAccessibilityElement = true
        accessibilityTraits = .adjustable
        addGestureRecognizer(pan)
        addGestureRecognizer(UITapGestureRecognizer(target: self, action: #selector(tapped)))
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    /// Stands for `count` pictures with the page at `index`, none of the tiles kept.
    func show(count: Int, index: Int) {
        stop()
        generation += 1
        self.count = count
        position = CGFloat(index)
        chosen = index
        for tile in tiles.values { tile.removeFromSuperview() }
        tiles = [:]
        isHidden = count < 2
        setNeedsLayout()
    }

    /// Follows the page: `position` is where it stands between two pictures.
    func follow(_ position: CGFloat) {
        guard !isDriving, count > 0 else { return }
        self.position = min(max(0, position), CGFloat(count - 1))
        chosen = Int(self.position.rounded())
        setNeedsLayout()
    }

    override var accessibilityLabel: String? {
        get { ViewerWords.allPictures }
        set {}
    }

    override var accessibilityValue: String? {
        get { count > 0 ? String(localized: "\(chosen + 1) of \(count)") : nil }
        set {}
    }

    override func accessibilityIncrement() { choose(chosen + 1) }
    override func accessibilityDecrement() { choose(chosen - 1) }

    override func point(inside point: CGPoint, with event: UIEvent?) -> Bool {
        bounds.insetBy(dx: 0, dy: -4).contains(point)
    }

    /// A tile's place with the page `position` of the way between two: the wide one shrinks as the
    /// next grows, so the strip's length never changes.
    private func frame(of index: Int) -> CGRect {
        let away = CGFloat(index) - position
        let extra = ViewerFilmstrip.chosen - ViewerFilmstrip.tile
        let wide = ViewerFilmstrip.tile + extra * max(0, 1 - abs(away))
        let middle = bounds.midX + away * Self.step + min(1, max(-1, away)) * extra / 2
        return CGRect(
            x: middle - wide / 2, y: (bounds.height - ViewerFilmstrip.tile) / 2, width: wide,
            height: ViewerFilmstrip.tile)
    }

    private static let step = CGFloat(ViewerFilmstrip.tile + ViewerFilmstrip.gap)

    override func layoutSubviews() {
        super.layoutSubviews()
        guard count > 1, bounds.width > 0 else { return }
        let reach = Int(bounds.width / 2 / Self.step) + 3
        let near = ViewerFilmstrip.window(count: count, index: Int(position.rounded()), reach: reach)
        for (index, tile) in tiles where !near.contains(index) {
            tile.removeFromSuperview()
            tiles[index] = nil
        }
        for index in near {
            let tile = tiles[index] ?? make(index)
            tile.frame = frame(of: index)
            tile.alpha = 0.55 + 0.45 * max(0, 1 - abs(CGFloat(index) - position))
            tile.layer.borderWidth = index == chosen ? 2 : 0
        }
    }

    private func make(_ index: Int) -> Tile {
        let tile = Tile(frame: frame(of: index))
        tile.contentMode = .scaleAspectFill
        tile.clipsToBounds = true
        tile.layer.cornerRadius = ViewerFilmstrip.radius
        tile.layer.cornerCurve = .continuous
        tile.layer.borderColor = Theme.Color.accent.resolvedColor(with: traitCollection).cgColor
        tile.backgroundColor = UIColor(white: 0.17, alpha: 1)
        addSubview(tile)
        tiles[index] = tile
        tile.image = held?(index)
        guard tile.image == nil, let fetch else { return tile }
        let mine = generation
        Task { [weak self, weak tile] in
            let image = await fetch(index)
            guard let self, self.generation == mine else { return }
            tile?.image = image
        }
        return tile
    }

    private func choose(_ index: Int) {
        guard (0..<count).contains(index) else { return }
        isThrown = false
        settle(on: index)
        turn(to: index)
    }

    private func turn(to index: Int) {
        guard index != chosen else { return }
        chosen = index
        Theme.Haptics.selection()
        onChoose?(index)
    }

    @objc private func tapped(_ gesture: UITapGestureRecognizer) {
        let x = gesture.location(in: self).x
        guard let hit = tiles.keys.first(where: { frame(of: $0).insetBy(dx: -ViewerFilmstrip.gap / 2, dy: 0).minX <= x
            && x < frame(of: $0).insetBy(dx: -ViewerFilmstrip.gap / 2, dy: 0).maxX })
        else { return }
        choose(hit)
    }

    @objc private func dragged(_ gesture: UIPanGestureRecognizer) {
        let last = CGFloat(count - 1)
        switch gesture.state {
        case .began:
            stop()
            dragStart = position
        case .changed:
            let asked = dragStart - gesture.translation(in: self).x / Self.step
            position = asked < 0 ? asked * 0.3 : asked > last ? last + (asked - last) * 0.3 : asked
            turn(to: Int(min(max(0, position), last).rounded()))
            setNeedsLayout()
        case .ended, .cancelled, .failed:
            isThrown = true
            let thrown = position - gesture.velocity(in: self).x * 0.14 / Self.step
            settle(on: Int(min(max(0, thrown), last).rounded()))
        default: break
        }
    }

    /// Glides to a tile, turning the page as each one passes, and stops there.
    private func settle(on index: Int) {
        target = CGFloat(index)
        guard !UIAccessibility.isReduceMotionEnabled, window != nil else {
            position = target
            turn(to: index)
            setNeedsLayout()
            return
        }
        guard slide == nil else { return }
        let link = CADisplayLink(target: self, selector: #selector(step(_:)))
        link.preferredFrameRateRange = MidgarFrameRate.motion.range()
        link.add(to: .main, forMode: .common)
        slide = link
    }

    @objc private func step(_ link: CADisplayLink) {
        let elapsed = min(0.05, link.targetTimestamp - link.timestamp)
        position += (target - position) * CGFloat(1 - exp(-elapsed * 14))
        if abs(target - position) < 0.004 { position = target }
        if isThrown { turn(to: Int(min(max(0, position), CGFloat(count - 1)).rounded())) }
        if position == target { stop() }
        setNeedsLayout()
    }

    private func stop() {
        slide?.invalidate()
        slide = nil
    }

    override func willMove(toWindow newWindow: UIWindow?) {
        super.willMove(toWindow: newWindow)
        if newWindow == nil { stop() }
    }
}
