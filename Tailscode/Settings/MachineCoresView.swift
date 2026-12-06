import CodingAgentKit
import TailscodeCore
import UIKit

/// A server's cores, drawn the way every client draws them (`MachineCoresReading`): one bar per
/// core, fast first, as tall as it measured, in the accent where agents may run; the switch that
/// leaves the fast ones free; the measured sentence and Measure.
@MainActor
final class MachineCoresView: UIStackView {
    var onToggle: ((Bool) -> Void)?
    var onMeasure: (() -> Void)?
    var onAway: ((Bool?, Int?) -> Void)?

    private let toggle = UISwitch()
    private let bars = MachineCoreBarsView()
    private let fastLabel = UILabel()
    private let efficientLabel = UILabel()
    private let detailLabel = UILabel()
    private let measurementLabel = UILabel()
    private let measureButton = UIButton(configuration: .gray())
    private let awaySection = UIStackView()
    private let awayToggle = UISwitch()
    private let awayAfter = UIButton(configuration: .gray())
    private let awayDetail = UILabel()
    private let awayStatus = UILabel()

    override init(frame: CGRect) {
        super.init(frame: frame)
        axis = .vertical
        spacing = Theme.Spacing.s

        let toggleLabel = UILabel()
        toggleLabel.text = MachineCoresReading.toggle
        toggleLabel.font = Theme.Ramp.font(.cardTitle)
        toggleLabel.textColor = Theme.Color.label
        toggleLabel.numberOfLines = 0
        toggle.onTintColor = Theme.Color.accent
        toggle.accessibilityLabel = MachineCoresReading.toggle
        toggle.addAction(UIAction { [weak self] _ in self?.toggled() }, for: .valueChanged)
        toggle.setContentHuggingPriority(.required, for: .horizontal)
        let header = UIStackView(arrangedSubviews: [toggleLabel, toggle])
        header.alignment = .center
        header.spacing = Theme.Spacing.s
        addArrangedSubview(header)

        bars.heightAnchor.constraint(equalToConstant: 48).isActive = true
        addArrangedSubview(bars)
        setCustomSpacing(Theme.Spacing.xs, after: bars)

        for label in [fastLabel, efficientLabel, detailLabel, measurementLabel] {
            label.font = Theme.Ramp.font(.panelFootnote)
            label.textColor = Theme.Color.secondaryLabel
            label.adjustsFontForContentSizeCategory = true
        }
        efficientLabel.textAlignment = .right
        fastLabel.numberOfLines = 0
        efficientLabel.numberOfLines = 0
        let groups = UIStackView(arrangedSubviews: [fastLabel, efficientLabel])
        groups.distribution = .fillEqually
        groups.alignment = .top
        groups.spacing = Theme.Spacing.s
        addArrangedSubview(groups)

        detailLabel.font = Theme.Ramp.font(.panelDetail)
        detailLabel.numberOfLines = 0
        addArrangedSubview(detailLabel)
        buildAway()

        measurementLabel.numberOfLines = 0
        measureButton.configuration?.cornerStyle = .capsule
        measureButton.addAction(UIAction { [weak self] _ in self?.onMeasure?() }, for: .touchUpInside)
        measureButton.setContentHuggingPriority(.required, for: .horizontal)
        measureButton.setContentCompressionResistancePriority(.required, for: .horizontal)
        let footer = UIStackView(arrangedSubviews: [measurementLabel, measureButton])
        footer.alignment = .center
        footer.spacing = Theme.Spacing.s
        addArrangedSubview(footer)
    }

    @available(*, unavailable) required init(coder: NSCoder) { fatalError() }

    /// The second switch under the first: its words, how long counts as away in a menu, and the
    /// live line that says when agents have every core.
    private func buildAway() {
        setCustomSpacing(Theme.Spacing.m, after: detailLabel)
        let label = UILabel()
        label.text = MachineCoresReading.awayToggle
        label.font = Theme.Ramp.font(.cardTitle)
        label.textColor = Theme.Color.label
        label.numberOfLines = 0
        label.adjustsFontForContentSizeCategory = true
        awayToggle.onTintColor = Theme.Color.accent
        awayToggle.accessibilityLabel = MachineCoresReading.awayToggle
        awayToggle.setContentHuggingPriority(.required, for: .horizontal)
        awayToggle.addAction(
            UIAction { [weak self] _ in
                guard let self else { return }
                Theme.Haptics.tap()
                self.onAway?(self.awayToggle.isOn, nil)
            }, for: .valueChanged)
        awayAfter.configuration?.cornerStyle = .capsule
        awayAfter.showsMenuAsPrimaryAction = true
        awayAfter.accessibilityLabel = MachineCoresReading.awayAfterTitle
        awayAfter.setContentHuggingPriority(.required, for: .horizontal)
        awayAfter.setContentCompressionResistancePriority(.required, for: .horizontal)
        let row = UIStackView(arrangedSubviews: [label, awayAfter, awayToggle])
        row.alignment = .center
        row.spacing = Theme.Spacing.s
        for line in [awayDetail, awayStatus] {
            line.font = Theme.Ramp.font(.panelFootnote)
            line.numberOfLines = 0
            line.adjustsFontForContentSizeCategory = true
        }
        awayDetail.textColor = Theme.Color.secondaryLabel
        awaySection.axis = .vertical
        awaySection.spacing = Theme.Spacing.xs
        awaySection.addArrangedSubview(row)
        awaySection.addArrangedSubview(awayDetail)
        awaySection.addArrangedSubview(awayStatus)
        awaySection.isHidden = true
        addArrangedSubview(awaySection)
        setCustomSpacing(Theme.Spacing.m, after: awaySection)
    }

