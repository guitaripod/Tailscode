import TailscodeCore
import UIKit

/// A reply Clean holds until it is tidied, drawn where its words will land: one quiet line counting
/// the words held, over ghost lines the length the tidied version will read, a soft light crossing
/// them line by line. The light is neutral while the agent writes and takes the model's ink once a
/// model tidies. Every motion is read from the clock against `CleanHolding.since`, so the row a
/// streamed token reconfigures carries on where it was instead of starting again.
final class CleanHoldingCell: UICollectionViewCell, RowGapCell {
    static let reuseID = "CleanHoldingCell"

    private let column = UIView()
    private let caption = UILabel()
    private let ghost = CleanGhostView()
    private var top: NSLayoutConstraint!
    private var ghostHeight: NSLayoutConstraint!
    private var shown: CleanHolding?

    override init(frame: CGRect) {
        super.init(frame: frame)
        build()
        NotificationCenter.default.addObserver(
            self, selector: #selector(retune), name: UIAccessibility.reduceMotionStatusDidChangeNotification,
            object: nil)
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    var gapAbove: CGFloat = 0 {
        didSet { top.constant = gapAbove }
    }

    private func build() {
        column.translatesAutoresizingMaskIntoConstraints = false
        contentView.addSubview(column)
        caption.font = Theme.Ramp.font(.rowMeta).monospacedDigits()
        caption.adjustsFontForContentSizeCategory = true
        caption.numberOfLines = 1
        caption.lineBreakMode = .byTruncatingTail
        caption.translatesAutoresizingMaskIntoConstraints = false
        ghost.translatesAutoresizingMaskIntoConstraints = false
        column.addSubview(caption)
        column.addSubview(ghost)
        let inset = Theme.Spacing.s * 2
        top = column.topAnchor.constraint(equalTo: contentView.topAnchor)
        ghostHeight = ghost.heightAnchor.constraint(equalToConstant: 0)
        NSLayoutConstraint.activate([
            top,
            column.leadingAnchor.constraint(equalTo: contentView.leadingAnchor, constant: inset),
            column.trailingAnchor.constraint(equalTo: contentView.trailingAnchor, constant: -inset),
            column.bottomAnchor.constraint(equalTo: contentView.bottomAnchor),
            caption.topAnchor.constraint(equalTo: column.topAnchor),
            caption.leadingAnchor.constraint(equalTo: column.leadingAnchor),
            caption.trailingAnchor.constraint(lessThanOrEqualTo: column.trailingAnchor),
            ghost.topAnchor.constraint(equalTo: caption.bottomAnchor, constant: Theme.Spacing.xs),
            ghost.leadingAnchor.constraint(equalTo: column.leadingAnchor),
            ghost.trailingAnchor.constraint(equalTo: column.trailingAnchor),
            ghost.bottomAnchor.constraint(equalTo: column.bottomAnchor),
            ghostHeight,
        ])
        isAccessibilityElement = true
        accessibilityTraits = [.staticText, .updatesFrequently]
    }

    override func prepareForReuse() {
        super.prepareForReuse()
        column.layer.removeAllAnimations()
        shown = nil
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        window == nil ? ghost.stop() : ghost.run()
    }

    @objc private func retune() {
        guard window != nil else { return }
        ghost.run()
    }

    func configure(_ holding: CleanHolding) {
        let before = shown
        shown = holding
        if before?.phase != holding.phase, before?.key == holding.key {
            UIView.transition(with: caption, duration: 0.3, options: [.transitionCrossDissolve]) {
                self.paintCaption(holding)
            }
        } else {
            paintCaption(holding)
        }
        accessibilityLabel = holding.spoken
        let font = Theme.Ramp.font(.answer)
        let step = (font.lineHeight * CGFloat(Typography.spec(.answer).lineHeight)).rounded()
        ghostHeight.constant = step * CGFloat(holding.lineWidths.count)
        ghost.show(holding, step: step, bar: font.xHeight.rounded())
        guard before?.key != holding.key else { return }
        fadeIn(holding)
    }

    private func paintCaption(_ holding: CleanHolding) {
        caption.text = holding.line
        caption.textColor = holding.isTidying ? Theme.Color.special : Theme.Color.tertiaryLabel
    }

    /// Lights the row from where its fade stands now: nothing until the hold has lasted
    /// `CleanHolding.appearsAfter`, so a version that lands at once never shows it.
    private func fadeIn(_ holding: CleanHolding) {
        column.layer.removeAllAnimations()
        let now = Date()
        let lit = holding.opacity(at: now)
        column.alpha = CGFloat(lit)
        guard lit < 1 else { return }
        let left = (1 - lit) * CleanHolding.fadeIn
        UIView.animate(
            withDuration: left, delay: holding.delay(at: now), options: [.curveEaseOut, .allowUserInteraction]
        ) {
            self.column.alpha = 1
        }
    }
}

/// The ghost of a held reply: one capsule per line it will take, each crossed by a pass of light
/// that lags the line above it, so the light runs down the reply as it will be read.
final class CleanGhostView: UIView {
    private var bars: [UIView] = []
    private var lights: [CAGradientLayer] = []
    private var holding: CleanHolding?
    private var step: CGFloat = 0
    private var bar: CGFloat = 0
    private var laidWidth: CGFloat = 0

