import TailscodeCore
import TailscodeMetal
import UIKit

/// A quota window, a conversation's context or a balance's runway as one bar in the range
/// grammar: a fill for what has been used, a tick where an even burn would be by now, and a
/// hatched tail where the fill lands at the pace so far.
///
/// The bar is a game's gauge drawn on the GPU (``MeterSurface``): the fill walks ``UsageSpectrum``
/// from the empty end up to its head, cut into cells, with light flowing through it toward a head
/// that burns hotter and throws more embers the tighter the window, a glint that sweeps it now and
/// then, the stretch a rise added flashing as it lands, a tail whose stripes march to where it
/// lands, and a spent window that breathes and crackles. Every motion is Core's ``MeterMotion``;
/// ``UsageBarStyle`` dresses the state. A glance (Home's strip) draws the tail only when it is
/// news; an opened surface draws every tail. The bar is as tall as the plain bar it replaces: the
/// tick, the halo and the embers reach past it into the spacing around it.
@MainActor
final class PaceBar: UIView {
    static let height: CGFloat = 6
    private static let tickOverhang: CGFloat = 4
    /// How far the meter's layer reaches past the bar for its halo, tick and embers.
    private static let reach: CGFloat = 10

    /// A tick is outlined in the colour of what the bar sits on, so it reads over the fill; the
    /// spectrum is measured against the same ground.
    var outline: UIColor = Theme.Color.groupedSurface {
        didSet { refreshLook() }
    }

    var trackColor: UIColor = Theme.Color.separator {
        didSet { refreshLook() }
    }

    /// Whether the walk is drawn muted and the motion hushed, for a surface the person asked to
    /// keep quiet.
    var calm = false {
        didSet {
            guard oldValue != calm else { return }
            surface.calm = calm
            refreshLook()
        }
    }

    /// Whether the bar is its own accessibility element. A row that speaks for itself turns it off.
    var speaks = true {
        didSet { isAccessibilityElement = speaks }
    }

    private let surface = MeterSurface(shape: .bar)
    private var row: PaceRow?
    private var level: Double?
    private var levelID = "level"
    private var glance = false

    override init(frame: CGRect) {
        super.init(frame: frame)
        layer.masksToBounds = false
        isUserInteractionEnabled = false
        surface.tickOverhang = Double(Self.tickOverhang)
        surface.visibility = { [weak self] in self?.meterVisibility ?? .hidden }
        layer.addSublayer(surface.layer)
        isAccessibilityElement = true
        accessibilityTraits = .image
        refreshLook()
        registerForTraitChanges([UITraitUserInterfaceStyle.self, ThemeIdentityTrait.self]) {
            (bar: PaceBar, _: UITraitCollection) in
            bar.refreshLook()
        }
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
        refreshLook()
    }

    /// A bar with only a level, for a window that has no clock to pace against. `id` names the
    /// window, so a bar rebuilt for it springs from where the last one stood.
    func configure(level fraction: Double, id: String) {
        guard row != nil || level != fraction || levelID != id else { return }
        row = nil
        level = fraction
        levelID = id
        refreshLook()
    }

    /// The colour a provider wears while its window is quiet.
    static func brand(slug: String?) -> UIColor {
        switch slug {
        case "claude": return Theme.Color.claude
        case "grok": return Theme.Color.grok
        case "opencode": return Theme.Color.opencode
        case "deepseek": return Theme.Color.modelFamily(.deepseek)
        case "openrouter": return Theme.Color.brandMark(.openRouter)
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

    private var style: UsageBarStyle {
        guard let row else { return UsageBarStyle(fill: level ?? 0, tone: .quiet) }
        return UsageBarStyle(fill: row.fill, tone: row.tone, tailTone: row.tailTone)
    }

    private var tailEnd: Double? {
        guard let row, let end = row.tailEnd, !glance || row.tailIsNews else { return nil }
        let head = MeterReading(fill: row.fill, state: .calm).head
        return end > head ? min(1, end) : nil
    }

    /// Dresses the meter for the surface it sits on and hands it the reading.
    private func refreshLook() {
        let traits = traitCollection
        let ground = outline.resolvedColor(with: traits)
        let spectrum = UsageSpectrum(
            canvas: ground.hexString, calm: calm, theme: QuotaBoardStore.current.meterTheme)
        let track = MeterInk(trackColor, traits)
        let style = style
        surface.look = MeterLook(
            spectrum: spectrum, style: style, track: track.rgb, trackAlpha: track.alpha,
            ground: MeterInk(ground, traits).rgb, tickInk: MeterInk(Theme.Color.label, traits).rgb)
        surface.marks = MeterMarks(
            tick: row?.tick, tickApproximate: row?.tickApproximate ?? false, tailEnd: tailEnd)
        surface.show(
            MeterReading(fill: fillValue ?? 0, state: style.state, hasTail: tailEnd != nil),
            id: row?.id ?? levelID)
    }

    @objc private func meterThemeChanged() {
        refreshLook()
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        surface.setInWindow(window != nil)
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let barY = (bounds.height - Self.height) / 2
        let reach = Self.reach
        surface.place(
            frame: CGRect(
                x: -reach, y: barY - reach, width: bounds.width + reach * 2,
                height: Self.height + reach * 2),
            body: CGRect(x: reach, y: reach, width: bounds.width, height: Self.height),
            scale: meterScale)
    }
}

/// Diagonal stripes, drawn rather than tiled from an image so they stay crisp at any scale and
/// take the colour of whatever they stand for.
enum Hatch {
    private static let stripe: CGFloat = 2.5
    private static let gap: CGFloat = 3

    /// Fills `rect` with the stripes, clipped to it.
    static func stripes(in context: CGContext, rect: CGRect, color: UIColor) {
        context.saveGState()
        context.clip(to: rect)
        context.setStrokeColor(color.cgColor)
        context.setLineWidth(stripe)
        let step = (stripe + gap) * 2.0.squareRoot()
        var x = rect.minX - rect.height
        while x < rect.maxX + rect.height {
            context.move(to: CGPoint(x: x, y: rect.maxY))
            context.addLine(to: CGPoint(x: x + rect.height, y: rect.minY))
            x += step
        }
        context.strokePath()
        context.restoreGState()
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
