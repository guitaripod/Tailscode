#if canImport(UIKit) || canImport(AppKit)
#if canImport(UIKit)
import UIKit
#else
import AppKit
#endif
import CoreText
import MidgarCore
import QuartzCore

/// A sentence that is watched while it is written. Each word comes up out of the page in the
/// colours of the lights over the lake and dries to the page's own ink, so what a model is still
/// saying never looks like what has been counted. Room for the words is kept before the first of
/// them is there, and nothing under them jumps.
///
/// Words that stand are one picture, and only words that arrive are a picture each: a page of a
/// week has hundreds of words that nobody watches being written.
///
/// The layout is Core Text's, once for each word that arrives. All that moves is moved by the
/// system's own compositor: a page full of sentences being written costs the app nothing between
/// two words.
@MainActor
public final class InkView: LakeBaseView {
    public enum Words: Equatable {
        /// Nothing yet, and room for this many lines.
        case awaited(lines: Int)
        case writing(String)
        case settled(String)
        /// Words that will be said better: shown quietly.
        case standIn(String)
    }

    private final class Glyphs {
        let layer = CALayer()
        let colour = CALayer()
        let ink = CALayer()
        var word: InkSetting.Word

        init(_ word: InkSetting.Word) { self.word = word }
    }

    /// The lights' own colours, left to right.
    static let spectrum: [CGColor] = [0x3FD9C4, 0x4A9DFF, 0x8F6BFF, 0xFF5FA8, 0xFF9A55].map {
        CGColor(
            srgbRed: CGFloat(($0 >> 16) & 255) / 255, green: CGFloat(($0 >> 8) & 255) / 255, blue: CGFloat($0 & 255) / 255, alpha: 1)
    }
    /// How far apart two words of one breath arrive, and how far behind the model they may fall.
    private static let step = 0.055
    private static let mostBehind = 0.7
    private static let pad: CGFloat = 10

    private var glyphs: [Glyphs] = []
    /// All the words in one picture, while none of them moves.
    private var still: CALayer?
    private var bones: CALayer?
    private let nib = CAGradientLayer()
    private var setting = InkSetting("", width: 0, style: InkStyle(font: CTFontCreateUIFontForLanguage(.system, 17, nil)!, ink: .init(gray: 0, alpha: 1), dim: .init(gray: 0.5, alpha: 1)))
    private var laidWidth: CGFloat = 0
    private var due = 0.0
    private var reserved: CGFloat = 0
    /// Told when it needs another height.
    public var onHeight: (() -> Void)?
    /// Whether nothing moves, for a person who asked the system for less motion.
    public var isStill = false

    public private(set) var words = Words.awaited(lines: 1)
    public var style: InkStyle {
        didSet {
            guard style != oldValue else { return }
            refit()
            repaint()
        }
    }

    public init(style: InkStyle) {
        self.style = style
        super.init(frame: .zero)
        #if canImport(UIKit)
            isAccessibilityElement = true
            accessibilityTraits = .staticText
            isUserInteractionEnabled = false
        #else
            wantsLayer = true
            layerContentsRedrawPolicy = .never
            setAccessibilityElement(true)
            setAccessibilityRole(.staticText)
        #endif
        nib.type = .radial
        nib.startPoint = CGPoint(x: 0.5, y: 0.5)
        nib.endPoint = CGPoint(x: 1, y: 1)
        nib.bounds = CGRect(x: 0, y: 0, width: 22, height: 22)
        nib.colors = [0.95, 0.35, 0].map { CGColor(srgbRed: 0.62, green: 0.47, blue: 1, alpha: $0) }
        nib.locations = [0, 0.32, 1]
        nib.opacity = 0
        root?.addSublayer(nib)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not available") }

    #if canImport(UIKit)
        private var root: CALayer? { layer }
        private var density: CGFloat { max(window?.screen.scale ?? traitCollection.displayScale, 1) }

        public override func layoutSubviews() {
            super.layoutSubviews()
            if bounds.width != laidWidth { refit() }
        }

        public override func didMoveToWindow() {
            super.didMoveToWindow()
            if window != nil { wake() }
        }
    #else
        private var root: CALayer? { layer }
        private var density: CGFloat { max(window?.backingScaleFactor ?? 2, 1) }
        public override var isFlipped: Bool { true }
        public override func hitTest(_ point: NSPoint) -> NSView? { nil }

        public override func layout() {
            super.layout()
            if bounds.width != laidWidth { refit() }
        }

        public override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            if window != nil { wake() }
        }

