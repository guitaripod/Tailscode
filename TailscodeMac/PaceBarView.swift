import AppKit
import TailscodeCore

/// One tank in the range's grammar: a fill for what has been used, a hatched tail for where it
/// lands at the pace so far, and a tick for where an even burn would be by now. Every number is
/// `PaceRow`'s; this decides only how a stroke is painted.
///
/// The fill walks ``UsageSpectrum`` from the empty end to its head, and the tail carries the walk
/// on to where it lands. ``UsageBarStyle`` dresses the state: a halo behind the head that grows as
/// the window tightens, the head's colour washed into the empty track, a light along the top, and
/// a wall that breathes. A glance draws the tail only when it is news, and an opened surface
/// always draws it. The bar is exactly as tall as the plain bar it replaces: the tick's overhang
/// and the halo are sublayers that spill past the bounds rather than height the row has to make
/// room for.
@MainActor
final class PaceBarView: NSView {
    enum Surface {
        case glance
        case opened
    }

    private struct Reading {
        var fill: Double
        var tick: Double?
        var tickApproximate: Bool
        var tailEnd: Double?
        var fillTone: ContextFill.Tone
        var tailTone: ContextFill.Tone
        var ink: NSColor?
    }

    private let barHeight: CGFloat
    private let fixedWidth: CGFloat?
    private let trackInk: () -> NSColor
    private let surround: () -> NSColor
    private var reading: Reading
    private var showsTail: Bool

    private let haloLayer = CALayer()
    private let trackLayer = CALayer()
    private let washLayer = CALayer()
    private let hatchClip = CALayer()
    private let hatchInk = CAGradientLayer()
    private let hatchStencil = CAShapeLayer()
    private let fillLayer = CAGradientLayer()
    private let glossLayer = CAGradientLayer()
    private let tickHalo = CALayer()
    private let tickInk = CALayer()
    private var spectrum = UsageSpectrum(canvas: "#1e1e1e")

    /// Whether the walk is drawn muted, for a surface the person asked to keep quiet.
    var calm = false {
        didSet {
            guard oldValue != calm else { return }
            restyle()
        }
    }

    private static let stripeWidth: CGFloat = 2.5
    private static let stripePitch: CGFloat = 5.5 * 2.0.squareRoot()
    private static let approximateAlpha: Float = 0.55
    private static let tickWidth: CGFloat = 2
    private static let breathKey = "tailscode.pace.breath"

    /// - Parameters:
    ///   - row: the tank, as Core read it.
    ///   - surface: whether the tail shows only as news or always.
    ///   - height: the bar's own height.
    ///   - width: a fixed width, or nil to be as wide as whatever holds the bar.
    ///   - fillTone: a register for the fill that is not the row's, for a strip whose dot already
    ///     says one and whose bar must agree with it.
    ///   - track: the colour behind the fill, which is whatever the surface underneath is not.
    ///   - surround: the colour the tick is outlined in so it reads over the fill, which is the
    ///     surface the bar sits on and the ground the spectrum is measured against.
    init(
        row: PaceRow, surface: Surface, height: CGFloat, width: CGFloat? = nil,
        fillTone: ContextFill.Tone? = nil,
        track: @escaping @autoclosure () -> NSColor = MacTheme.Color.canvasRaised,
        surround: @escaping @autoclosure () -> NSColor = MacTheme.Color.canvasRaised
    ) {
        reading = Reading(
            fill: row.fill, tick: row.tick, tickApproximate: row.tickApproximate,
            tailEnd: row.tailEnd, fillTone: fillTone ?? row.tone, tailTone: row.tailTone, ink: nil)
        showsTail = surface == .opened || row.tailIsNews
        barHeight = height
        fixedWidth = width
        trackInk = track
        self.surround = surround
        super.init(frame: .zero)
        build()
        setAccessibilityLabel(row.accessibilityLabel)
    }

