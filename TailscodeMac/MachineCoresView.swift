import AppKit
import CodingAgentKit
import TailscodeCore

/// A server's cores in its section of the servers window, drawn the way every client draws them
/// (`MachineCoresReading`): one bar per core, fast first, as tall as it measured, in the accent
/// where agents may run; the switch that leaves the fast ones free; the measured sentence and
/// Measure. Hidden until the machine says it can leave cores free.
@MainActor
final class MachineCoresView: NSView {
    private let backend: any CoreYieldingBackend
    private let toggle = NSSwitch()
    private let bars = MachineCoreBarsView()
    private let fastLabel = RowKit.label("", font: MacTheme.Ramp.font(.panelFootnote), color: MacTheme.Color.secondaryLabel)
    private let efficientLabel = RowKit.label("", font: MacTheme.Ramp.font(.panelFootnote), color: MacTheme.Color.secondaryLabel)
    private let detailLabel = RowKit.wrapping("", font: MacTheme.Ramp.font(.panelFootnote), color: MacTheme.Color.secondaryLabel)
    private let measurementLabel = RowKit.wrapping("", font: MacTheme.Ramp.font(.panelFootnote), color: MacTheme.Color.secondaryLabel)
    private let measureButton = NSButton(title: Localized.text("Measure"), target: nil, action: nil)
    private var cores: MachineCores?
    private var measuring = false
    private var failed = false
    private var loaded = false

    init(backend: any CoreYieldingBackend) {
        self.backend = backend
        super.init(frame: .zero)
        translatesAutoresizingMaskIntoConstraints = false
        isHidden = true

        let title = MacDialogs.sectionHeader(MachineCoresReading.title)
        let toggleLabel = RowKit.label(
            MachineCoresReading.toggle, font: MacTheme.Ramp.font(.panelLabel), color: MacTheme.Color.label)
        toggle.target = self
        toggle.action = #selector(toggled)
        toggle.setAccessibilityLabel(MachineCoresReading.toggle)
        let header = NSStackView(views: [toggleLabel, RowKit.spacer(), toggle])
        header.orientation = .horizontal
        header.spacing = MacTheme.Spacing.s

        bars.heightAnchor.constraint(equalToConstant: 44).isActive = true
        efficientLabel.alignment = .right
        let groups = NSStackView(views: [fastLabel, RowKit.spacer(), efficientLabel])
        groups.orientation = .horizontal

        measureButton.bezelStyle = .inline
        measureButton.target = self
        measureButton.action = #selector(measure)
        measureButton.setContentHuggingPriority(.required, for: .horizontal)
        let footer = NSStackView(views: [measurementLabel, measureButton])
        footer.orientation = .horizontal
        footer.alignment = .centerY
        footer.spacing = MacTheme.Spacing.s

        let column = NSStackView(views: [title, header, bars, groups, detailLabel, footer])
        column.orientation = .vertical
        column.alignment = .leading
        column.spacing = MacTheme.Spacing.s
        column.setCustomSpacing(MacTheme.Spacing.xs, after: bars)
        column.translatesAutoresizingMaskIntoConstraints = false
        addSubview(column)
        NSLayoutConstraint.activate([
            column.leadingAnchor.constraint(equalTo: leadingAnchor),
            column.trailingAnchor.constraint(equalTo: trailingAnchor),
            column.topAnchor.constraint(equalTo: topAnchor),
            column.bottomAnchor.constraint(equalTo: bottomAnchor),
            widthAnchor.constraint(greaterThanOrEqualToConstant: 320),
        ])
        for row in [header, bars, groups, detailLabel, footer] {
            row.widthAnchor.constraint(equalTo: column.widthAnchor).isActive = true
        }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        guard window != nil, !loaded else { return }
        loaded = true
        Task { [weak self] in
            guard let self else { return }
            let cores = try? await self.backend.machineCores()
            self.apply(cores)
        }
    }

    private func apply(_ cores: MachineCores?) {
        if let cores { self.cores = cores }
        guard let cores = self.cores, MachineCoresReading.isShown(cores) else {
            isHidden = true
            return
        }
        isHidden = false
        toggle.state = cores.yielding ? .on : .off
        fastLabel.stringValue = MachineCoresReading.groupLabel(efficient: false, cores)
        efficientLabel.stringValue = MachineCoresReading.groupLabel(efficient: true, cores)
        detailLabel.stringValue = MachineCoresReading.detail(cores)
        measurementLabel.stringValue = failed ? MachineCoresReading.failed : MachineCoresReading.measurement(cores)
        measurementLabel.textColor = failed ? MacTheme.Color.warning : MacTheme.Color.secondaryLabel
        measureButton.title = measuring ? MachineCoresReading.measuring : MachineCoresReading.measure(cores)
        measureButton.isEnabled = !measuring
        bars.apply(MachineCoresReading.bars(cores), measuredAt: cores.probe?.at, scanning: measuring)
        bars.setAccessibilityLabel(MachineCoresReading.accessibility(cores))
    }

