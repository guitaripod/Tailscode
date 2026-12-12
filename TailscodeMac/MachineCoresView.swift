import AppKit
import CodingAgentKit
import TailscodeCore

/// A server's cores in its section of the servers window, drawn the way every client draws them
/// (`MachineCoresReading`): one bar per core, fast first, as tall as it measured, in the accent
/// where agents may run; the switch that leaves the fast ones free and how many of them agents may
/// still borrow; the switch that hands every core back while the person is away, with how long
/// counts as away and whether a lock or a screen held awake counts; the measured sentence and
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
    private let lendSection = NSStackView()
    private let lendPopup = NSPopUpButton(frame: .zero, pullsDown: false)
    private let lendDetail = RowKit.wrapping("", font: MacTheme.Ramp.font(.panelFootnote), color: MacTheme.Color.secondaryLabel)
    private var lendChoices: [Int] = []
    private let awaySection = NSStackView()
    private let awayToggle = NSSwitch()
    private let awayChoices = NSStackView()
    private let awayAfter = NSPopUpButton(frame: .zero, pullsDown: false)
    private var afterChoices: [Int] = []
    private let lockRow = NSStackView()
    private let lockToggle = NSSwitch()
    private let holdsRow = NSStackView()
    private let holdsToggle = NSSwitch()
    private let holdsFixed = RowKit.wrapping("", font: MacTheme.Ramp.font(.panelFootnote), color: MacTheme.Color.secondaryLabel)
    private let awayDetail = RowKit.wrapping("", font: MacTheme.Ramp.font(.panelFootnote), color: MacTheme.Color.secondaryLabel)
    private let awayStatus = RowKit.wrapping("", font: MacTheme.Ramp.font(.panelFootnote), color: MacTheme.Color.secondaryLabel)
    private let gameSection = NSStackView()
    private let gameToggle = NSSwitch()
    private let gameStatus = RowKit.wrapping("", font: MacTheme.Ramp.font(.panelFootnote), color: MacTheme.Color.accent)
    private var measuredOnce = false
    private var follow: Task<Void, Never>?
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

        buildLend()
        buildAway()
        buildGame()
        let column = NSStackView(
            views: [title, header, bars, groups, detailLabel, lendSection, awaySection, gameSection, footer])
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
        column.setCustomSpacing(MacTheme.Spacing.m, after: detailLabel)
        column.setCustomSpacing(MacTheme.Spacing.m, after: lendSection)
        column.setCustomSpacing(MacTheme.Spacing.m, after: awaySection)
        column.setCustomSpacing(MacTheme.Spacing.m, after: gameSection)
        for row in [header, bars, groups, detailLabel, lendSection, awaySection, gameSection, footer] {
            row.widthAnchor.constraint(equalTo: column.widthAnchor).isActive = true
        }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    /// How many fast cores agents may borrow while the person is here, counted from the last.
    private func buildLend() {
        let label = RowKit.label(
            MachineCoresReading.lendTitle, font: MacTheme.Ramp.font(.panelLabel), color: MacTheme.Color.label)
        lendPopup.target = self
        lendPopup.action = #selector(lendChosen)
        lendPopup.controlSize = .small
        lendPopup.setAccessibilityLabel(MachineCoresReading.lendTitle)
        let row = NSStackView(views: [label, RowKit.spacer(), lendPopup])
        row.orientation = .horizontal
        row.spacing = MacTheme.Spacing.s
        lendSection.orientation = .vertical
        lendSection.alignment = .leading
        lendSection.spacing = MacTheme.Spacing.xs
        for view in [row, lendDetail] {
            lendSection.addArrangedSubview(view)
            view.widthAnchor.constraint(equalTo: lendSection.widthAnchor).isActive = true
        }
        lendSection.isHidden = true
    }

    /// The second switch under the first: its words, the live line that says when agents have
    /// every core, and under it, while it is on, how long counts as away and what else does.
    private func buildAway() {
        let label = RowKit.label(
            MachineCoresReading.awayToggle, font: MacTheme.Ramp.font(.panelLabel), color: MacTheme.Color.label)
        awayToggle.target = self
        awayToggle.action = #selector(awayToggled)
        awayToggle.setAccessibilityLabel(MachineCoresReading.awayToggle)
        let row = NSStackView(views: [label, RowKit.spacer(), awayToggle])
        row.orientation = .horizontal
        row.spacing = MacTheme.Spacing.s

        awayAfter.target = self
        awayAfter.action = #selector(awayAfterChosen)
        awayAfter.controlSize = .small
        awayAfter.setAccessibilityLabel(MachineCoresReading.awayAfterTitle)
        let afterRow = choiceRow(MachineCoresReading.awayAfterTitle, control: awayAfter)
        fill(lockRow, MachineCoresReading.lockToggle, control: lockToggle, action: #selector(lockToggled))
        fill(holdsRow, MachineCoresReading.holdsToggle, control: holdsToggle, action: #selector(holdsToggled))
        holdsFixed.stringValue = MachineCoresReading.holdsFixed
        awayChoices.orientation = .vertical
        awayChoices.alignment = .leading
        awayChoices.spacing = MacTheme.Spacing.s
        awayChoices.edgeInsets = NSEdgeInsets(top: MacTheme.Spacing.xs, left: MacTheme.Spacing.m, bottom: 0, right: 0)
        for view in [afterRow, lockRow, holdsRow, holdsFixed] {
            awayChoices.addArrangedSubview(view)
            view.widthAnchor.constraint(equalTo: awayChoices.widthAnchor, constant: -MacTheme.Spacing.m).isActive = true
        }

        awaySection.orientation = .vertical
        awaySection.alignment = .leading
        awaySection.spacing = MacTheme.Spacing.xs
        for view in [row, awayDetail, awayStatus, awayChoices] {
            awaySection.addArrangedSubview(view)
            view.widthAnchor.constraint(equalTo: awaySection.widthAnchor).isActive = true
        }
        awaySection.isHidden = true
    }

    /// Game mode under both switches: its own switch, what it does, and the live line naming the
    /// game while one runs.
    private func buildGame() {
        let label = RowKit.label(
            MachineCoresReading.gameToggle, font: MacTheme.Ramp.font(.panelLabel), color: MacTheme.Color.label)
        gameToggle.target = self
        gameToggle.action = #selector(gameToggled)
        gameToggle.setAccessibilityLabel(MachineCoresReading.gameToggle)
        let row = NSStackView(views: [label, RowKit.spacer(), gameToggle])
        row.orientation = .horizontal
        row.spacing = MacTheme.Spacing.s
        let detail = RowKit.wrapping(
            MachineCoresReading.gameDetail, font: MacTheme.Ramp.font(.panelFootnote), color: MacTheme.Color.secondaryLabel)
        gameSection.orientation = .vertical
        gameSection.alignment = .leading
        gameSection.spacing = MacTheme.Spacing.xs
        for view in [row, detail, gameStatus] {
            gameSection.addArrangedSubview(view)
            view.widthAnchor.constraint(equalTo: gameSection.widthAnchor).isActive = true
        }
        gameSection.isHidden = true
    }

    private func applyGame(_ cores: MachineCores) {
        let shown = MachineCoresReading.showsGame(cores)
        gameSection.isHidden = !shown
        guard shown, let game = cores.game else { return }
        gameToggle.state = game.enabled ? .on : .off
        let status = MachineCoresReading.gameStatus(cores)
        gameStatus.stringValue = status ?? ""
        gameStatus.isHidden = status == nil
    }

    @objc private func gameToggled() {
        let enabled = gameToggle.state == .on
        Task { [weak self] in
            guard let self else { return }
            let updated = try? await self.backend.setCoreGame(enabled)
            self.failed = updated == nil
            self.apply(updated)
        }
    }

    private func choiceRow(_ title: String, control: NSView) -> NSStackView {
        let label = RowKit.label(title, font: MacTheme.Ramp.font(.panelLabel), color: MacTheme.Color.label)
        let row = NSStackView(views: [label, RowKit.spacer(), control])
        row.orientation = .horizontal
        row.spacing = MacTheme.Spacing.s
        return row
    }

    private func fill(_ row: NSStackView, _ title: String, control: NSSwitch, action: Selector) {
        control.target = self
        control.action = action
        control.controlSize = .small
        control.setAccessibilityLabel(title)
        let label = RowKit.label(title, font: MacTheme.Ramp.font(.panelLabel), color: MacTheme.Color.label)
        for view in [label, RowKit.spacer(), control] { row.addArrangedSubview(view) }
        row.orientation = .horizontal
        row.spacing = MacTheme.Spacing.s
    }

    private func applyLend(_ cores: MachineCores) {
        let shown = MachineCoresReading.showsLend(cores)
        lendSection.isHidden = !shown
        guard shown else { return }
        let choices = MachineCoresReading.lendChoices(cores)
        if choices != lendChoices {
            lendChoices = choices
            lendPopup.removeAllItems()
            lendPopup.addItems(withTitles: choices.map(MachineCoresReading.lendLabel))
        }
        lendPopup.selectItem(at: choices.firstIndex(of: cores.lend ?? 0) ?? 0)
        lendDetail.stringValue = MachineCoresReading.lendDetail(cores)
    }

    @objc private func lendChosen() {
        let index = lendPopup.indexOfSelectedItem
        guard lendChoices.indices.contains(index) else { return }
        let count = lendChoices[index]
        Task { [weak self] in
            guard let self else { return }
            let updated = try? await self.backend.setCoreLend(count)
            self.failed = updated == nil
            self.apply(updated)
        }
    }

    private func applyAway(_ cores: MachineCores) {
        let shown = MachineCoresReading.showsAway(cores)
        awaySection.isHidden = !shown
        guard shown, let away = cores.away else { return }
        awayToggle.state = away.enabled ? .on : .off
        let choices = MachineCoresReading.afterChoices(cores)
        if choices != afterChoices {
            afterChoices = choices
            awayAfter.removeAllItems()
            awayAfter.addItems(withTitles: choices.map(MachineCoresReading.afterLabel))
        }
        let nearest = choices.min { abs($0 - away.after) < abs($1 - away.after) } ?? away.after
        awayAfter.selectItem(at: choices.firstIndex(of: nearest) ?? 0)
        awayChoices.isHidden = !away.enabled
        let choosing = MachineCoresReading.showsAwayChoices(cores)
        lockRow.isHidden = !choosing
        holdsRow.isHidden = !choosing
        lockToggle.state = away.countsLock ? .on : .off
        holdsToggle.state = away.countsHolds ? .on : .off
        let adjustable = MachineCoresReading.holdsAdjustable(cores)
        holdsToggle.isEnabled = adjustable
        holdsFixed.isHidden = !choosing || adjustable
        awayDetail.stringValue = MachineCoresReading.awayDetail(cores)
        let status = MachineCoresReading.awayStatus(cores)
        awayStatus.stringValue = status ?? ""
        awayStatus.isHidden = status == nil
        awayStatus.textColor = away.isAway ? MacTheme.Color.accent : MacTheme.Color.secondaryLabel
    }

    @objc private func awayToggled() {
        sendAway(enabled: awayToggle.state == .on)
    }

    @objc private func awayAfterChosen() {
        let index = awayAfter.indexOfSelectedItem
        guard afterChoices.indices.contains(index) else { return }
        sendAway(after: afterChoices[index])
    }

    @objc private func lockToggled() {
        sendAway(onLock: lockToggle.state == .on)
    }

    @objc private func holdsToggled() {
        sendAway(holds: holdsToggle.state == .on)
    }

    private func sendAway(enabled: Bool? = nil, after: Int? = nil, onLock: Bool? = nil, holds: Bool? = nil) {
        Task { [weak self] in
            guard let self else { return }
            let updated = try? await self.backend.setCoreAway(
                enabled: enabled, after: after, onLock: onLock, holds: holds)
            self.failed = updated == nil
            self.apply(updated)
        }
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        guard window != nil else {
            follow?.cancel()
            follow = nil
            return
        }
        startFollowing()
        guard !loaded else { return }
        loaded = true
        Task { [weak self] in
            guard let self else { return }
            let cores = try? await self.backend.machineCores()
            self.apply(cores)
        }
    }

    /// While the window is open and something can change on the machine by itself (the person
    /// stepping away, a game starting or ending), asks again every few seconds, so it shows up as
    /// it happens.
    private func startFollowing() {
        guard follow == nil else { return }
        follow = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: MachineCoresReading.awayRefresh)
                guard let self, !Task.isCancelled else { return }
                guard let cores = self.cores, MachineCoresReading.follows(cores), !self.measuring
                else { continue }
                guard let updated = try? await self.backend.machineCores(), updated != cores else { continue }
                self.apply(updated)
            }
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
        applyLend(cores)
        applyAway(cores)
        applyGame(cores)
        if MachineCoresReading.measuresOnFirstLook(cores), !measuredOnce, !measuring {
            measuredOnce = true
            measure()
        }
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