    #if DEBUG
        /// Presses the second switch or picks a time the way a finger would: the switch sends its
        /// own value-changed event, the time goes through the same handler as its menu item.
        func debugPress(_ step: String) {
            let parts = step.split(separator: ":").map(String.init)
            guard parts.count == 2 else { return }
            switch parts[0] {
            case "away":
                awayToggle.setOn(parts[1] == "on", animated: true)
                awayToggle.sendActions(for: .valueChanged)
            case "after":
                if let seconds = Int(parts[1]) { onAway?(nil, seconds) }
            default:
                break
            }
        }
    #endif

    private func applyAway(_ cores: MachineCores) {
        let shown = MachineCoresReading.showsAway(cores)
        awaySection.isHidden = !shown
        guard shown, let away = cores.away else { return }
        awayToggle.setOn(away.enabled, animated: window != nil)
        awayAfter.configuration?.title = MachineCoresReading.afterLabel(away.after)
        awayAfter.isEnabled = away.enabled
        awayAfter.menu = UIMenu(
            title: MachineCoresReading.awayAfterTitle,
            children: MachineCoresReading.afterChoices.map { seconds in
                UIAction(
                    title: MachineCoresReading.afterLabel(seconds), state: seconds == away.after ? .on : .off
                ) { [weak self] _ in self?.onAway?(nil, seconds) }
            })
        awayDetail.text = MachineCoresReading.awayDetail(cores)
        let status = MachineCoresReading.awayStatus(cores)
        awayStatus.text = status
        awayStatus.isHidden = status == nil
        awayStatus.textColor = away.isAway ? Theme.Color.accent : Theme.Color.secondaryLabel
    }

    func apply(_ cores: MachineCores, measuring: Bool, failed: Bool) {
        toggle.setOn(cores.yielding, animated: window != nil)
        fastLabel.text = MachineCoresReading.groupLabel(efficient: false, cores)
        efficientLabel.text = MachineCoresReading.groupLabel(efficient: true, cores)
        detailLabel.text = MachineCoresReading.detail(cores)
        measurementLabel.text = failed ? MachineCoresReading.failed : MachineCoresReading.measurement(cores)
        measurementLabel.textColor = failed ? Theme.Color.warning : Theme.Color.secondaryLabel
        measureButton.configuration?.title = measuring ? MachineCoresReading.measuring : MachineCoresReading.measure(cores)
        measureButton.isEnabled = !measuring
        bars.apply(MachineCoresReading.bars(cores), measuredAt: cores.probe?.at, scanning: measuring)
        bars.accessibilityLabel = MachineCoresReading.accessibility(cores)
        applyAway(cores)
    }

    private func toggled() {
        Theme.Haptics.tap()
        onToggle?(toggle.isOn)
    }
}

/// The bars themselves. While the machine measures, a light sweeps them at the pace it times
/// them; when the answer lands each grows to its height a moment after its neighbour.
@MainActor
final class MachineCoreBarsView: UIView {
    private var bars: [MachineCoresReading.Bar] = []
    private var shown: [Double] = []
    private var from: [Double] = []
    private var measuredAt: Date?
    private var growStart: CFTimeInterval?
    private var scanStart: CFTimeInterval?
    private var link: CADisplayLink?