    @objc private func toggled() {
        let enabled = toggle.state == .on
        Task { [weak self] in
            guard let self else { return }
            let updated = try? await self.backend.setCoreYield(enabled)
            self.failed = updated == nil
            self.apply(updated)
        }
    }

    @objc private func measure() {
        guard !measuring else { return }
        measuring = true
        failed = false
        apply(nil)
        Task { [weak self] in
            guard let self else { return }
            let updated = try? await self.backend.probeCores()
            self.measuring = false
            self.failed = updated == nil
            self.apply(updated)
        }
    }
}

/// The bars themselves. While the machine measures, a light sweeps them at the pace it times
/// them; when the answer lands each grows to its height a moment after its neighbour.
@MainActor
final class MachineCoreBarsView: NSView {
    private var bars: [MachineCoresReading.Bar] = []
    private var shown: [Double] = []
    private var from: [Double] = []
    private var measuredAt: Date?
    private var growStart: CFTimeInterval?
    private var scanStart: CFTimeInterval?
    private var link: CADisplayLink?

    override var isFlipped: Bool { true }

    override init(frame: NSRect) {
        super.init(frame: frame)
        translatesAutoresizingMaskIntoConstraints = false
        setAccessibilityElement(true)
        setAccessibilityRole(.image)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    private static var reducedMotion: Bool { NSWorkspace.shared.accessibilityDisplayShouldReduceMotion }

    func apply(_ bars: [MachineCoresReading.Bar], measuredAt: Date?, scanning: Bool) {
        let landed = measuredAt != nil && measuredAt != self.measuredAt
        self.bars = bars
        if shown.count != bars.count { shown = bars.map { _ in MachineCoresReading.unmeasuredHeight } }
        if landed && !Self.reducedMotion {
            from = shown
            growStart = CACurrentMediaTime()
        } else if growStart == nil {
            shown = bars.map(\.height)
        }
        self.measuredAt = measuredAt
        scanStart = scanning && !Self.reducedMotion ? (scanStart ?? CACurrentMediaTime()) : nil
        if growStart != nil || scanStart != nil { startLink() }
        needsDisplay = true
    }

    private func startLink() {
        guard link == nil, window != nil else { return }
        let link = displayLink(target: self, selector: #selector(step(_:)))
        link.runAtActivityTempo()
        link.add(to: .main, forMode: .common)
        self.link = link
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if window == nil {
            link?.invalidate()
            link = nil
        } else if growStart != nil || scanStart != nil {
            startLink()
        }
    }

    @objc private func step(_ link: CADisplayLink) {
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
            self.link?.invalidate()
            self.link = nil
        }
        needsDisplay = true
    }

    private static func seconds(_ duration: Duration) -> Double {
        Double(duration.components.seconds) + Double(duration.components.attoseconds) / 1e18
    }

    override func draw(_ dirtyRect: NSRect) {
        guard !bars.isEmpty, let context = NSGraphicsContext.current?.cgContext else { return }
        let gaps = bars.dropFirst().reduce(CGFloat(0)) { $0 + ($1.startsKind ? 12 : $1.startsCore ? 4 : 2) }
        let width = max(2, (bounds.width - gaps) / CGFloat(bars.count))
        let radius = min(3, width / 2)
        let height = bounds.height
        let scanning = scanStart.map {
            Int((CACurrentMediaTime() - $0) / Self.seconds(MachineCoresReading.scanStep)) % bars.count
        }
        var x: CGFloat = 0
        for (index, bar) in bars.enumerated() {
            if index > 0 { x += bar.startsKind ? 12 : bar.startsCore ? 4 : 2 }
            context.setFillColor(MacTheme.Color.label.withAlphaComponent(0.06).cgColor)
            context.addPath(CGPath(roundedRect: CGRect(x: x, y: 0, width: width, height: height), cornerWidth: radius, cornerHeight: radius, transform: nil))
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
            let color = bar.isAgents || scanning != nil ? MacTheme.Color.accent : MacTheme.Color.secondaryLabel
            context.setFillColor(color.withAlphaComponent(alpha).cgColor)
            let barHeight = max(radius * 2, CGFloat(level) * height)
            context.addPath(
                CGPath(
                    roundedRect: CGRect(x: x, y: height - barHeight, width: width, height: barHeight),
                    cornerWidth: radius, cornerHeight: radius, transform: nil))
            context.fillPath()
            x += width
        }
    }
}