    /// A bar with only a level, for a tank that has no clock. A usage level walks the spectrum; a
    /// level that is not usage (a cache's warmth) passes its own `ink` and is drawn in that alone.
    init(
        fraction: Double, ink: NSColor? = nil, tone: ContextFill.Tone, height: CGFloat,
        width: CGFloat? = nil,
        track: @escaping @autoclosure () -> NSColor = MacTheme.Color.canvasRaised,
        surround: @escaping @autoclosure () -> NSColor = MacTheme.Color.canvasRaised
    ) {
        reading = Reading(
            fill: fraction, tick: nil, tickApproximate: false, tailEnd: nil, fillTone: tone,
            tailTone: .quiet, ink: ink)
        showsTail = false
        barHeight = height
        fixedWidth = width
        trackInk = track
        self.surround = surround
        super.init(frame: .zero)
        build()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    override var intrinsicContentSize: NSSize {
        NSSize(width: fixedWidth ?? NSView.noIntrinsicMetric, height: barHeight)
    }

    override var isFlipped: Bool { false }

    private var style: UsageBarStyle {
        UsageBarStyle(fill: reading.fill, tone: reading.fillTone, tailTone: reading.tailTone)
    }

    private var isWall: Bool { reading.fill >= QuotaSurface.exhaustedFloor }

    /// How far along the bar the head is: a wall is the whole bar.
    private var filled: Double { isWall ? 1 : min(max(reading.fill, 0), 1) }

    /// A bar standing in a column is a level indicator to a screen reader, and its label is the
    /// whole of the row's words rather than a bare percentage.
    private func build() {
        translatesAutoresizingMaskIntoConstraints = false
        wantsLayer = true
        clipsToBounds = false
        layer?.masksToBounds = false
        setAccessibilityElement(true)
        setAccessibilityRole(.levelIndicator)
        setContentHuggingPriority(.defaultLow, for: .horizontal)
        setContentCompressionResistancePriority(.init(100), for: .horizontal)
        if let fixedWidth {
            widthAnchor.constraint(equalToConstant: fixedWidth).isActive = true
        }
        heightAnchor.constraint(equalToConstant: barHeight).isActive = true

        haloLayer.shadowOffset = .zero
        haloLayer.shadowRadius = max(3, barHeight * 0.75)
        trackLayer.masksToBounds = true
        trackLayer.addSublayer(washLayer)
        hatchClip.masksToBounds = true
        hatchInk.startPoint = CGPoint(x: 0, y: 0.5)
        hatchInk.endPoint = CGPoint(x: 1, y: 0.5)
        hatchStencil.fillColor = nil
        hatchStencil.strokeColor = NSColor.black.cgColor
        hatchStencil.lineWidth = Self.stripeWidth
        hatchInk.mask = hatchStencil
        hatchClip.addSublayer(hatchInk)
        fillLayer.startPoint = CGPoint(x: 0, y: 0.5)
        fillLayer.endPoint = CGPoint(x: 1, y: 0.5)
        fillLayer.masksToBounds = true
        glossLayer.startPoint = CGPoint(x: 0.5, y: 1)
        glossLayer.endPoint = CGPoint(x: 0.5, y: 0)
        glossLayer.locations = [0, 0.55, 1]
        fillLayer.addSublayer(glossLayer)
        tickHalo.cornerRadius = 1.5

        for sublayer in [haloLayer, trackLayer, hatchClip, fillLayer, tickHalo, tickInk] {
            layer?.addSublayer(sublayer)
        }
        NotificationCenter.default.addObserver(
            self, selector: #selector(restyle), name: MacTheme.Chrome.didRepaint, object: nil)
        NotificationCenter.default.addObserver(
            self, selector: #selector(restyle), name: QuotaBoardStore.didChange, object: nil)
        NSWorkspace.shared.notificationCenter.addObserver(
            self, selector: #selector(restyle),
            name: NSWorkspace.accessibilityDisplayOptionsDidChangeNotification, object: nil)
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        restyle()
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        haloLayer.removeAnimation(forKey: Self.breathKey)
        if window != nil { restyle() }
    }

    override func layout() {
        super.layout()
        lay()
        restyle()
    }

    private var tickOverhang: CGFloat { max(2, min(4, (barHeight / 2).rounded())) }

    private func lay() {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        defer { CATransaction.commit() }
        let width = bounds.width
        let height = barHeight
        let radius = height / 2
        let frame = CGRect(x: 0, y: 0, width: width, height: height)
        trackLayer.frame = frame
        trackLayer.cornerRadius = radius
        washLayer.frame = trackLayer.bounds

        let fill = filled
        let fillWidth = fill > 0 ? min(max((fill * width).rounded(), height), width) : 0
        let fillFrame = CGRect(x: 0, y: 0, width: fillWidth, height: height)
        fillLayer.frame = fillFrame
        fillLayer.cornerRadius = radius
        fillLayer.isHidden = fill <= 0
        glossLayer.frame = fillLayer.bounds
        haloLayer.frame = fillFrame
        haloLayer.cornerRadius = radius
        haloLayer.shadowPath = CGPath(
            roundedRect: CGRect(origin: .zero, size: fillFrame.size), cornerWidth: radius,
            cornerHeight: radius, transform: nil)
        haloLayer.isHidden = fill <= 0

        if let tail = tailEnd, tail * width > fillWidth {
            hatchClip.isHidden = false
            hatchClip.frame = frame
            hatchClip.cornerRadius = radius
            let range = CGRect(
                x: fillWidth, y: 0, width: max(0, tail * width - fillWidth), height: height)
            hatchInk.frame = range
            hatchStencil.frame = hatchInk.bounds
            hatchStencil.path = Self.stripes(width: range.width, height: height)
        } else {
            hatchClip.isHidden = true
        }

        if let tick = reading.tick {
            let x = min(max(tick, 0), 1) * width
            let overhang = tickOverhang
            tickInk.frame = CGRect(
                x: x - Self.tickWidth / 2, y: -overhang, width: Self.tickWidth,
                height: height + 2 * overhang)
            tickHalo.frame = tickInk.frame.insetBy(dx: -1, dy: -1)
            tickInk.isHidden = false
            tickHalo.isHidden = false
            let alpha: Float = reading.tickApproximate ? Self.approximateAlpha : 1
            tickInk.opacity = alpha
            tickHalo.opacity = alpha
        } else {
            tickInk.isHidden = true
            tickHalo.isHidden = true
        }
    }

    private var tailEnd: Double? {
        guard showsTail, let end = reading.tailEnd else { return nil }
        let clamped = min(max(end, 0), 1)
        return clamped > filled ? clamped : nil
    }

    /// Diagonal strokes at 45 degrees across a span, for the tail's stencil.
    private static func stripes(width: CGFloat, height: CGFloat) -> CGPath {
        let path = CGMutablePath()
        var x = -height
        while x < width + height {
            path.move(to: CGPoint(x: x, y: 0))
            path.addLine(to: CGPoint(x: x + height, y: height))
            x += stripePitch
        }
        return path
    }

    @objc private func restyle() {
        effectiveAppearance.performAsCurrentDrawingAppearance {
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            let ground = surround()
            spectrum = UsageSpectrum(
                canvas: MacBrainPalette.hex(ground, in: effectiveAppearance), calm: calm,
                theme: QuotaBoardStore.current.meterTheme)
            let style = style
            let head = reading.ink?.usingColorSpace(.sRGB) ?? NSColor(spectrum.color(at: filled))
            trackLayer.backgroundColor = trackInk().cgColor
            washLayer.backgroundColor = head.withAlphaComponent(style.trackTint).cgColor
            if let ink = reading.ink {
                fillLayer.colors = [ink.cgColor, ink.cgColor]
                fillLayer.locations = [0, 1]
            } else {
                let walk = spectrum.stops(from: 0, to: filled)
                fillLayer.colors = walk.map { NSColor($0.rgb).cgColor }
                fillLayer.locations = walk.map { NSNumber(value: $0.position) }
            }
            glossLayer.colors = [
                NSColor.black.withAlphaComponent(spectrum.isDark ? 0.12 : 0.06).cgColor,
                NSColor.white.withAlphaComponent(0).cgColor,
                NSColor.white.withAlphaComponent(style.gloss).cgColor,
            ]
            haloLayer.backgroundColor = head.cgColor
            haloLayer.shadowColor = head.cgColor
            haloLayer.shadowOpacity = Float(style.glow(isDark: spectrum.isDark) * spectrum.haloScale)
            if let end = tailEnd {
                let walk = spectrum.stops(from: filled, to: end)
                hatchInk.colors = walk.map { NSColor($0.rgb).cgColor }
                hatchInk.locations = walk.map { NSNumber(value: $0.position) }
            }
            hatchInk.opacity = Float(style.tailAlpha)
            tickInk.backgroundColor = MacTheme.Color.label.cgColor
            tickHalo.backgroundColor = ground.cgColor
            CATransaction.commit()
            breathe(style.breathes)
        }
    }

    /// A spent window's halo rises and falls, the one movement on a usage surface, and holds still
    /// for anyone who asked the system for less motion.
    private func breathe(_ on: Bool) {
        let wanted = on && window != nil
            && !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        guard wanted != (haloLayer.animation(forKey: Self.breathKey) != nil) else { return }
        guard wanted else {
            haloLayer.removeAnimation(forKey: Self.breathKey)
            return
        }
        let breath = CABasicAnimation(keyPath: "shadowOpacity")
        breath.fromValue = haloLayer.shadowOpacity * 0.35
        breath.toValue = haloLayer.shadowOpacity
        breath.duration = 1.4
        breath.autoreverses = true
        breath.repeatCount = .infinity
        breath.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
        breath.isRemovedOnCompletion = false
        haloLayer.add(breath, forKey: Self.breathKey)
    }
}

extension NSColor {
    /// A spectrum sample as a colour.
    convenience init(_ rgb: PresenceRGB) {
        self.init(
            srgbRed: CGFloat(rgb.red), green: CGFloat(rgb.green), blue: CGFloat(rgb.blue), alpha: 1)
    }
}

/// The one line of words a pace row owes under its bar: the lead in small caps and the tone's
/// colour, the body in secondary ink; or, on an opened surface, the quiet remark that is not news.
@MainActor
enum PaceWords {
    static func line(for row: PaceRow, opened: Bool) -> NSView? {
        if let news = row.news {
            let text = NSMutableAttributedString(
                string: news.lead.uppercased() + " ",
                attributes: MacTheme.Ramp.attributes(.metricLabel, color: ink(news.tone)))
            text.append(
                NSAttributedString(
                    string: news.body,
                    attributes: MacTheme.Ramp.attributes(
                        .panelFootnote, color: MacTheme.Color.secondaryLabel)))
            return wrapping(text)
        }
        guard opened, let note = row.note else { return nil }
        return wrapping(
            NSAttributedString(
                string: note,
                attributes: MacTheme.Ramp.attributes(
                    .panelFootnote, color: MacTheme.Color.secondaryLabel)))
    }

    static func ink(_ tone: ContextFill.Tone) -> NSColor {
        switch tone {
        case .quiet: return MacTheme.Color.secondaryLabel
        case .attention: return MacTheme.Color.warning
        case .danger: return MacTheme.Color.danger
        }
    }

    private static func wrapping(_ text: NSAttributedString) -> NSTextField {
        let label = NSTextField(wrappingLabelWithString: "")
        label.attributedStringValue = text
        label.isSelectable = false
        label.maximumNumberOfLines = 0
        label.translatesAutoresizingMaskIntoConstraints = false
        label.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        return label
    }
}
