import AppKit
import TailscodeCore

/// A reply Clean holds until it is tidied, drawn where its words will land: one quiet line counting
/// the words held, over ghost lines the length the tidied version will read, a soft light crossing
/// them line by line, neutral while the agent writes and in the model's ink once a model tidies.
/// Every motion is read from the clock against `CleanHolding.since`, so a row rebuilt on a
/// streamed token carries on where it was instead of starting again.
@MainActor
final class CleanHoldingView: NSView {
    private let holding: CleanHolding
    private let caption: NSTextField
    private let ghost = NSView()
    private var bars: [CALayer] = []
    private var lights: [CAGradientLayer] = []
    private var laidWidth: CGFloat = 0
    private let step: CGFloat
    private let bar: CGFloat

    init(_ holding: CleanHolding) {
        self.holding = holding
        let font = MacTheme.Ramp.font(.answer)
        step = ((font.ascender - font.descender + font.leading) * CGFloat(Typography.spec(.answer).lineHeight)).rounded()
        bar = font.xHeight.rounded()
        caption = RowKit.label(
            holding.line, font: .monospacedDigitSystemFont(ofSize: MacTheme.Ramp.font(.rowMeta).pointSize, weight: .regular),
            color: holding.isTidying ? MacTheme.Color.mark : MacTheme.Color.tertiaryLabel)
        super.init(frame: .zero)
        translatesAutoresizingMaskIntoConstraints = false
        wantsLayer = true
        caption.lineBreakMode = .byTruncatingTail
        caption.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        caption.toolTip = holding.spoken
        ghost.wantsLayer = true
        ghost.translatesAutoresizingMaskIntoConstraints = false
        addSubview(caption)
        addSubview(ghost)
        NSLayoutConstraint.activate([
            caption.topAnchor.constraint(equalTo: topAnchor),
            caption.leadingAnchor.constraint(equalTo: leadingAnchor),
            caption.trailingAnchor.constraint(lessThanOrEqualTo: trailingAnchor),
            ghost.topAnchor.constraint(equalTo: caption.bottomAnchor, constant: MacTheme.Spacing.xs),
            ghost.leadingAnchor.constraint(equalTo: leadingAnchor),
            ghost.trailingAnchor.constraint(equalTo: trailingAnchor),
            ghost.bottomAnchor.constraint(equalTo: bottomAnchor),
            ghost.heightAnchor.constraint(equalToConstant: step * CGFloat(holding.lineWidths.count)),
        ])
        for _ in holding.lineWidths {
            let line = CALayer()
            line.masksToBounds = true
            line.cornerCurve = .continuous
            let light = CAGradientLayer()
            light.startPoint = CGPoint(x: 0, y: 0.5)
            light.endPoint = CGPoint(x: 1, y: 0.5)
            line.addSublayer(light)
            ghost.layer?.addSublayer(line)
            bars.append(line)
            lights.append(light)
        }
        setAccessibilityElement(true)
        setAccessibilityRole(.staticText)
        setAccessibilityLabel(holding.spoken)
        alphaValue = CGFloat(holding.opacity(at: Date()))
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    override var isFlipped: Bool { true }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        guard window != nil else {
            lights.forEach { $0.removeAllAnimations() }
            laidWidth = 0
            return
        }
        fadeIn()
        laidWidth = 0
        needsLayout = true
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        paint()
    }

    override func layout() {
        super.layout()
        let widths = holding.lineWidths
        let width = ghost.bounds.width
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        for (index, line) in bars.enumerated() where index < widths.count {
            line.frame = CGRect(
                x: 0, y: CGFloat(index) * step + (step - bar) / 2, width: (width * CGFloat(widths[index])).rounded(),
                height: bar)
            line.cornerRadius = bar / 2
        }
        CATransaction.commit()
        paint()
        guard laidWidth != width, window != nil else { return }
        laidWidth = width
        run()
    }

    /// Lights the row from where its fade stands now: nothing until the hold has lasted
    /// `CleanHolding.appearsAfter`, so a version that lands at once never shows it.
    private func fadeIn() {
        let now = Date()
        let lit = holding.opacity(at: now)
        alphaValue = CGFloat(lit)
        guard lit < 1 else { return }
        let delay = holding.delay(at: now)
        let left = (1 - lit) * CleanHolding.fadeIn
        DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in
            NSAnimationContext.runAnimationGroup { context in
                context.duration = left
                context.timingFunction = CAMediaTimingFunction(name: .easeOut)
                self?.animator().alphaValue = 1
            }
        }
    }

    private func paint() {
        effectiveAppearance.performAsCurrentDrawingAppearance {
            let ink = holding.isTidying ? MacTheme.Color.mark : MacTheme.Color.label
            let base = ink.withAlphaComponent(CGFloat(holding.baseAlpha)).cgColor
            let peak = ink.withAlphaComponent(CGFloat(holding.lightAlpha))
            let colors = [peak.withAlphaComponent(0).cgColor, peak.cgColor, peak.withAlphaComponent(0).cgColor]
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            for (line, light) in zip(bars, lights) {
                line.backgroundColor = base
                light.colors = colors
            }
            CATransaction.commit()
        }
    }

    /// Lays each line's pass of light at the phase the clock says it is at, or leaves the ghost
    /// still for a reader who asked for less motion.
    private func run() {
        let still = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        let now = Date()
        let media = CACurrentMediaTime()
        for (index, light) in lights.enumerated() {
            let line = bars[index].bounds
            let band = max(24, line.width * CGFloat(CleanHolding.sweepBand))
            light.removeAllAnimations()
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            light.bounds = CGRect(x: 0, y: 0, width: band, height: line.height)
            light.position = CGPoint(x: -band, y: line.midY)
            light.isHidden = still
            CATransaction.commit()
            guard !still else { continue }
            let slide = CABasicAnimation(keyPath: "position.x")
            slide.fromValue = CGFloat(CleanHolding.sweepCentre(0)) * line.width
            slide.toValue = CGFloat(CleanHolding.sweepCentre(1)) * line.width
            slide.duration = CleanHolding.sweepPeriod
            slide.repeatCount = .infinity
            slide.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
            slide.beginTime = media - holding.sweepPhase(line: index, at: now) * CleanHolding.sweepPeriod
            slide.isRemovedOnCompletion = false
            light.add(slide, forKey: "sweep")
        }
    }
}