        public override func viewDidChangeBackingProperties() {
            super.viewDidChangeBackingProperties()
            repaint()
        }
    #endif

    public override var intrinsicContentSize: CGSize {
        #if canImport(UIKit)
            let free = UIView.noIntrinsicMetric
        #else
            let free = NSView.noIntrinsicMetric
        #endif
        return CGSize(width: free, height: max(setting.height, reserved, lineHeight))
    }

    private var lineHeight: CGFloat {
        ((CTFontGetAscent(style.font) + CTFontGetDescent(style.font) + CTFontGetLeading(style.font)) * style.leading).rounded(.up)
    }

    /// Shows words. The same sentence with more of it goes on where it was; another one takes the
    /// place of what stood there.
    public func show(_ next: Words, animated: Bool = true) {
        guard next != words else { return }
        let was = words
        words = next
        let moves = animated && !isStill && window != nil
        switch next {
        case .awaited(let lines):
            clear(moves)
            reserved = lineHeight * CGFloat(lines)
            setBones(lines)
        case .writing(let text):
            if case .standIn = was { clear(moves) }
            put(InkSetting.whole(text), arrives: moves)
        case .settled(let text):
            if case .standIn(let old) = was, old != text { clear(moves) }
            var arrives = moves
            if case .settled = was { arrives = false }
            reserved = 0
            put(text, arrives: arrives)
        case .standIn(let text):
            clear(moves)
            reserved = 0
            put(text, arrives: false)
        }
        if case .awaited = next {} else { dropBones(moves) }
        moveNib(moves)
        root?.opacity = isStandIn ? 0.55 : 1
        speak()
        measure()
    }

    private var isStandIn: Bool { if case .standIn = words { true } else { false } }

    private var text: String {
        switch words {
        case .awaited: ""
        case .writing(let text): InkSetting.whole(text)
        case .settled(let text), .standIn(let text): text
        }
    }

    private func speak() {
        #if canImport(UIKit)
            accessibilityLabel = text
        #else
            setAccessibilityLabel(text)
            setAccessibilityValue(text)
        #endif
    }

    private func measure() {
        invalidateIntrinsicContentSize()
        onHeight?()
    }

    private func refit() {
        laidWidth = bounds.width
        guard laidWidth >= 8 else { return }
        if case .awaited(let lines) = words {
            reserved = lineHeight * CGFloat(lines)
            setBones(lines)
        }
        put(text, arrives: false)
        moveNib(false)
        measure()
    }

    private func put(_ text: String, arrives: Bool) {
        guard laidWidth >= 8 else { return }
        setting = InkSetting(text, width: laidWidth, style: style)
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        defer { CATransaction.commit() }
        if !arrives, !isWriting { return stand() }
        still?.removeFromSuperlayer()
        still = nil
        let same = zip(glyphs, setting.words).prefix { $0.word.text == $1.text }.count
        for old in glyphs[same...] { leave(old.layer, arrives) }
        glyphs.removeSubrange(same...)
        for index in 0..<same {
            let word = setting.words[index]
            guard glyphs[index].word != word else { continue }
            glyphs[index].word = word
            place(glyphs[index])
        }
        let now = CACurrentMediaTime()
        due = max(due, now)
        let fresh = setting.words.count - same
        let step = min(Self.step, max(Self.mostBehind - (due - now), 0.05) / Double(max(fresh, 1)))
        for word in setting.words[same...] {
            let new = Glyphs(word)
            new.layer.addSublayer(new.ink)
            place(new)
            paint(new, inColour: arrives)
            root?.insertSublayer(new.layer, below: nib)
            glyphs.append(new)
            if arrives {
                arrive(new, at: due)
                due += step
            }
        }
    }

    private var isWriting: Bool { if case .writing = words { true } else { false } }

    /// Lays the words down as one picture.
    private func stand() {
        for glyphs in glyphs { glyphs.layer.removeFromSuperlayer() }
        glyphs = []
        guard !setting.lines.isEmpty else {
            still?.removeFromSuperlayer()
            still = nil
            return
        }
        let layer = still ?? CALayer()
        layer.frame = CGRect(x: 0, y: 0, width: laidWidth, height: setting.height).insetBy(dx: -Self.pad, dy: -Self.pad)
        layer.contentsScale = density
        layer.contents = canvas(layer.bounds.size) { context, tall in
            for line in setting.lines {
                context.textPosition = CGPoint(x: Self.pad + line.origin.x, y: tall - Self.pad - line.origin.y)
                CTLineDraw(line.line, context)
            }
        }
        guard still == nil else { return }
        root?.insertSublayer(layer, below: nib)
        still = layer
    }

