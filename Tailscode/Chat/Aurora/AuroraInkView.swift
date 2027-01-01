import Metal
import MidgarCore
import QuartzCore
import TailscodeCore
import UIKit

/// What one frame of the wave is: the pacer's own numbers and the theme's own inks.
@MainActor
struct AuroraFrame {
    let progress: Double
    let phase: Double
    let rate: Double
    let edge: UIColor
    let spark: UIColor
    /// How much of the effect is still about text *arriving*. See `AuroraArrival`.
    let arrival: Double
}

/// A text view's words, drawn by the GPU instead of by the text view.
///
/// The text view keeps everything that is not paint: it lays the words out, measures them, holds
/// the selection, opens the links and reads to VoiceOver, exactly as it does for the classic
/// renderer. Only its glyphs, its background fills and its underlines are taken from it: its layout
/// manager hands them here instead of painting them (`ColourLayoutManager.drawsGlyphs`), and this
/// view draws them from the shared glyph atlas on stacked Metal tiles behind the selection.
///
/// Settled text is drawn once, when it changes, and a tile is only drawn while it is within a
/// screen of being seen, so a long answer holds memory for what is near the reader and nothing
/// else. While an answer is being written, a frame redraws only the tile under the leading edge,
/// and it is a buffer of numbers and one draw: the reveal, the heat, the band, the landing and the
/// pen all move in the shaders, so a frame costs the same at the first word and the thousandth.
@MainActor
final class AuroraInkView: UIView {
    private final class Tile {
        var layer: CAMetalLayer?
        var top = 0
        var height = 0
        var drawn = false
        /// Drawn on the presenter's thread since the wave first ran over it.
        var handedOff = false
        /// Holds a drawable presented with the transaction being built.
        var awaitingCommit = false
    }

    private struct KeptInks {
        let edge: UIColor
        let spark: UIColor
        let traits: UITraitCollection
        let channels: (edge: SIMD4<Float>, spark: SIMD4<Float>)
    }

    /// The tallest tile, in pixels: small enough that the tile under the pen is a few megabytes,
    /// large enough that an ordinary answer is one or two of them.
    private static let tilePixels = 1024

    static var isAvailable: Bool { AuroraEngine.shared != nil && AuroraAtlas.shared != nil }

    private unowned let textView: UITextView
    private let engine: AuroraEngine
    private let atlas: AuroraAtlas
    private var scene = AuroraScene()
    private var tiles: [Tile] = []
    private var instanceBuffer: MTLBuffer?
    private var fillBuffer: MTLBuffer?
    private var fillsStale = true
    private var dirtyFrom: Int?
    private var capturedWidth: CGFloat = -1
    private var capturedScale: CGFloat = 0
    private var widthPixels = 0
    private var frameNow: AuroraFrame?
    private var bandTiles: Set<Int> = []
    private var keptInks: KeptInks?
    private var scrolling: NSKeyValueObservation?
    private var commitWatch: UIUpdateLink?
    private var repaintsOnReturn = false
    private var saidRefusal = false
    private(set) var isEngaged = false
    /// Set for a prompt, which is drawn once: an empty prompt bubble after a return to the app was
    /// seen on an iPhone Air with no refusal and no missing drawable in the log, and could not be
    /// made again, so every choice about a prompt's tiles is written down for the next one.
    var traces = false

