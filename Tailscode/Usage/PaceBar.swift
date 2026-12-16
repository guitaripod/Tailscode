import TailscodeCore
import UIKit

/// A quota window, a conversation's context or a balance's runway as one bar in the range
/// grammar: a fill for what has been used, a tick where an even burn would be by now, and a
/// hatched tail where the fill lands at the pace so far.
///
/// The fill is painted with ``UsageSpectrum`` from the empty end up to its head, so how far round
/// the hue wheel it has come is how much is gone; the tail carries on the same walk to where it
/// lands. ``UsageBarStyle`` dresses the state: a halo behind the head that grows as the window
/// tightens, the head's colour washed into the empty track, a light along the top for depth, and a
/// wall that breathes. A glance (Home's strip) draws the tail only when it is news; an opened
/// surface draws every tail. The bar is as tall as the plain bar it replaces: the tick and the
/// halo reach past it into the spacing around it.
@MainActor
final class PaceBar: UIView {
    static let height: CGFloat = 6
    private static let tickOverhang: CGFloat = 4
    private static let tickWidth: CGFloat = 2
    private static let breathKey = "tailscode.pace.breath"

    /// A tick is outlined in the colour of what the bar sits on, so it reads over the fill; the
    /// spectrum is measured against the same ground.
    var outline: UIColor = Theme.Color.groupedSurface {
        didSet { refreshColors() }
    }

    var trackColor: UIColor = Theme.Color.separator {
        didSet { refreshColors() }
    }

    /// Whether the walk is drawn muted, for a surface the person asked to keep quiet.
    var calm = false {
        didSet {
            guard oldValue != calm else { return }
            refreshColors()
        }
    }

    /// Whether the bar is its own accessibility element. A row that speaks for itself turns it off.
    var speaks = true {
        didSet { isAccessibilityElement = speaks }
    }

    private let halo = CALayer()
    private let track = UIView()
    private let wash = CALayer()
    private let fill = CAGradientLayer()
    private let gloss = CAGradientLayer()
    private let tail = HatchView()
    private let tick = UIView()
    private var row: PaceRow?
    private var level: Double?
    private var glance = false
    private var spectrum = UsageSpectrum(canvas: "#1c1c1e")