    override init(frame: CGRect) {
        super.init(frame: frame)
        isUserInteractionEnabled = false
        isAccessibilityElement = false
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    func show(_ holding: CleanHolding, step: CGFloat, bar: CGFloat) {
        let previous = self.holding
        self.holding = holding
        self.step = step
        self.bar = bar
        let widths = holding.lineWidths
        while bars.count < widths.count { grow(fading: previous?.key == holding.key) }
        while bars.count > widths.count {
            bars.removeLast().removeFromSuperview()
            lights.removeLast()
        }
        paint(holding)
        let restarted = previous?.key != holding.key || previous?.phase != holding.phase
        setNeedsLayout()
        if restarted { laidWidth = 0 }
    }

    private func grow(fading: Bool) {
        let line = UIView()
        line.clipsToBounds = true
        line.layer.cornerCurve = .continuous
        let light = CAGradientLayer()
        light.startPoint = CGPoint(x: 0, y: 0.5)
        light.endPoint = CGPoint(x: 1, y: 0.5)
        line.layer.addSublayer(light)
        addSubview(line)
        bars.append(line)
        lights.append(light)
        laidWidth = 0
        guard fading else { return }
        line.alpha = 0
        UIView.animate(withDuration: 0.35, delay: 0, options: [.curveEaseOut]) { line.alpha = 1 }
    }

    private func paint(_ holding: CleanHolding) {
        let ink = (holding.isTidying ? Theme.Color.special : Theme.Color.label).resolvedColor(with: traitCollection)
        let base = ink.withAlphaComponent(CGFloat(holding.baseAlpha))
        let peak = ink.withAlphaComponent(CGFloat(holding.lightAlpha))
        for (line, light) in zip(bars, lights) {
            line.backgroundColor = base
            light.colors = [peak.withAlphaComponent(0).cgColor, peak.cgColor, peak.withAlphaComponent(0).cgColor]
        }
    }

    override func traitCollectionDidChange(_ previous: UITraitCollection?) {
        super.traitCollectionDidChange(previous)
        if let holding { paint(holding) }
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        guard let holding else { return }
        let widths = holding.lineWidths
        for (index, line) in bars.enumerated() where index < widths.count {
            let width = (bounds.width * CGFloat(widths[index])).rounded()
            line.frame = CGRect(x: 0, y: CGFloat(index) * step + (step - bar) / 2, width: width, height: bar)
            line.layer.cornerRadius = bar / 2
        }
        guard laidWidth != bounds.width else { return }
        laidWidth = bounds.width
        run()
    }

    /// Lays each line's pass of light at the phase the clock says it is at, or leaves the ghost
    /// still for a reader who asked for less motion.
    func run() {
        guard let holding, window != nil else { return }
        let still = UIAccessibility.isReduceMotionEnabled
        let now = Date()
        let media = CACurrentMediaTime()
        for (index, light) in lights.enumerated() where index < bars.count {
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

    func stop() {
        for light in lights { light.removeAllAnimations() }
        laidWidth = 0
    }
}
