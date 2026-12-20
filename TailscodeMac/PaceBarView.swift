import AppKit
import TailscodeCore
import TailscodeMetal

/// One tank in the range's grammar: a fill for what has been used, a hatched tail for where it
/// lands at the pace so far, and a tick for where an even burn would be by now. Every number is
/// `PaceRow`'s; this decides only how the meter is dressed.
///
/// The bar is a game's gauge drawn on the GPU (``MeterSurface``, the iPhone's own): the fill walks
/// ``UsageSpectrum`` from the empty end to its head, cut into cells, with light flowing through it
/// toward a head that burns hotter and throws more embers the tighter the window, a glint that
/// sweeps it now and then, the stretch a rise added flashing as it lands, a tail whose stripes
/// march to where it lands, and a spent window that breathes and crackles. Every motion is Core's
/// ``MeterMotion``, drawn only while `DisplayGate` says the window can be seen. A glance draws the
/// tail only when it is news, and an opened surface always draws it. The bar is exactly as tall as
/// the plain bar it replaces: the tick's overhang, the halo and the embers spill past the bounds
/// rather than taking height the row has to make room for.
@MainActor
final class PaceBarView: NSView {
    enum Surface {
        case glance
        case opened
    }

    private struct Reading {
        var id: String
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
    private let meter = MeterSurface(shape: .bar)
    private var gate: DisplayGate?

    /// How far the meter's layer reaches past the bar for its halo, tick and embers.
    private static let reach: CGFloat = 10

    /// Whether the walk is drawn muted and the motion hushed, for a surface the person asked to
    /// keep quiet.
    var calm = false {
        didSet {
            guard oldValue != calm else { return }
            meter.calm = calm
            restyle()
        }
    }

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
            id: row.id, fill: row.fill, tick: row.tick, tickApproximate: row.tickApproximate,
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
    /// `id` names what the level stands for, so a bar rebuilt for it springs from where the last
    /// one stood.
    init(
        fraction: Double, ink: NSColor? = nil, tone: ContextFill.Tone, height: CGFloat,
        width: CGFloat? = nil, id: String,
        track: @escaping @autoclosure () -> NSColor = MacTheme.Color.canvasRaised,
        surround: @escaping @autoclosure () -> NSColor = MacTheme.Color.canvasRaised
    ) {
        reading = Reading(
            id: id, fill: fraction, tick: nil, tickApproximate: false, tailEnd: nil,
            fillTone: tone, tailTone: .quiet, ink: ink)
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

    private var tailEnd: Double? {
        guard showsTail, let end = reading.tailEnd else { return nil }
        let head = MeterReading(fill: reading.fill, state: .calm).head
        let clamped = min(max(end, 0), 1)
        return clamped > head ? clamped : nil
    }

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
        meter.tickOverhang = Double(max(2, min(4, (barHeight / 2).rounded())))
        meter.visibility = { [weak self] in self?.meterVisibility ?? .hidden }
        layer?.addSublayer(meter.layer)
        gate = DisplayGate(self) { MeterStage.shared.wake() }
        NotificationCenter.default.addObserver(
            self, selector: #selector(restyle), name: MacTheme.Chrome.didRepaint, object: nil)
        NotificationCenter.default.addObserver(
            self, selector: #selector(restyle), name: QuotaBoardStore.didChange, object: nil)
    }

    /// Whether anybody can see the bar: the window's gate open and some of the bar inside what
    /// its scroll view shows.
    private var meterVisibility: MeterVisibility {
        guard window != nil, DisplayGate.allows(self) else { return .hidden }
        return visibleRect.isEmpty ? .away : .seen
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        restyle()
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        gate?.attach()
        if window != nil { restyle() }
        meter.setInWindow(window != nil)
    }

    override func viewDidChangeBackingProperties() {
        super.viewDidChangeBackingProperties()
        needsLayout = true
    }

    override func layout() {
        super.layout()
        restyle()
        let reach = Self.reach
        let y = (bounds.height - barHeight) / 2
        meter.place(
            frame: CGRect(
                x: -reach, y: y - reach, width: bounds.width + reach * 2,
                height: barHeight + reach * 2),
            body: CGRect(x: reach, y: reach, width: bounds.width, height: barHeight),
            scale: window?.backingScaleFactor ?? 2)
    }

    @objc private func restyle() {
        effectiveAppearance.performAsCurrentDrawingAppearance {
            let ground = surround()
            let spectrum = UsageSpectrum(
                canvas: MacBrainPalette.hex(ground, in: effectiveAppearance), calm: calm,
                theme: QuotaBoardStore.current.meterTheme)
            let style = style
            let track = trackInk().usingColorSpace(.sRGB) ?? trackInk()
            meter.look = MeterLook(
                spectrum: spectrum, style: style, track: Self.rgb(track),
                trackAlpha: Double(track.alphaComponent), ground: Self.rgb(ground),
                tickInk: Self.rgb(MacTheme.Color.label),
                ink: reading.ink.map { Self.rgb($0) })
            meter.marks = MeterMarks(
                tick: reading.tick, tickApproximate: reading.tickApproximate, tailEnd: tailEnd)
            meter.show(
                MeterReading(fill: reading.fill, state: style.state, hasTail: tailEnd != nil),
                id: reading.id)
        }
    }

    private static func rgb(_ color: NSColor) -> PresenceRGB {
        let srgb = color.usingColorSpace(.sRGB) ?? color
        return PresenceRGB(
            red: Double(srgb.redComponent), green: Double(srgb.greenComponent),
            blue: Double(srgb.blueComponent))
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