    override init(frame: CGRect) {
        super.init(frame: frame)
        layer.masksToBounds = false
        halo.shadowOffset = .zero
        halo.shadowRadius = 5
        layer.addSublayer(halo)
        track.layer.cornerRadius = Self.height / 2
        track.layer.cornerCurve = .continuous
        track.clipsToBounds = true
        track.layer.addSublayer(wash)
        fill.startPoint = CGPoint(x: 0, y: 0.5)
        fill.endPoint = CGPoint(x: 1, y: 0.5)
        fill.cornerRadius = Self.height / 2
        fill.cornerCurve = .continuous
        fill.masksToBounds = true
        gloss.startPoint = CGPoint(x: 0.5, y: 0)
        gloss.endPoint = CGPoint(x: 0.5, y: 1)
        gloss.locations = [0, 0.55, 1]
        fill.addSublayer(gloss)
        track.layer.addSublayer(fill)
        track.addSubview(tail)
        addSubview(track)
        tick.layer.borderWidth = 1
        tick.isUserInteractionEnabled = false
        addSubview(tick)
        isAccessibilityElement = true
        accessibilityTraits = .image
        refreshColors()
        registerForTraitChanges([UITraitUserInterfaceStyle.self, ThemeIdentityTrait.self]) {
            (bar: PaceBar, _: UITraitCollection) in
            bar.refreshColors()
        }
        NotificationCenter.default.addObserver(
            self, selector: #selector(motionPreferenceChanged),
            name: UIAccessibility.reduceMotionStatusDidChangeNotification, object: nil)
        NotificationCenter.default.addObserver(
            self, selector: #selector(meterThemeChanged), name: QuotaBoardStore.didChange, object: nil)
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    override var intrinsicContentSize: CGSize {
        CGSize(width: UIView.noIntrinsicMetric, height: Self.height)
    }

    func configure(_ row: PaceRow, glance: Bool = false) {
        guard self.row != row || self.glance != glance else { return }
        self.row = row
        level = nil
        self.glance = glance
        accessibilityLabel = row.accessibilityLabel
        refreshColors()
        setNeedsLayout()
    }

    /// A bar with only a level, for a window that has no clock to pace against.
    func configure(level fraction: Double) {
        guard row != nil || level != fraction else { return }
        row = nil
        level = fraction
        refreshColors()
        setNeedsLayout()
    }

    /// The colour a provider wears while its window is quiet.
    static func brand(slug: String?) -> UIColor {
        switch slug {
        case "claude": return Theme.Color.claude
        case "grok": return Theme.Color.grok
        case "opencode": return Theme.Color.opencode
        case "deepseek": return Theme.Color.modelFamily(.deepseek)
        case "ollama-cloud": return Theme.Color.ollamaCloud
        default: return Theme.Color.accent
        }
    }

    static func color(for tone: ContextFill.Tone) -> UIColor {
        switch tone {
        case .quiet: return Theme.Color.secondaryLabel
        case .attention: return Theme.Color.warning
        case .danger: return Theme.Color.danger
        }
    }

    private var fillValue: Double? { row?.fill ?? level }

    private var isWall: Bool { (fillValue ?? 0) >= QuotaSurface.exhaustedFloor }

    /// How far along the bar the fill's head is drawn: a wall is the whole bar, and any use at all
    /// shows as at least a sliver.
    private var filled: Double {
        guard let fillValue else { return 0 }
        return isWall ? 1 : min(1, max(0.02, fillValue))
    }

    private var style: UsageBarStyle {
        guard let row else { return UsageBarStyle(fill: level ?? 0, tone: .quiet) }
        return UsageBarStyle(fill: row.fill, tone: row.tone, tailTone: row.tailTone)
    }

    private var tailEnd: Double? {
        guard let row, let end = row.tailEnd, end > filled, !glance || row.tailIsNews else {
            return nil
        }
        return min(1, end)
    }

    private func refreshColors() {
        let traits = traitCollection
        spectrum = UsageSpectrum(
            canvas: outline.resolvedColor(with: traits).hexString, calm: calm,
            theme: QuotaBoardStore.current.meterTheme)
        let style = style
        let head = UIColor(spectrum.color(at: filled))
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        track.backgroundColor = trackColor.resolvedColor(with: traits)
        wash.backgroundColor = head.withAlphaComponent(style.trackTint).cgColor
        let span = spectrum.stops(from: 0, to: filled)
        fill.colors = span.map { UIColor($0.rgb).cgColor }
        fill.locations = span.map { NSNumber(value: $0.position) }
        let light = UIColor.white
        gloss.colors = [
            light.withAlphaComponent(style.gloss).cgColor, light.withAlphaComponent(0).cgColor,
            UIColor.black.withAlphaComponent(spectrum.isDark ? 0.12 : 0.06).cgColor,
        ]
        halo.backgroundColor = head.cgColor
        halo.shadowColor = head.cgColor
        halo.shadowOpacity = Float(style.glow(isDark: spectrum.isDark) * spectrum.haloScale)
        halo.isHidden = fillValue == nil
        CATransaction.commit()
        if let end = tailEnd {
            tail.spectrum = spectrum.stops(from: filled, to: end).map {
                (CGFloat($0.position), UIColor($0.rgb))
            }
        }
        tail.alphaOfStripes = CGFloat(style.tailAlpha)
        tick.backgroundColor = Theme.Color.label.resolvedColor(with: traits)
        tick.layer.borderColor = outline.resolvedColor(with: traits).cgColor
        tick.alpha = row?.tickApproximate == true ? 0.55 : 1
        breathe(style.breathes)
    }

    /// A spent window's halo rises and falls, the one movement on a usage surface, and holds still
    /// for anyone who asked the system for less motion.
    private func breathe(_ on: Bool) {
        let wanted = on && !UIAccessibility.isReduceMotionEnabled
        guard wanted != (halo.animation(forKey: Self.breathKey) != nil) else { return }
        guard wanted else {
            halo.removeAnimation(forKey: Self.breathKey)
            return
        }
        let breath = CABasicAnimation(keyPath: "shadowOpacity")
        breath.fromValue = halo.shadowOpacity * 0.35
        breath.toValue = halo.shadowOpacity
        breath.duration = 1.4
        breath.autoreverses = true
        breath.repeatCount = .infinity
        breath.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
        breath.isRemovedOnCompletion = false
        halo.add(breath, forKey: Self.breathKey)
    }

    @objc private func motionPreferenceChanged() {
        breathe(style.breathes)
    }

    @objc private func meterThemeChanged() {
        refreshColors()
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        if window != nil {
            halo.removeAnimation(forKey: Self.breathKey)
            breathe(style.breathes)
        }
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        defer { CATransaction.commit() }
        let width = bounds.width
        let height = Self.height
        let barY = (bounds.height - height) / 2
        track.frame = CGRect(x: 0, y: barY, width: width, height: height)
        wash.frame = track.bounds
        guard fillValue != nil else {
            fill.frame = .zero
            tail.isHidden = true
            tick.isHidden = true
            return
        }

        let fillWidth = max(height, width * CGFloat(filled))
        fill.frame = CGRect(x: 0, y: 0, width: min(fillWidth, width), height: height)
        gloss.frame = fill.bounds
        halo.frame = CGRect(x: 0, y: barY, width: min(fillWidth, width), height: height)
        halo.cornerRadius = height / 2
        halo.shadowPath = UIBezierPath(roundedRect: halo.bounds, cornerRadius: height / 2).cgPath

        if let end = tailEnd {
            let edge = width * CGFloat(end)
            tail.frame = CGRect(x: fillWidth, y: 0, width: max(0, edge - fillWidth), height: height)
            tail.isHidden = false
        } else {
            tail.isHidden = true
        }

        if let at = row?.tick {
            let x = min(max(width * CGFloat(at), 1), width - 1) - Self.tickWidth / 2
            tick.frame = CGRect(
                x: x - 1, y: barY - Self.tickOverhang, width: Self.tickWidth + 2,
                height: height + Self.tickOverhang * 2)
            tick.isHidden = false
        } else {
            tick.isHidden = true
        }
    }
}

/// Diagonal stripes, drawn rather than tiled from an image so they stay crisp at any scale and
/// take the colour of whatever they stand for: one colour, or a walk along the spectrum.
@MainActor
final class HatchView: UIView {
    var color: UIColor = Theme.Color.warning {
        didSet { setNeedsDisplay() }
    }

    /// Stops across the view's width; when set they paint the stripes instead of `color`.
    var spectrum: [(CGFloat, UIColor)]? {
        didSet { setNeedsDisplay() }
    }

    var alphaOfStripes: CGFloat = 0.6 {
        didSet { setNeedsDisplay() }
    }

    private static let stripe: CGFloat = 2.5
    private static let gap: CGFloat = 3

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .clear
        isOpaque = false
        contentMode = .redraw
        isUserInteractionEnabled = false
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    override func draw(_ rect: CGRect) {
        guard let context = UIGraphicsGetCurrentContext(), bounds.width > 0 else { return }
        if let spectrum, spectrum.count >= 2 {
            Self.stripes(in: context, rect: bounds, spectrum: spectrum, alpha: alphaOfStripes)
        } else {
            Self.stripes(in: context, rect: bounds, color: color.withAlphaComponent(alphaOfStripes))
        }
    }

    /// Fills `rect` with the stripes, clipped to it.
    static func stripes(in context: CGContext, rect: CGRect, color: UIColor) {
        context.saveGState()
        context.clip(to: rect)
        context.setStrokeColor(color.cgColor)
        context.setLineWidth(stripe)
        addStripes(to: context, rect: rect)
        context.strokePath()
        context.restoreGState()
    }

    /// The stripes as a stencil over a horizontal gradient through `spectrum`.
    static func stripes(
        in context: CGContext, rect: CGRect, spectrum: [(CGFloat, UIColor)], alpha: CGFloat
    ) {
        let colors = spectrum.map { $0.1.withAlphaComponent(alpha).cgColor } as CFArray
        var locations = spectrum.map(\.0)
        guard
            let gradient = CGGradient(
                colorsSpace: CGColorSpace(name: CGColorSpace.sRGB), colors: colors,
                locations: &locations)
        else { return }
        context.saveGState()
        context.clip(to: rect)
        context.setLineWidth(stripe)
        addStripes(to: context, rect: rect)
        context.replacePathWithStrokedPath()
        context.clip()
        context.drawLinearGradient(
            gradient, start: CGPoint(x: rect.minX, y: rect.midY),
            end: CGPoint(x: rect.maxX, y: rect.midY), options: [])
        context.restoreGState()
    }

    private static func addStripes(to context: CGContext, rect: CGRect) {
        let step = (stripe + gap) * 2.0.squareRoot()
        var x = rect.minX - rect.height
        while x < rect.maxX + rect.height {
            context.move(to: CGPoint(x: x, y: rect.maxY))
            context.addLine(to: CGPoint(x: x + rect.height, y: rect.minY))
            x += step
        }
    }
}

extension UIColor {
    /// A spectrum sample as a colour.
    convenience init(_ rgb: PresenceRGB) {
        self.init(
            red: CGFloat(rgb.red), green: CGFloat(rgb.green), blue: CGFloat(rgb.blue), alpha: 1)
    }
}

/// The words a pace row owes under its bar: the lead in small bold capitals in the tone's colour,
/// then the rest in the quiet ink — or the quiet remark alone when there is no news.
enum PaceWords {
    @MainActor
    static func news(_ news: PaceRow.News) -> NSAttributedString {
        let text = NSMutableAttributedString(
            string: news.lead.uppercased(),
            attributes: [
                .font: Theme.Ramp.font(.sectionLabel),
                .foregroundColor: PaceBar.color(for: news.tone),
            ])
        text.append(
            NSAttributedString(
                string: "  " + news.body,
                attributes: [
                    .font: Theme.Ramp.font(.panelFootnote),
                    .foregroundColor: Theme.Color.secondaryLabel,
                ]))
        return text
    }

    @MainActor
    static func note(_ note: String) -> NSAttributedString {
        NSAttributedString(
            string: note,
            attributes: [
                .font: Theme.Ramp.font(.panelFootnote),
                .foregroundColor: Theme.Color.secondaryLabel,
            ])
    }

    /// One label for a row's line of words, hidden when there are none. `opened` surfaces also
    /// carry the quiet remark.
    @MainActor
    static func line(for row: PaceRow, opened: Bool) -> UILabel? {
        let words: NSAttributedString
        if let item = row.news {
            words = news(item)
        } else if opened, let remark = row.note {
            words = note(remark)
        } else {
            return nil
        }
        let label = UILabel()
        label.attributedText = words
        label.numberOfLines = 0
        label.adjustsFontForContentSizeCategory = true
        return label
    }
}