    /// A picture of this size, drawn from the bottom left as Core Text wants it.
    private func canvas(_ size: CGSize, _ draw: (_ context: CGContext, _ tall: CGFloat) -> Void) -> CGImage? {
        let scale = density
        guard let context = CGContext(
            data: nil, width: max(Int((size.width * scale).rounded(.up)), 1), height: max(Int((size.height * scale).rounded(.up)), 1),
            bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        else { return nil }
        context.scaleBy(x: scale, y: scale)
        draw(context, size.height)
        return context.makeImage()
    }

    private func place(_ glyphs: Glyphs) {
        let box = glyphs.word.box.insetBy(dx: -Self.pad, dy: -Self.pad)
        glyphs.layer.frame = box
        glyphs.ink.frame = CGRect(origin: .zero, size: box.size)
        glyphs.colour.frame = glyphs.ink.frame
    }

    private func paint(_ glyphs: Glyphs, inColour: Bool) {
        glyphs.ink.contents = picture(glyphs.word, colours: nil)
        glyphs.ink.contentsScale = density
        guard inColour else { return }
        glyphs.colour.contents = picture(glyphs.word, colours: Self.spectrum)
        glyphs.colour.contentsScale = density
        glyphs.colour.shadowColor = Self.spectrum[spot(glyphs.word)]
        glyphs.colour.shadowRadius = 7
        glyphs.colour.shadowOpacity = 0.75
        glyphs.colour.shadowOffset = .zero
        glyphs.colour.opacity = 0
        glyphs.layer.addSublayer(glyphs.colour)
    }

    private func spot(_ word: InkSetting.Word) -> Int {
        let count = Self.spectrum.count
        return min(max(Int(word.box.midX / max(laidWidth, 1) * CGFloat(count)), 0), count - 1)
    }

    private func repaint() {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        for glyphs in glyphs {
            glyphs.ink.contents = picture(glyphs.word, colours: nil)
            glyphs.ink.contentsScale = density
        }
        if still != nil {
            setting = InkSetting(text, width: laidWidth, style: style)
            stand()
        }
        bones?.sublayers?.forEach { $0.backgroundColor = style.dim }
        CATransaction.commit()
    }

    /// One word drawn once, in the page's ink or across the colours of the lights.
    private func picture(_ word: InkSetting.Word, colours: [CGColor]?) -> CGImage? {
        let size = CGSize(width: word.box.width + Self.pad * 2, height: word.box.height + Self.pad * 2)
        let line = CTLineCreateWithAttributedString(
            NSAttributedString(string: word.text, attributes: style.attributes(style.ink)))
        return canvas(size) { context, tall in
            context.textPosition = CGPoint(x: Self.pad, y: tall - Self.pad - word.baseline)
            guard let colours else { return CTLineDraw(line, context) }
            context.setTextDrawingMode(.clip)
            CTLineDraw(line, context)
            guard let gradient = CGGradient(colorsSpace: nil, colors: colours as CFArray, locations: nil) else { return }
            context.drawLinearGradient(
                gradient, start: CGPoint(x: Self.pad - word.box.minX, y: 0),
                end: CGPoint(x: Self.pad - word.box.minX + max(laidWidth, 1), y: 0),
                options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
        }
    }

    private func arrive(_ glyphs: Glyphs, at time: Double) {
        let begin = glyphs.layer.convertTime(time, from: nil)
        let rate = MidgarFrameRate.motion.range(on: self)
        func move(_ key: String, _ values: [Any], _ times: [NSNumber], _ long: Double, on layer: CALayer) {
            let animation = CAKeyframeAnimation(keyPath: key)
            animation.values = values
            animation.keyTimes = times
            animation.duration = long
            animation.beginTime = begin
            animation.fillMode = .backwards
            animation.timingFunction = CAMediaTimingFunction(name: .easeOut)
            animation.preferredFrameRateRange = rate
            layer.add(animation, forKey: key)
        }
        move("opacity", [0, 1], [0, 1], 0.28, on: glyphs.layer)
        move("transform.translation.y", [7, 0], [0, 1], 0.46, on: glyphs.layer)
        move("opacity", [0, 0, 1], [0, 0.34, 1], 1.15, on: glyphs.ink)
        move("opacity", [1, 1, 0], [0, 0.36, 1], 1.25, on: glyphs.colour)
    }

    private func leave(_ layer: CALayer, _ moves: Bool) {
        guard moves else { return layer.removeFromSuperlayer() }
        let fade = CABasicAnimation(keyPath: "opacity")
        fade.fromValue = layer.presentation()?.opacity ?? layer.opacity
        fade.toValue = 0
        fade.duration = 0.22
        fade.preferredFrameRateRange = MidgarFrameRate.motion.range(on: self)
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        CATransaction.setCompletionBlock { [layer] in layer.removeFromSuperlayer() }
        layer.opacity = 0
        layer.add(fade, forKey: "leave")
        CATransaction.commit()
    }

    private func clear(_ moves: Bool) {
        for glyphs in glyphs { leave(glyphs.layer, moves) }
        glyphs = []
        if let still { leave(still, moves) }
        still = nil
        due = 0
        setting = InkSetting("", width: laidWidth, style: style)
    }
}

extension InkView {
    /// Lines where the words will stand, with light passing over them.
    private func setBones(_ lines: Int) {
        guard laidWidth >= 8 else { return }
        bones?.removeFromSuperlayer()
        let holder = CALayer()
        holder.frame = CGRect(x: 0, y: 0, width: laidWidth, height: lineHeight * CGFloat(lines))
        let thick = max(CTFontGetXHeight(style.font) * 0.82, 6)
        for index in 0..<lines {
            let bone = CALayer()
            let share: CGFloat = index == lines - 1 ? (lines == 1 ? 0.72 : 0.54) : index.isMultiple(of: 2) ? 0.97 : 0.90
            bone.frame = CGRect(
                x: 0, y: lineHeight * (CGFloat(index) + 0.5) - thick / 2, width: laidWidth * share, height: thick)
            bone.cornerRadius = thick / 2
            bone.backgroundColor = style.dim
            holder.addSublayer(bone)
        }
        let light = CAGradientLayer()
        light.frame = holder.bounds
        light.startPoint = CGPoint(x: 0, y: 0.5)
        light.endPoint = CGPoint(x: 1, y: 0.5)
        let low = CGColor(gray: 0, alpha: 0.30), high = CGColor(gray: 0, alpha: 0.85)
        light.colors = [low, high, low]
        light.locations = [0.3, 0.5, 0.7]
        holder.mask = light
        root?.insertSublayer(holder, at: 0)
        bones = holder
        shimmer()
    }

    private func shimmer() {
        guard !isStill, let light = bones?.mask as? CAGradientLayer, window != nil else { return }
        let pass = CABasicAnimation(keyPath: "locations")
        pass.fromValue = [-0.4, -0.2, 0.0]
        pass.toValue = [1.0, 1.2, 1.4]
        pass.duration = 1.7
        pass.repeatCount = .infinity
        pass.preferredFrameRateRange = MidgarFrameRate.drift.range(on: self)
        light.add(pass, forKey: "pass")
    }

    private func dropBones(_ moves: Bool) {
        guard let bones else { return }
        self.bones = nil
        leave(bones, moves)
    }

    /// The point the next word will come from, lit while there is one.
    private func moveNib(_ moves: Bool) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        defer { CATransaction.commit() }
        guard isWriting, !isStill, let last = setting.words.last else {
            nib.removeAllAnimations()
            nib.opacity = 0
            return
        }
        let place = CGPoint(x: min(last.box.maxX + 9, laidWidth), y: last.box.minY + last.baseline - CTFontGetXHeight(style.font) / 2)
        if moves, nib.opacity > 0 {
            let slide = CABasicAnimation(keyPath: "position")
            slide.fromValue = nib.presentation()?.position ?? nib.position
            slide.toValue = place
            slide.duration = 0.24
            slide.timingFunction = CAMediaTimingFunction(name: .easeOut)
            slide.preferredFrameRateRange = MidgarFrameRate.motion.range(on: self)
            nib.add(slide, forKey: "position")
        }
        nib.position = place
        nib.opacity = 1
        breathe()
    }

    private func breathe() {
        guard nib.opacity > 0, nib.animation(forKey: "breath") == nil, window != nil else { return }
        let breath = CABasicAnimation(keyPath: "transform.scale")
        breath.fromValue = 0.72
        breath.toValue = 1.12
        breath.duration = 0.62
        breath.autoreverses = true
        breath.repeatCount = .infinity
        breath.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
        breath.preferredFrameRateRange = MidgarFrameRate.ambient.range(on: self)
        nib.add(breath, forKey: "breath")
    }

    /// The system drops what runs forever while a view is out of its window or the app is behind.
    public func wake() {
        shimmer()
        breathe()
    }
}
#endif