    init?(textView: UITextView) {
        guard let engine = AuroraEngine.shared, let atlas = AuroraAtlas.shared else { return nil }
        self.textView = textView
        self.engine = engine
        self.atlas = atlas
        super.init(frame: textView.bounds)
        isUserInteractionEnabled = false
        backgroundColor = .clear
        isOpaque = false
        autoresizingMask = [.flexibleWidth, .flexibleHeight]
        registerForTraitChanges([
            UITraitUserInterfaceStyle.self, UITraitDisplayScale.self, ThemeIdentityTrait.self,
            UITraitAccessibilityContrast.self,
        ]) { (view: AuroraInkView, _) in
            view.restart()
        }
        let center = NotificationCenter.default
        center.addObserver(
            self, selector: #selector(wentAway), name: UIApplication.didEnterBackgroundNotification, object: nil)
        for name in [UIApplication.willEnterForegroundNotification, UIApplication.didBecomeActiveNotification] {
            center.addObserver(self, selector: #selector(cameBack), name: name, object: nil)
        }
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    private var manager: ColourLayoutManager? { textView.layoutManager as? ColourLayoutManager }

    /// Takes the words over from the text view. Its own paint of them is dropped in the same
    /// transaction this view's first tiles are presented in, so neither hand is ever missing.
    func engage() {
        guard !isEngaged, let manager else { return }
        isEngaged = true
        isHidden = false
        if superview !== textView {
            frame = textView.bounds
            textView.insertSubview(self, at: 0)
        } else {
            textView.sendSubviewToBack(self)
        }
        manager.drawsGlyphs = false
        manager.onEdit = { [weak self] from in
            MainActor.assumeIsolated { self?.edited(from: from) }
        }
        manager.invalidateDisplay(forCharacterRange: NSRange(location: 0, length: manager.textStorage?.length ?? 0))
        restart()
    }

    /// Hands the words back to the text view.
    func disengage() {
        guard isEngaged else { return }
        isEngaged = false
        if let manager {
            manager.drawsGlyphs = true
            manager.onEdit = nil
            manager.invalidateDisplay(forCharacterRange: NSRange(location: 0, length: manager.textStorage?.length ?? 0))
        }
        frameNow = nil
        bandTiles = []
        scene.clear()
        dropTiles()
        isHidden = true
    }

    /// Runs `body` while every text view under `view` paints its own words. `CALayer.render(in:)`
    /// reads each layer's own contents and never what a Metal layer presented, so a chat
    /// photographed that way under Metal Chat had empty bubbles and blank answers.
    static func lendingWords<Result>(under view: UIView, _ body: () -> Result) -> Result {
        let lent = engaged(under: view)
        for ink in lent { ink.lend(true) }
        defer { for ink in lent { ink.lend(false) } }
        return body()
    }

    private static func engaged(under view: UIView) -> [AuroraInkView] {
        if let ink = view as? AuroraInkView { return ink.isEngaged ? [ink] : [] }
        return view.subviews.flatMap { engaged(under: $0) }
    }

    /// Has the text view draw its words into its own layers now, or stop drawing them at the next
    /// display. The tiles are left as they are, so nothing on screen changes in between.
    private func lend(_ words: Bool) {
        guard let manager else { return }
        manager.drawsGlyphs = words
        manager.invalidateDisplay(forCharacterRange: NSRange(location: 0, length: manager.textStorage?.length ?? 0))
        if words { Self.display(textView) }
    }

    private static func display(_ view: UIView) {
        view.layer.displayIfNeeded()
        for child in view.subviews where !(child is AuroraInkView) { display(child) }
    }

    /// Lets go of every tile's memory, for a row nobody can see; the next layout draws them again.
    func releaseTiles() {
        trace("let go of its tiles")
        dropTiles()
    }

    /// Links take their colour from the text view rather than from the words, so a new link style
    /// is a recolour of every glyph.
    func linksRestyled() {
        restart()
    }

    /// Lets the wave go without drawing now: the tiles it was lighting are drawn settled at the
    /// next layout, with whatever words the row holds by then.
    func rest() {
        guard frameNow != nil || !bandTiles.isEmpty else { return }
        for index in bandTiles where index < tiles.count { tiles[index].drawn = false }
        frameNow = nil
        bandTiles = []
        setNeedsLayout()
    }

    /// One frame of the wave, or nil when the row has settled: the newest words are read out of
    /// the layout if an arrival changed them, and the tiles under the leading edge, now and on the
    /// frame before, are drawn again.
    func wave(_ frame: AuroraFrame?) {
        guard isEngaged else { return }
        let settling = frameNow != nil && frame == nil
        frameNow = frame
        guard window != nil, bounds.width > 0 else { return }
        if dirtyFrom != nil || capturedWidth != bounds.width {
            refresh()
            layoutTiles()
        }
        let now = frame.map(band(of:)) ?? []
        let wanted = now.union(bandTiles).union(tiles.indices.filter { !tiles[$0].drawn })
        bandTiles = now
        draw(Array(wanted).sorted(), synced: frame == nil || settling)
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        guard isEngaged else { return }
        refresh()
        layoutTiles()
        draw(tiles.indices.filter { !tiles[$0].drawn }, synced: true)
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        scrolling = nil
        guard window != nil else {
            dropTiles()
            return
        }
        var ancestor = textView.superview
        while let view = ancestor, !(view is UIScrollView) || view is UITextView {
            ancestor = view.superview
        }
        if let scroll = ancestor as? UIScrollView {
            scrolling = scroll.observe(\.contentOffset, options: []) { [weak self] _, _ in
                MainActor.assumeIsolated { self?.scrolled() }
            }
        }
        setNeedsLayout()
    }

    /// Whether the GPU would refuse a frame. An app in the background may not hand it work: a frame
    /// committed then is never drawn, and the drawable it presents holds whatever that drawable last
    /// held, nothing at all for a tile drawn once or twice, such as a prompt's. A row rebuilt while
    /// the app is away (a silent push, a stream catching up, the snapshot iOS takes in the other
    /// appearance) was counted as drawn and kept showing nothing until its words changed.
    private static var isAway: Bool { UIApplication.shared.applicationState == .background }

    @objc private func wentAway() {
        trace("away with \(tiles.count) tiles")
        repaintsOnReturn = true
    }

    /// Draws every tile again on return, which also covers a frame the presenter's thread still
    /// held when the app left. Both foreground notices call it; the first one after which the GPU
    /// takes work again does the drawing.
    @objc private func cameBack() {
        guard repaintsOnReturn, !Self.isAway else { return }
        trace("back, drawing every tile again")
        repaintsOnReturn = false
        for tile in tiles { tile.drawn = false }
        setNeedsLayout()
    }

    private func edited(from character: Int) {
        guard isEngaged else { return }
        dirtyFrom = min(dirtyFrom ?? character, character)
        setNeedsLayout()
    }

    /// Everything read again: a new width, scale, appearance or theme moves or recolours every glyph.
    private func restart() {
        guard isEngaged else { return }
        scene.clear()
        fillsStale = true
        dirtyFrom = 0
        for tile in tiles { tile.drawn = false }
        setNeedsLayout()
    }

    private var scale: CGFloat {
        let screen = traitCollection.displayScale
        return screen > 0 ? screen : 2
    }

    /// Whether the glyphs read last are the ones the text view would show now.
    private var holdsCurrentWords: Bool {
        dirtyFrom == nil && bounds.width == capturedWidth && scale == capturedScale
    }

    private func refresh() {
        let scale = self.scale
        if bounds.width != capturedWidth || scale != capturedScale {
            capturedWidth = bounds.width
            capturedScale = scale
            scene.clear()
            fillsStale = true
            dirtyFrom = 0
            for tile in tiles { tile.drawn = false }
        }
        guard let dirty = dirtyFrom else { return }
        dirtyFrom = nil
        let from = fitWords() ? 0 : dirty
        let firstTop = scene.extent(from: from, to: from)?.lowerBound ?? 0
        if let refusal = scene.capture(textView, from: from, scale: scale, atlas: atlas) {
            refuse(refusal)
            return
        }
        trace(
            "read \(scene.instances.count) glyphs from \(from), \(Int(inkedWidth)) pt across, "
                + "at \(Int(bounds.width))x\(Int(bounds.height)) pt")
        let changed = min(firstTop, scene.extent(from: from, to: from)?.lowerBound ?? 0) - 2
        for tile in tiles where Float(tile.top + tile.height) > changed { tile.drawn = false }
        fillsStale = true
    }

    /// Lays the words out at the row's own width before they are read. A text view made narrower
    /// inside an animation keeps its container at the old width until the animation ends, and tells
    /// nobody when it lets go: a prompt read while the phone was turning back upright was laid out
    /// for the wider row, and stayed cut off at the bubble's edge for good. Says whether it moved
    /// them, because then every word has to be read again.
    private func fitWords() -> Bool {
        let container = textView.textContainer
        guard container.widthTracksTextView else { return false }
        let inset = textView.textContainerInset
        let width = textView.bounds.width - inset.left - inset.right
        guard width > 0, container.size.width != width else { return false }
        container.size.width = width
        return true
    }

    /// Where the rightmost glyph read last ends, in points. Past the row's own width, the words were
    /// laid out for a wider one.
    var inkedWidth: CGFloat {
        CGFloat(scene.instances.reduce(0) { max($0, $1.origin.x + $1.size.x) }) / scale
    }

    /// Text the GPU cannot draw faithfully goes back to the text view whole, said once a view so a
    /// row that stays with the text system can be traced to why.
    private func refuse(_ refusal: AuroraScene.Refusal) {
        if !saidRefusal {
            saidRefusal = true
            MidgarLog.info("aurora: \(refusal.rawValue) keeps a row with the text view", category: .ui)
        }
        disengage()
    }

    private func layoutTiles() {
        let scale = self.scale
        let width = Int((bounds.width * scale).rounded(.up))
        let height = Int((bounds.height * scale).rounded(.up))
        let count = width > 0 && height > 0 ? (height + Self.tilePixels - 1) / Self.tilePixels : 0
        let resized = width != widthPixels
        if resized {
            widthPixels = width
            for tile in tiles { tile.drawn = false }
        }
        while tiles.count > count {
            drop(tiles.removeLast())
        }
        while tiles.count < count { tiles.append(Tile()) }
        for (index, tile) in tiles.enumerated() {
            let top = index * Self.tilePixels
            let tall = min(Self.tilePixels, height - top)
            if resized || tile.top != top || tile.height != tall {
                tile.top = top
                tile.height = tall
                tile.drawn = false
                if let layer = tile.layer { place(layer, tile: tile) }
            }
        }
        let near = nearRows()
        for tile in tiles where tile.layer != nil {
            let far = near.map { CGFloat(tile.top + tile.height) / scale < $0.lowerBound - $0.span
                || CGFloat(tile.top) / scale > $0.upperBound + $0.span } ?? true
            if far { drop(tile) }
        }
    }

    /// The rows of this view, in points, within a screen of what the window shows.
    private func nearRows() -> (lowerBound: CGFloat, upperBound: CGFloat, span: CGFloat)? {
        guard let window, !isHidden else { return nil }
        let shown = convert(window.bounds, from: window)
        let span = window.bounds.height
        return (shown.minY - span, shown.maxY + span, span)
    }

    private func isNear(_ tile: Tile) -> Bool {
        guard let near = nearRows() else { return false }
        let top = CGFloat(tile.top) / scale
        let bottom = CGFloat(tile.top + tile.height) / scale
        return bottom >= near.lowerBound && top <= near.upperBound
    }

    /// A list scrolls in the same turn it gives a row new words, before it lays the row out for
    /// them, and a tile drawn then shows the old words or none at all. Such a row waits for its
    /// layout, which reads the words and draws them.
    private func scrolled() {
        guard isEngaged, !tiles.isEmpty else { return }
        guard holdsCurrentWords else {
            setNeedsLayout()
            return
        }
        layoutTiles()
        let pending = tiles.indices.filter { !tiles[$0].drawn && isNear(tiles[$0]) }
        if !pending.isEmpty { draw(pending, synced: true) }
    }

    private func dropTiles() {
        for tile in tiles { drop(tile) }
    }

    private func drop(_ tile: Tile) {
        tile.layer?.removeFromSuperlayer()
        tile.layer = nil
        tile.drawn = false
        tile.handedOff = false
        tile.awaitingCommit = false
    }

    private func place(_ layer: CAMetalLayer, tile: Tile) {
        let scale = self.scale
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        layer.contentsScale = scale
        layer.frame = CGRect(
            x: 0, y: CGFloat(tile.top) / scale, width: CGFloat(widthPixels) / scale,
            height: CGFloat(tile.height) / scale)
        layer.drawableSize = CGSize(width: widthPixels, height: tile.height)
        CATransaction.commit()
    }

    /// A tile's layer. It shows its picture pinned to its top, a pixel for a pixel, and never scales
    /// it: a row that gains a line grows its last tile in the transaction the line arrives in, and
    /// the picture drawn at the new size can be a frame behind it on the presenter's thread. Scaled
    /// to fit, the old picture was stretched down the new height for that frame, so every paragraph
    /// above the pen sagged and snapped back each time the answer wrapped. Core Animation's bottom
    /// is the least y, which on iOS is the top of the screen.
    private func layer(for tile: Tile) -> CAMetalLayer {
        if let layer = tile.layer { return layer }
        let made = CAMetalLayer()
        made.device = engine.device
        made.pixelFormat = .bgra8Unorm
        made.isOpaque = false
        made.framebufferOnly = true
        made.maximumDrawableCount = 3
        made.allowsNextDrawableTimeout = true
        made.presentsWithTransaction = true
        made.contentsGravity = .bottomLeft
        made.masksToBounds = true
        made.isHidden = true
        made.actions = ["position": NSNull(), "bounds": NSNull(), "contents": NSNull(), "hidden": NSNull()]
        tile.layer = made
        place(made, tile: tile)
        layer.addSublayer(made)
        return made
    }

    /// The tiles the leading edge touches: the characters still heating, landing or about to
    /// appear, with room for the lift, the trail of light and the pen.
    private func band(of frame: AuroraFrame) -> Set<Int> {
        let progress = Int(frame.progress.rounded(.down))
        guard let extent = scene.extent(from: progress - StreamCascade.span - 2, to: progress + 2) else {
            return []
        }
        let reach = scene.tallest
        let top = Int(extent.lowerBound - reach)
        let bottom = Int(extent.upperBound + reach)
        return Set(tiles.indices.filter { tiles[$0].top + tiles[$0].height >= top && tiles[$0].top <= bottom })
    }

    /// Puts the words where the GPU reads them. A buffer handed to a frame is never written again,
    /// so new words are a new buffer and words that did not change keep theirs.
    private func upload() {
        if scene.dirtyInstance < scene.instances.count {
            instanceBuffer = Self.buffer(scene.instances, device: engine.device)
        }
        scene.uploaded()
        guard fillsStale else { return }
        fillsStale = false
        fillBuffer = Self.buffer(scene.fills, device: engine.device)
    }

    private static func buffer(_ items: [AuroraInstance], device: MTLDevice) -> MTLBuffer? {
        guard !items.isEmpty else { return nil }
        return items.withUnsafeBytes { bytes in
            bytes.baseAddress.flatMap { device.makeBuffer(bytes: $0, length: bytes.count, options: .storageModeShared) }
        }
    }

    /// Draws tiles. A tile's first picture, and a change of words or of size while no wave runs
    /// over it, is presented in the transaction that made the change, so the glyphs and the layout
    /// they belong to arrive together. A tile the wave has run over is drawn on the presenter's
    /// thread from then on, so the main thread never waits for one of its drawables.
    private func draw(_ indices: [Int], synced: Bool) {
        guard isEngaged, !indices.isEmpty, widthPixels > 0 else { return }
        guard !Self.isAway else {
            trace("held tiles \(indices) while away")
            repaintsOnReturn = true
            return
        }
        if scene.generation != atlas.generation {
            guard scene.resolveAll(atlas) else {
                refuse(.atlasFull)
                return
            }
            for tile in tiles { tile.drawn = false }
        }
        let chosen = indices.filter { $0 < tiles.count && isNear(tiles[$0]) }
        if chosen.count < indices.count {
            trace("left tiles \(indices.filter { !chosen.contains($0) }) of \(tiles.count) out of reach at \(placeTraced)")
        }
        guard !chosen.isEmpty else { return }
        upload()
        let base = uniforms()
        var now: [AuroraPresenter.Job] = []
        var later: [AuroraPresenter.Job] = []
        for index in chosen {
            let tile = tiles[index]
            let fresh = tile.layer == nil
            let layer = layer(for: tile)
            let inTransaction = !tile.handedOff && (synced || fresh)
            if inTransaction, tile.awaitingCommit {
                afterCommit()
                continue
            }
            if inTransaction { tile.awaitingCommit = true }
            if !inTransaction, !tile.handedOff {
                tile.handedOff = true
                layer.presentsWithTransaction = false
            }
            var uniforms = base
            uniforms.tileOrigin = SIMD2(0, Float(tile.top))
            uniforms.tileSize = SIMD2(Float(widthPixels), Float(tile.height))
            let job = AuroraPresenter.Job(
                layer: layer, uniforms: uniforms, mono: atlas.mono, colour: atlas.colour, fills: fillBuffer,
                fillCount: fillBuffer == nil ? 0 : scene.fills.count, glyphs: instanceBuffer,
                range: scene.instances(from: Float(tile.top), to: Float(tile.top + tile.height)))
            if inTransaction { now.append(job) } else { later.append(job) }
            tile.drawn = true
        }
        let missed = engine.presenter.drawNow(now)
        engine.presenter.submit(later)
        trace(
            "drew tiles \(chosen): \(now.count) with the transaction, \(later.count) on the presenter, "
                + "\(missed.count) without a drawable, \(now.reduce(0) { $0 + $1.range.count }) glyphs at \(placeTraced)")
        if !now.isEmpty { afterCommit() }
        for index in chosen {
            guard let layer = tiles[index].layer else { continue }
            if missed.contains(ObjectIdentifier(layer)) {
                tiles[index].drawn = false
                continue
            }
            guard layer.isHidden else { continue }
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            layer.isHidden = false
            CATransaction.commit()
        }
    }

    private func trace(_ words: @autoclosure () -> String) {
        guard traces else { return }
        let id = String(UInt(bitPattern: ObjectIdentifier(self).hashValue) & 0xffff, radix: 16)
        MidgarLog.info("aurora prompt \(id): \(words())", category: .ui)
    }

    /// Where the words stand in the window, in points, and whether the app is in front.
    private var placeTraced: String {
        guard let window else { return "no window" }
        let shown = convert(bounds, to: window).integral
        return "\(Int(shown.minX)),\(Int(shown.minY)) \(Int(shown.width))x\(Int(shown.height)) in \(Int(window.bounds.height)), "
            + "app \(UIApplication.shared.applicationState.rawValue)"
    }

    /// Draws again, once the transaction being built has been committed, whatever was asked for
    /// twice in it. A tile gets one drawable per transaction: a layer has three, and a fourth asked
    /// for before the transaction holding the others is committed waits on the main thread for a
    /// commit that cannot come until it stops waiting, so a list reconfiguring one row several
    /// times in a turn held the screen for a second a tile.
    ///
    /// UIKit says when that is. The commit comes with the display's next update, which can be well
    /// after the run loop's next turn, and a tile drawn again before it presented its second picture
    /// from inside the commit still holding the first, where it was never shown: a prompt sent into
    /// a row the list was reusing stayed an empty bubble. The link asks for updates until the first
    /// one, because a transaction flushed by hand leaves no other to wait for.
    private func afterCommit() {
        let watch = commitWatch ?? makeCommitWatch()
        commitWatch = watch
        if !watch.isEnabled { watch.isEnabled = true }
    }

    private func makeCommitWatch() -> UIUpdateLink {
        let watch = UIUpdateLink(view: self)
        watch.addAction(to: .afterCATransactionCommit) { [weak self] link, _ in
            link.isEnabled = false
            self?.committed()
        }
        watch.requiresContinuousUpdates = true
        return watch
    }

    private func committed() {
        for tile in tiles { tile.awaitingCommit = false }
        if tiles.contains(where: { !$0.drawn }) { setNeedsLayout() }
    }

    private func uniforms() -> AuroraInkUniforms {
        guard let frame = frameNow else {
            return AuroraInkUniforms(
                edge: .zero, spark: .zero, pen: .zero, tileOrigin: .zero, tileSize: SIMD2(1, 1),
                monoSize: SIMD2(Float(atlas.mono.width), Float(atlas.mono.height)),
                colourSize: SIMD2(Float(atlas.colour.width), Float(atlas.colour.height)),
                progress: 1e9, span: Float(StreamCascade.span), phase: 0,
                entry: Float(StreamCascade.entry), entryFloor: Float(StreamCascade.entryFloor),
                shimmerWidth: Float(StreamCascade.shimmerWidth),
                shimmerReach: Float(StreamCascade.shimmerReach),
                shimmerPeak: Float(StreamCascade.shimmerPeak), landing: Float(AuroraField.landing),
                rise: 0, softness: 0, trailLength: 0, trailPeak: 0, nibGlow: 0, motion: 0, arrival: 0)
        }
        let inks = inks(for: frame)
        var pen = SIMD4<Float>(0, 0, 0, 0)
        if let point = scene.pen(at: AuroraField.nibPosition(progress: frame.progress)) {
            pen = SIMD4(point.x, point.top, point.height, Float(AuroraField.nibStrength(rate: frame.rate)))
        }
        return AuroraInkUniforms(
            edge: inks.edge, spark: inks.spark, pen: pen, tileOrigin: .zero, tileSize: SIMD2(1, 1),
            monoSize: SIMD2(Float(atlas.mono.width), Float(atlas.mono.height)),
            colourSize: SIMD2(Float(atlas.colour.width), Float(atlas.colour.height)),
            progress: Float(frame.progress), span: Float(StreamCascade.span),
            phase: Float(frame.phase), entry: Float(StreamCascade.entry),
            entryFloor: Float(StreamCascade.entryFloor),
            shimmerWidth: Float(StreamCascade.shimmerWidth),
            shimmerReach: Float(StreamCascade.shimmerReach),
            shimmerPeak: Float(StreamCascade.shimmerPeak), landing: Float(AuroraField.landing),
            rise: Float(AuroraField.riseHeight), softness: Float(AuroraField.softness),
            trailLength: Float(AuroraField.trailLength), trailPeak: Float(AuroraField.trailPeak),
            nibGlow: Float(AuroraField.nibGlow), motion: 1,
            arrival: Float(min(max(frame.arrival, 0), 1)))
    }

    /// The wave's two inks as the shader reads them, resolved once per change of colour or traits.
    private func inks(for frame: AuroraFrame) -> (edge: SIMD4<Float>, spark: SIMD4<Float>) {
        let traits = traitCollection
        if let kept = keptInks, kept.edge == frame.edge, kept.spark == frame.spark, kept.traits == traits {
            return kept.channels
        }
        func channels(_ colour: UIColor) -> SIMD4<Float> {
            let packed = AuroraCapture.pack(colour, traits: traits)
            return SIMD4(
                Float(packed & 0xff) / 255, Float(packed >> 8 & 0xff) / 255,
                Float(packed >> 16 & 0xff) / 255, 1)
        }
        let made = (channels(frame.edge), channels(frame.spark))
        keptInks = KeptInks(edge: frame.edge, spark: frame.spark, traits: traits, channels: made)
        return made
    }
}

/// The uniforms as the shaders read them. The layout matches `AuroraInkUniforms` in MSL.
struct AuroraInkUniforms {
    var edge: SIMD4<Float>
    var spark: SIMD4<Float>
    var pen: SIMD4<Float>
    var tileOrigin: SIMD2<Float>
    var tileSize: SIMD2<Float>
    var monoSize: SIMD2<Float>
    var colourSize: SIMD2<Float>
    var progress: Float
    var span: Float
    var phase: Float
    var entry: Float
    var entryFloor: Float
    var shimmerWidth: Float
    var shimmerReach: Float
    var shimmerPeak: Float
    var landing: Float
    var rise: Float
    var softness: Float
    var trailLength: Float
    var trailPeak: Float
    var nibGlow: Float
    var motion: Float
    var arrival: Float
}