    override init(frame: CGRect) {
        super.init(frame: frame)
        isOpaque = false
        backgroundColor = .clear
        contentMode = .redraw
        isAccessibilityElement = true
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    func apply(_ bars: [MachineCoresReading.Bar], measuredAt: Date?, scanning: Bool) {
        let landed = measuredAt != nil && measuredAt != self.measuredAt
        self.bars = bars
        if shown.count != bars.count { shown = bars.map { _ in MachineCoresReading.unmeasuredHeight } }
        if landed && !UIAccessibility.isReduceMotionEnabled {
            from = shown
            growStart = CACurrentMediaTime()
        } else if growStart == nil {
            shown = bars.map(\.height)
        }
        self.measuredAt = measuredAt
        scanStart = scanning && !UIAccessibility.isReduceMotionEnabled ? (scanStart ?? CACurrentMediaTime()) : nil
        if growStart != nil || scanStart != nil { startLink() }
        setNeedsDisplay()
    }

    private func startLink() {
        guard link == nil else { return }
        let link = CADisplayLink(target: self, selector: #selector(step))
        link.preferredFrameRateRange = CAFrameRateRange(minimum: 30, maximum: 60, preferred: 60)
        link.add(to: .main, forMode: .common)
        self.link = link
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        if window == nil {
            link?.invalidate()
            link = nil
        } else if growStart != nil || scanStart != nil {
            startLink()
        }
    }

    @objc private func step() {
        if let growStart {
            let stagger = Self.seconds(MachineCoresReading.growStagger)
            let duration = Self.seconds(MachineCoresReading.growDuration)
            let now = CACurrentMediaTime()
            var done = true
            for index in bars.indices where index < from.count {
                let t = min(1, max(0, (now - growStart - Double(index) * stagger) / duration))
                if t < 1 { done = false }
                shown[index] = from[index] + (bars[index].height - from[index]) * (1 - pow(1 - t, 3))
            }
            if done { self.growStart = nil }
        }
        if growStart == nil && scanStart == nil {
            link?.invalidate()
            link = nil
        }
        setNeedsDisplay()
    }

    private static func seconds(_ duration: Duration) -> Double {
        Double(duration.components.seconds) + Double(duration.components.attoseconds) / 1e18
    }

    override func draw(_ rect: CGRect) {
        guard !bars.isEmpty, let context = UIGraphicsGetCurrentContext() else { return }
        let gaps = bars.dropFirst().reduce(CGFloat(0)) { $0 + ($1.startsKind ? 12 : $1.startsCore ? 4 : 2) }
        let width = max(2, (bounds.width - gaps) / CGFloat(bars.count))
        let radius = min(3, width / 2)
        let height = bounds.height
        let scanning = scanStart.map {
            Int((CACurrentMediaTime() - $0) / Self.seconds(MachineCoresReading.scanStep)) % bars.count
        }
        let accent = Theme.Color.accent
        let quiet = Theme.Color.secondaryLabel
        var x: CGFloat = 0
        for (index, bar) in bars.enumerated() {
            if index > 0 { x += bar.startsKind ? 12 : bar.startsCore ? 4 : 2 }
            context.setFillColor(Theme.Color.label.withAlphaComponent(0.06).cgColor)
            context.addPath(UIBezierPath(roundedRect: CGRect(x: x, y: 0, width: width, height: height), cornerRadius: radius).cgPath)
            context.fillPath()
            var level = index < shown.count ? shown[index] : bar.height
            var alpha: CGFloat = bar.isAgents ? (bar.measured ? 1 : 0.55) : 0.3
            if let scanning {
                let behind = (scanning - index + bars.count) % bars.count
                if behind < 3 {
                    let glow = 1 - Double(behind) / 3
                    level = max(level, 0.35 + 0.65 * glow)
                    alpha = max(alpha, glow)
                }
            }
            let color = bar.isAgents || scanning != nil ? accent : quiet
            context.setFillColor(color.withAlphaComponent(alpha).cgColor)
            let barHeight = max(radius * 2, CGFloat(level) * height)
            context.addPath(
                UIBezierPath(roundedRect: CGRect(x: x, y: height - barHeight, width: width, height: barHeight), cornerRadius: radius).cgPath)
            context.fillPath()
            x += width
        }
    }
}

final class MachineCoresCardCell: UICollectionViewListCell {
    let coresView = MachineCoresView()

    override init(frame: CGRect) {
        super.init(frame: frame)
        coresView.translatesAutoresizingMaskIntoConstraints = false
        contentView.addSubview(coresView)
        let margins = contentView.layoutMarginsGuide
        NSLayoutConstraint.activate([
            coresView.topAnchor.constraint(equalTo: margins.topAnchor, constant: Theme.Spacing.xs),
            coresView.bottomAnchor.constraint(equalTo: margins.bottomAnchor, constant: -Theme.Spacing.xs),
            coresView.leadingAnchor.constraint(equalTo: margins.leadingAnchor),
            coresView.trailingAnchor.constraint(equalTo: margins.trailingAnchor),
        ])
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }
}
