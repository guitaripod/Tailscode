import AppKit
import CodingAgentKit
import TailscodeCore

/// The month in numbers, in its own titled window: every connected Claude machine reports the
/// ledger it already holds, Core's `UsageAnalytics` merges them and generates every word, and
/// this window decides only how tall a bar is. The content is opaque canvas — prose never sits
/// on glass — and a server too old for the route is named at the foot rather than left a silent
/// hole in the numbers.
@MainActor
final class AnalyticsWindowController: NSWindowController {
    private let fetch: (UsageWindow) async -> UsageAnalytics?
    private let windowPicker = NSSegmentedControl(
        labels: UsageWindow.allCases.map(\.title), trackingMode: .selectOne, target: nil,
        action: nil)
    private let column = FillingStack()
    private let scroll = NSScrollView()
    private var analytics: UsageAnalytics?
    private var loading = false
    private var paintedDark = false
    /// The sharing picker points at the control that was pressed, not at the window it lives in —
    /// a menu that opens from the far edge of a resizable window reads as one that came from
    /// nowhere. The footer is rebuilt with every render, so the button is remembered rather than
    /// looked up.

    private static let chartHeight: CGFloat = 100
    private static let appNameWidth: CGFloat = 120
    private static let gridCellHeight: CGFloat = 16
    private static let gridFloor: CGFloat = 0.15
    private static let weekdayHeight: CGFloat = 56
    private static let weekdayBarWidth: CGFloat = 30
    private static let hourHeight: CGFloat = 32

    init(fetch: @escaping (UsageWindow) async -> UsageAnalytics?) {
        self.fetch = fetch
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 560, height: 760),
            styleMask: [.titled, .closable, .resizable], backing: .buffered, defer: false)
        window.title = UsageWindow.current.surfaceTitle
        window.isReleasedWhenClosed = false
        window.contentMinSize = NSSize(width: 440, height: 320)
        MacTheme.Chrome.adopt(window)
        super.init(window: window)
        let host = NSViewController(nibName: nil, bundle: nil)
        host.view = makeContent()
        window.contentViewController = host
        paintedDark = window.effectiveAppearance.isDark
        window.center()
        placed = window.rememberFrame(as: "TailscodeAnalytics")
        MacGuide.install(in: window) { .usage }
        windowPicker.selectedSegment =
            UsageWindow.allCases.firstIndex(of: UsageWindow.current) ?? 0
        windowPicker.target = self
        windowPicker.action = #selector(windowChanged)
        windowPicker.setContentHuggingPriority(.defaultLow, for: .horizontal)
        windowPicker.setAccessibilityLabel(Localized.text("How much time to show"))
        NotificationCenter.default.addObserver(
            self, selector: #selector(repaint), name: MacTheme.Chrome.didRepaint, object: nil)
        NotificationCenter.default.addObserver(
            self, selector: #selector(standingChanged), name: MacGameCenter.standingChanged,
            object: nil)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    /// The window opens at the size the surface was drawn for. Its content is a scroll view pinned
    /// to every edge and so has no height of its own to fit to, which leaves a window left to size
    /// itself sitting at `contentMinSize` — the hero fills it and the month's shape, which is the
    /// whole reason to open this, starts below the fold.
    func present() {
        if let window, !window.isVisible, !placed, let screen = window.screen ?? NSScreen.main {
            placed = true
            let room = screen.visibleFrame
            let size = NSSize(
                width: min(Self.openingSize.width, room.width - 80),
                height: min(Self.openingSize.height, room.height - 80))
            window.setFrame(
                NSRect(
                    x: room.midX - size.width / 2, y: room.midY - size.height / 2,
                    width: size.width, height: size.height),
                display: false)
        }
        showWindow(nil)
        window?.makeKeyAndOrderFront(nil)
        reload()
    }

    private static let openingSize = NSSize(width: 640, height: 820)

    /// Whether the window has a size somebody chose — a remembered one, or the one it opened at
    /// the first time. Only a window with neither is given the opening size.
    private var placed = false

    private func makeContent() -> NSView {
        column.spacing = MacTheme.Spacing.m
        column.edgeInsets = NSEdgeInsets(
            top: MacTheme.Spacing.l, left: MacTheme.Spacing.l, bottom: MacTheme.Spacing.l,
            right: MacTheme.Spacing.l)
        column.translatesAutoresizingMaskIntoConstraints = false

        let clip = RowKit.FlippedClip()
        clip.drawsBackground = false
        scroll.contentView = clip
        scroll.documentView = column
        scroll.hasVerticalScroller = true
        scroll.drawsBackground = true
        scroll.backgroundColor = MacTheme.Color.canvas
        scroll.translatesAutoresizingMaskIntoConstraints = false

        let container = AnalyticsContentView(frame: .zero)
        container.onAppearanceChange = { [weak self] in self?.appearanceChanged() }
        container.addSubview(scroll)
        NSLayoutConstraint.activate([
            column.leadingAnchor.constraint(equalTo: clip.leadingAnchor),
            column.trailingAnchor.constraint(equalTo: clip.trailingAnchor),
            column.topAnchor.constraint(equalTo: clip.topAnchor),
            column.widthAnchor.constraint(equalTo: clip.widthAnchor),
            scroll.leadingAnchor.constraint(equalTo: container.leadingAnchor),
            scroll.trailingAnchor.constraint(equalTo: container.trailingAnchor),
            scroll.topAnchor.constraint(equalTo: container.topAnchor),
            scroll.bottomAnchor.constraint(equalTo: container.bottomAnchor),
        ])
        return container
    }

    /// The span is picked where the number it qualifies is: a total with no window on it is not
    /// a fact, and the two belong in the same glance.
    @objc private func windowChanged() {
        let chosen = UsageWindow.allCases[
            min(max(0, windowPicker.selectedSegment), UsageWindow.allCases.count - 1)]
        guard chosen != UsageWindow.current else { return }
        UsageWindow.current = chosen
        window?.title = chosen.surfaceTitle
        analytics = nil
        if loading { render() } else { reload() }
    }

    private func reload() {
        guard !loading else { return }
        loading = true
        if analytics == nil { render() }
        let span = UsageWindow.current
        Task { [weak self] in
            guard let self else { return }
            let fetched = await self.fetch(span)
            guard span == UsageWindow.current else {
                self.loading = false
                self.reload()
                return
            }
            self.analytics = fetched
            MacGameCenter.shared.note(self.analytics)
            self.loading = false
            self.render()
        }
    }

    @objc private func standingChanged() {
        if !loading, analytics != nil {
            render()
        }
    }

    @objc private func repaint() {
        scroll.backgroundColor = MacTheme.Color.canvas
        render()
    }

    /// AppKit re-resolves an `NSColor` when the light changes and can do nothing for a `CGColor`
    /// already sitting in a layer — which is every card, bar and track here. A flip therefore draws
    /// the report again, on the next turn of the loop so the colours are asked under the appearance
    /// that has actually taken hold, and only when the face genuinely changed: a theme change
    /// arrives on its own notification and must not be answered twice.
    private func appearanceChanged() {
        guard let window, window.effectiveAppearance.isDark != paintedDark else { return }
        paintedDark = window.effectiveAppearance.isDark
        Task { @MainActor [weak self] in self?.repaint() }
    }

    /// The span picker stays on a message too: a span that has nothing to show, or is still being
    /// read, is one the reader has to be able to leave.
    private func renderMessage(_ text: String) {
        clearColumn()
        column.addArrangedSubview(windowPicker)
        column.addArrangedSubview(
            RowKit.label(text, font: MacTheme.Ramp.font(.panelLabel), color: MacTheme.Color.secondaryLabel))
        column.addArrangedSubview(footer())
    }

    /// Lays the window out for a ledger and reads back every word it drew, in the order they sit
    /// on the page. This is how a check proves where a section is without a screenshot: the
    /// order is the layout, and the words are Core's.
    func texts(laying analytics: UsageAnalytics) -> [String] {
        self.analytics = analytics
        render()
        return Self.texts(in: column)
    }

    private static func texts(in view: NSView) -> [String] {
        if let field = view as? NSTextField { return [field.stringValue] }
        return view.subviews.flatMap { texts(in: $0) }
    }

    private func render() {
        clearColumn()
        guard let analytics else {
            renderMessage(
                loading
                    ? Localized.text("Reading the ledger…")
                    : Localized.text("Nothing on the ledger yet."))
            return
        }
        column.addArrangedSubview(heroSection(analytics))
        if analytics.isLocalLed, let work = analytics.localWork {
            column.addArrangedSubview(localWorkSection(work))
            addModelsSection(analytics)
        }
        if !analytics.days.isEmpty { column.addArrangedSubview(dailySection(analytics)) }
        if !analytics.appDays.isEmpty { column.addArrangedSubview(appGridSection(analytics)) }
        if !analytics.runningTotal.isEmpty {
            column.addArrangedSubview(runningTotalSection(analytics))
        }
        if analytics.weekdays.contains(where: { $0.share > 0 }) || !analytics.hours.isEmpty {
            column.addArrangedSubview(rhythmSection(analytics))
        }
        if !analytics.cacheDays.isEmpty { column.addArrangedSubview(cacheSection(analytics)) }
        if !analytics.providers.isEmpty {
            column.addArrangedSubview(
                meterSection(title: Localized.text("Providers"), meters: analytics.providers))
        }
        if !analytics.isLocalLed {
            addModelsSection(analytics)
            if let work = analytics.localWork { column.addArrangedSubview(localWorkSection(work)) }
        }
        if !analytics.projects.isEmpty {
            column.addArrangedSubview(
                meterSection(title: Localized.text("Projects"), meters: analytics.projects))
        }
        if !analytics.tools.isEmpty {
            column.addArrangedSubview(
                meterSection(
                    title: Localized.text("Tools"), meters: analytics.tools,
                    footnote: analytics.toolsLine))
        }
        if !analytics.tiers.isEmpty { column.addArrangedSubview(tiersSection(analytics)) }
        if !analytics.records.isEmpty { column.addArrangedSubview(recordsSection(analytics)) }
        if !analytics.trophies.isEmpty { column.addArrangedSubview(trophySection(analytics)) }
        if !analytics.machines.isEmpty {
            column.addArrangedSubview(
                meterSection(title: Localized.text("Machines"), meters: analytics.machines))
        }
        column.addArrangedSubview(insightsSection(analytics))
        column.addArrangedSubview(footer())
    }

    private func addModelsSection(_ analytics: UsageAnalytics) {
        guard !analytics.models.isEmpty else { return }
        column.addArrangedSubview(
            meterSection(
                title: Localized.text("Models"), meters: analytics.models,
                footnote: analytics.modelsLine))
    }

    private func heroSection(_ analytics: UsageAnalytics) -> NSView {
        let windowLabel = RowKit.label(
            analytics.windowLabel, font: MacTheme.Ramp.font(.metricLabel),
            color: MacTheme.Color.tertiaryLabel)
        let money = RowKit.label(
            analytics.headline, font: Self.heroFont(), color: MacTheme.Color.label)
        let activity = RowKit.label(
            analytics.activityLine, font: MacTheme.Ramp.font(.panelFootnote),
            color: MacTheme.Color.secondaryLabel)
        var views: [NSView] = [windowPicker, windowLabel, money, activity]
        if let perDayLine = analytics.perDayLine {
            views.insert(
                RowKit.label(
                    perDayLine, font: MacTheme.Ramp.font(.panelLabel),
                    color: MacTheme.Color.secondaryLabel), at: 3)
        }
        if let hosted = analytics.hostedLine {
            views.insert(caption(hosted), at: 3)
        }
        if let delta = analytics.deltaLine {
            views.append(
                RowKit.label(
                    delta, font: MacTheme.Ramp.font(.cardTitle), color: trendColor(analytics.trend)))
        }
        return card(views: views)
    }

    private func trendColor(_ trend: UsageAnalytics.Trend) -> NSColor {
        switch trend {
        case .up: return MacTheme.Color.warning
        case .down: return MacTheme.Color.accent
        case .flat: return MacTheme.Color.secondaryLabel
        }
    }

    /// Thirteen months and thirty days are the same chart at different grains, and a column sized
    /// for the denser one leaves the coarser one a row of pins against a wide card.
    private static func barWidth(columns: Int) -> CGFloat { columns <= 16 ? 26 : 10 }

    private func dailySection(_ analytics: UsageAnalytics) -> NSView {
        let bars = NSStackView()
        bars.orientation = .horizontal
        bars.alignment = .bottom
        bars.distribution = .fill
        bars.spacing = 2
        bars.translatesAutoresizingMaskIntoConstraints = false
        let barWidth = Self.barWidth(columns: analytics.days.count)
        for day in analytics.days {
            let zero = day.share <= 0
            let fill =
                day.isToday
                ? MacTheme.Color.accent : zero ? MacTheme.Color.separator : MacTheme.Color.info
            let bar = AnalyticsBar(fill: fill)
            bar.toolTip = "\(day.title) · \(day.value)"
            bar.speak(bar.toolTip)
            NSLayoutConstraint.activate([
                bar.widthAnchor.constraint(equalToConstant: barWidth),
                bar.heightAnchor.constraint(
                    equalToConstant: zero ? 2 : max(2, Self.chartHeight * day.share)),
            ])
            bars.addArrangedSubview(bar)
        }
        bars.addArrangedSubview(RowKit.spacer())
        bars.heightAnchor.constraint(equalToConstant: Self.chartHeight).isActive = true

        var annotations: [NSView] = []
        if let peak = analytics.peakDay, peak.share > 0 {
            annotations.append(
                RowKit.label(
                    Localized.text("Peak %@ · %@", peak.title, peak.value),
                    font: MacTheme.Ramp.font(.panelFootnote), color: MacTheme.Color.tertiaryLabel))
        }
        annotations.append(RowKit.spacer())
        if let today = analytics.days.last(where: { $0.isToday }) {
            annotations.append(
                RowKit.label(
                    Localized.text("Today %@", today.value), font: MacTheme.Ramp.font(.panelFootnote),
                    color: MacTheme.Color.tertiaryLabel))
        }
        let annotation = NSStackView(views: annotations)
        annotation.orientation = .horizontal
        annotation.spacing = MacTheme.Spacing.s

        return card(views: [heading(analytics.window.chartTitle), bars, annotation])
    }

    private func appGridSection(_ analytics: UsageAnalytics) -> NSView {
        var views: [NSView] = [heading(Localized.text("Every app, side by side"))]
        views += analytics.appDays.map(appGridRow)
        views.append(
            caption(Localized.text("One shade, one scale across every app. Darker is busier.")))
        return card(views: views)
    }

    private func appGridRow(_ row: UsageAnalytics.AppRow) -> NSView {
        let name = RowKit.label(
            row.label, font: MacTheme.Ramp.font(.panelFootnote), color: MacTheme.Color.secondaryLabel)
        name.lineBreakMode = .byTruncatingTail
        name.maximumNumberOfLines = 1
        name.widthAnchor.constraint(equalToConstant: Self.appNameWidth).isActive = true

        let cells = NSStackView()
        cells.orientation = .horizontal
        cells.distribution = .fillEqually
        cells.spacing = 1.5
        for column in row.columns {
            let fill =
                column.share > 0
                ? MacTheme.Color.info.withAlphaComponent(
                    Self.gridFloor + (1 - Self.gridFloor) * column.share)
                : MacTheme.Color.separator
            let cell = AnalyticsBar(fill: fill)
            cell.toolTip = "\(column.title) · \(column.value)"
            cell.heightAnchor.constraint(equalToConstant: Self.gridCellHeight).isActive = true
            if column.isToday {
                cell.layer?.borderWidth = 1
                cell.layer?.borderColor = MacTheme.Color.accent.cgColor
            }
            cells.addArrangedSubview(cell)
        }

        let total = RowKit.label(
            row.total, font: MacTheme.Ramp.font(.panelFootnote), color: MacTheme.Color.tertiaryLabel)
        total.setContentHuggingPriority(.required, for: .horizontal)

        let line = NSStackView(views: [name, cells, total])
        line.orientation = .horizontal
        line.alignment = .centerY
        line.spacing = MacTheme.Spacing.s
        line.setAccessibilityElement(true)
        line.setAccessibilityLabel("\(row.label), \(row.total)")
        return line
    }

    private func runningTotalSection(_ analytics: UsageAnalytics) -> NSView {
        let line = RunningTotalLine()
        line.shares = analytics.runningTotal.map(\.share)
        line.heightAnchor.constraint(equalToConstant: Self.chartHeight).isActive = true
        line.setAccessibilityElement(true)
        line.setAccessibilityLabel(Localized.text("Running total"))
        line.setAccessibilityValue(analytics.runningTotal.last?.value)
        var views: [NSView] = [heading(Localized.text("Running total")), line]
        if let total = analytics.runningTotal.last {
            views.append(caption(Localized.text("Window total %@", total.value)))
        }
        return card(views: views)
    }

    private func cacheSection(_ analytics: UsageAnalytics) -> NSView {
        let bars = NSStackView()
        bars.orientation = .horizontal
        bars.alignment = .bottom
        bars.distribution = .fill
        bars.spacing = 2
        bars.translatesAutoresizingMaskIntoConstraints = false
        let barWidth = Self.barWidth(columns: analytics.cacheDays.count)
        for column in analytics.cacheDays {
            let zero = column.share <= 0
            let fill =
                column.isToday
                ? MacTheme.Color.accent : zero ? MacTheme.Color.separator : MacTheme.Color.info
            let bar = AnalyticsBar(fill: fill)
            let sentence = [column.title, column.value].compactMap { $0 }.joined(separator: " · ")
            bar.toolTip = sentence
            bar.speak(sentence)
            NSLayoutConstraint.activate([
                bar.widthAnchor.constraint(equalToConstant: barWidth),
                bar.heightAnchor.constraint(
                    equalToConstant: zero ? 2 : max(2, Self.chartHeight * column.share)),
            ])
            bars.addArrangedSubview(bar)
        }
        bars.addArrangedSubview(RowKit.spacer())
        bars.heightAnchor.constraint(equalToConstant: Self.chartHeight).isActive = true

        var annotations: [NSView] = [
            caption(Localized.text("The share of what the models read that came from the prompt cache"))
        ]
        annotations.append(RowKit.spacer())
        if let today = analytics.cacheDays.last(where: { $0.isToday }), let value = today.value {
            annotations.append(caption(Localized.text("Today %@", value)))
        }
        let annotation = NSStackView(views: annotations)
        annotation.orientation = .horizontal
        annotation.spacing = MacTheme.Spacing.s

        return card(views: [
            heading(Localized.text("Cache, column by column")), bars, annotation,
        ])
    }

    /// Two charts, not one heap. The week and the clock answer different questions — which day the
    /// work lands on, and what hour of it — so each gets its own caption instead of sharing a single
    /// line that could only ever describe the second.
    ///
    /// Both rows pin their own height. A bar chart is read along its baseline, and a row left to its
    /// intrinsic height lets every column settle where its own bar puts it: the tallest day sat high,
    /// the quietest sat low, and no two bars could be compared by eye. The hours row always had this
    /// constraint and read correctly; the weekday row did not.
    private func rhythmSection(_ analytics: UsageAnalytics) -> NSView {
        var views: [NSView] = [heading(Localized.text("Rhythm"))]
        if !analytics.weekdays.isEmpty {
            views.append(chartLabel(Localized.text("The week")))
            let bars = NSStackView()
            bars.orientation = .horizontal
            bars.alignment = .bottom
            bars.distribution = .fill
            bars.spacing = MacTheme.Spacing.m
            let labels = NSStackView()
            labels.orientation = .horizontal
            labels.distribution = .fill
            labels.spacing = MacTheme.Spacing.m
            for day in analytics.weekdays {
                let bar = AnalyticsBar(fill: MacTheme.Color.info)
                bar.speak([day.label, day.money].compactMap { $0 }.joined(separator: " · "))
                bar.toolTip = day.money
                NSLayoutConstraint.activate([
                    bar.widthAnchor.constraint(equalToConstant: Self.weekdayBarWidth),
                    bar.heightAnchor.constraint(
                        equalToConstant: max(2, Self.weekdayHeight * day.share)),
                ])
                bars.addArrangedSubview(bar)
                let label = RowKit.label(
                    day.label, font: MacTheme.Ramp.font(.panelFootnote),
                    color: MacTheme.Color.tertiaryLabel)
                label.alignment = .center
                label.widthAnchor.constraint(equalToConstant: Self.weekdayBarWidth).isActive = true
                labels.addArrangedSubview(label)
            }
            bars.addArrangedSubview(RowKit.spacer())
            labels.addArrangedSubview(RowKit.spacer())
            bars.heightAnchor.constraint(equalToConstant: Self.weekdayHeight).isActive = true
            views.append(bars)
            views.append(labels)
            if let busiest = analytics.weekdays.max(by: { $0.share < $1.share }),
                let money = busiest.money
            {
                views.append(caption(Localized.text("Busiest on %@ · %@", busiest.label, money)))
            }
        }
        if !analytics.hours.isEmpty {
            views.append(chartLabel(Localized.text("The day")))
            let hours = NSStackView()
            hours.orientation = .horizontal
            hours.alignment = .bottom
            hours.distribution = .fill
            hours.spacing = 2
            for hour in analytics.hours {
                let zero = hour.turns <= 0
                let bar = AnalyticsBar(fill: zero ? MacTheme.Color.separator : MacTheme.Color.info)
                bar.toolTip = Localized.text(
                    "%@:00 · %@", hour.label, Localized.text("%d turns", hour.turns))
                bar.speak(bar.toolTip)
                NSLayoutConstraint.activate([
                    bar.widthAnchor.constraint(equalToConstant: 14),
                    bar.heightAnchor.constraint(
                        equalToConstant: zero ? 2 : max(2, Self.hourHeight * hour.share)),
                ])
                hours.addArrangedSubview(bar)
            }
            hours.addArrangedSubview(RowKit.spacer())
            hours.heightAnchor.constraint(equalToConstant: Self.hourHeight).isActive = true
            views.append(hours)
            if let clock = analytics.clockLine { views.append(caption(clock)) }
        }
        return card(views: views)
    }

    /// The name of one chart inside a card that holds two of them: small, quiet, and above the
    /// thing it names rather than under it.
    private func chartLabel(_ text: String) -> NSView {
        let label = RowKit.label(
            text, font: MacTheme.Ramp.font(.sectionLabel), color: MacTheme.Color.secondaryLabel)
        let row = NSStackView(views: [label, RowKit.spacer()])
        row.orientation = .horizontal
        return row
    }

    private func caption(_ text: String) -> NSView {
        RowKit.label(
            text, font: MacTheme.Ramp.font(.panelFootnote), color: MacTheme.Color.tertiaryLabel)
    }

    private func meterSection(
        title: String, meters: [UsageAnalytics.Meter], footnote: String? = nil
    ) -> NSView {
        var views: [NSView] = [heading(title)]
        for meter in meters {
            views.append(
                meterRow(
                    label: meter.label, detail: meter.detail, money: meter.trailing,
                    share: meter.share, hot: false, free: meter.isFree))
        }
        if let footnote {
            views.append(
                RowKit.wrapping(
                    footnote, font: MacTheme.Ramp.font(.panelFootnote),
                    color: MacTheme.Color.tertiaryLabel))
        }
        return card(views: views)
    }

    /// What ran on the person's own machine: the headline, a row of stat tiles and one meter per
    /// model, every word Core's. The tiles sit in a single row because the window is wide enough
    /// to read four side by side.
    private func localWorkSection(_ work: UsageAnalytics.LocalWork) -> NSView {
        var views: [NSView] = [
            heading(work.title),
            RowKit.label(
                work.headline, font: MacTheme.Ramp.font(.panelLabel),
                color: MacTheme.Color.secondaryLabel),
            statRow(work.stats),
        ]
        for (index, meter) in work.models.enumerated() {
            views.append(
                meterRow(
                    label: meter.label, detail: meter.detail, money: meter.trailing,
                    share: meter.share, hot: index == 0, free: meter.isFree))
        }
        if let caption = work.caption { views.append(self.caption(caption)) }
        return card(views: views)
    }

    private func statRow(_ stats: [UsageAnalytics.LocalWork.Stat]) -> NSView {
        let row = NSStackView(views: stats.map(statTile))
        row.orientation = .horizontal
        row.distribution = .fillEqually
        row.alignment = .top
        row.spacing = MacTheme.Spacing.m
        return row
    }

    private func statTile(_ stat: UsageAnalytics.LocalWork.Stat) -> NSView {
        var views: [NSView] = [
            RowKit.label(
                stat.label, font: MacTheme.Ramp.font(.sectionLabel),
                color: MacTheme.Color.secondaryLabel),
            RowKit.label(
                stat.value, font: MacTheme.Ramp.font(.metricValue), color: MacTheme.Color.label),
        ]
        if let detail = stat.detail { views.append(caption(detail)) }
        let tile = NSStackView(views: views)
        tile.orientation = .vertical
        tile.alignment = .leading
        tile.spacing = 2
        tile.setAccessibilityElement(true)
        tile.setAccessibilityLabel(
            [stat.label, stat.value, stat.detail].compactMap { $0 }.joined(separator: ", "))
        return tile
    }

    private func tiersSection(_ analytics: UsageAnalytics) -> NSView {
        var views: [NSView] = [heading(Localized.text("Where it went"))]
        for tier in analytics.tiers {
            views.append(
                meterRow(
                    label: tier.label, detail: StatusFacts.tokens(tier.tokens),
                    money: SessionSpend.money(tier.costUSD), share: tier.share,
                    hot: tier.id == "output"))
        }
        if let cache = analytics.cacheLine {
            views.append(
                RowKit.label(
                    cache, font: MacTheme.Ramp.font(.panelFootnote), color: MacTheme.Color.tertiaryLabel))
        }
        return card(views: views)
    }

    private func recordsSection(_ analytics: UsageAnalytics) -> NSView {
        var views: [NSView] = [heading(Localized.text("Records"))]
        var index = 0
        while index < analytics.records.count {
            let pair = Array(analytics.records[index..<min(index + 2, analytics.records.count)])
            let row = NSStackView()
            row.orientation = .horizontal
            row.alignment = .top
            row.distribution = .fill
            row.spacing = MacTheme.Spacing.s
            for record in pair { row.addArrangedSubview(recordCard(record)) }
            if pair.count == 1 {
                let filler = NSView()
                filler.translatesAutoresizingMaskIntoConstraints = false
                row.addArrangedSubview(filler)
            }
            if let first = row.arrangedSubviews.first, let second = row.arrangedSubviews.last {
                first.widthAnchor.constraint(equalTo: second.widthAnchor).isActive = true
            }
            views.append(row)
            index += 2
        }
        return card(views: views)
    }

    private func recordCard(_ record: UsageAnalytics.Record) -> NSView {
        let symbol = NSImageView()
        symbol.image = NSImage(
            systemSymbolName: record.symbolName, accessibilityDescription: record.title)
        symbol.symbolConfiguration = NSImage.SymbolConfiguration(pointSize: 15, weight: .semibold)
        symbol.contentTintColor = MacTheme.Color.accent
        symbol.translatesAutoresizingMaskIntoConstraints = false
        let title = RowKit.label(
            record.title, font: MacTheme.Ramp.font(.metricLabel),
            color: MacTheme.Color.tertiaryLabel)
        let value = RowKit.label(
            record.value, font: MacTheme.Ramp.font(.cardTitle), color: MacTheme.Color.label)
        var views: [NSView] = [symbol, title, value]
        var caption: NSTextField?
        if let detail = record.detail {
            let text = RowKit.wrapping(
                detail, font: MacTheme.Ramp.font(.panelFootnote), color: MacTheme.Color.secondaryLabel)
            text.maximumNumberOfLines = 2
            text.cell?.truncatesLastVisibleLine = true
            caption = text
            views.append(text)
        }
        let stack = NSStackView(views: views)
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 3
        stack.edgeInsets = NSEdgeInsets(
            top: MacTheme.Spacing.s, left: MacTheme.Spacing.s, bottom: MacTheme.Spacing.s,
            right: MacTheme.Spacing.s)
        stack.wantsLayer = true
        stack.layer?.cornerRadius = MacTheme.Radius.control
        stack.layer?.backgroundColor = MacTheme.Color.canvas.cgColor
        stack.translatesAutoresizingMaskIntoConstraints = false
        if let caption {
            caption.widthAnchor.constraint(
                equalTo: stack.widthAnchor, constant: -2 * MacTheme.Spacing.s).isActive = true
        }
        return stack
    }

    private func trophySection(_ analytics: UsageAnalytics) -> NSView {
        var views: [NSView] = [
            heading(
                Localized.text("The trophy case"),
                trailing: TrophyRoom.headline(analytics.trophies))
        ]
        let earned = analytics.trophies.filter(\.earned)
        if !earned.isEmpty {
            views.append(earnedStrip(earned))
        }
        for trophy in TrophyRoom.nextUp(analytics.trophies) {
            views.append(
                meterRow(
                    label: trophy.title, detail: trophy.progressLine, money: nil,
                    share: trophy.percent / 100, hot: false))
        }
        var buttons: [NSView] = []
        if let title = MacGameCenter.shared.actionTitle {
            buttons.append(
                gameCenterButton(title) { [weak self] in
                    MacGameCenter.shared.openDashboard(from: self?.window)
                })
        }
        if let title = MacGameCenter.shared.turnOffTitle {
            buttons.append(gameCenterButton(title) { MacGameCenter.shared.turnOff() })
        }
        if !buttons.isEmpty {
            let row = NSStackView(views: buttons + [RowKit.spacer()])
            row.orientation = .horizontal
            views.append(row)
        }
        if let line = MacGameCenter.shared.statusLine {
            views.append(
                RowKit.wrapping(
                    line, font: MacTheme.Ramp.font(.panelFootnote), color: MacTheme.Color.tertiaryLabel))
        }
        return card(views: views)
    }

    private func gameCenterButton(_ title: String, action: @escaping () -> Void) -> NSView {
        let button = RowKit.ActionButton(title: title, action: action)
        button.bezelStyle = .rounded
        button.controlSize = .small
        return button
    }

    private func earnedStrip(_ earned: [Trophy]) -> NSView {
        var views: [NSView] = []
        for trophy in earned.prefix(12) {
            let symbol = NSImageView()
            symbol.image = NSImage(
                systemSymbolName: trophy.symbolName, accessibilityDescription: trophy.title)
            symbol.symbolConfiguration = NSImage.SymbolConfiguration(
                pointSize: 13, weight: .semibold)
            symbol.contentTintColor = MacTheme.Color.accent
            symbol.toolTip = trophy.title
            symbol.translatesAutoresizingMaskIntoConstraints = false
            views.append(symbol)
        }
        if earned.count > 12 {
            views.append(
                RowKit.label(
                    "+\(earned.count - 12)", font: MacTheme.Ramp.font(.panelFootnote),
                    color: MacTheme.Color.secondaryLabel))
        }
        views.append(RowKit.spacer())
        let row = NSStackView(views: views)
        row.orientation = .horizontal
        row.spacing = MacTheme.Spacing.s
        return row
    }

    private func insightsSection(_ analytics: UsageAnalytics) -> NSView {
        var views: [NSView] = []
        for line in analytics.insights {
            let icon = NSImageView()
            icon.image = NSImage(systemSymbolName: "sparkles", accessibilityDescription: nil)
            icon.symbolConfiguration = NSImage.SymbolConfiguration(pointSize: 11, weight: .medium)
            icon.contentTintColor = MacTheme.Color.accent
            icon.translatesAutoresizingMaskIntoConstraints = false
            let text = RowKit.wrapping(line, font: MacTheme.Ramp.font(.panelLabel), color: MacTheme.Color.label)
            let row = NSStackView(views: [icon, text])
            row.orientation = .horizontal
            row.alignment = .top
            row.spacing = MacTheme.Spacing.s
            views.append(row)
        }
        if let coverageNote = analytics.coverageNote {
            views.append(
                RowKit.wrapping(
                    coverageNote, font: MacTheme.Ramp.font(.panelFootnote),
                    color: MacTheme.Color.tertiaryLabel))
        }
        views.append(
            RowKit.wrapping(
                analytics.source, font: MacTheme.Ramp.font(.panelFootnote),
                color: MacTheme.Color.tertiaryLabel))
        if !analytics.missingServers.isEmpty {
            views.append(
                RowKit.wrapping(
                    Localized.text(
                        "Not counted: %@", analytics.missingServers.joined(separator: ", ")),
                    font: MacTheme.Ramp.font(.panelFootnote), color: MacTheme.Color.warning))
        }
        return card(views: views)
    }

    private func meterRow(
        label: String, detail: String, money: String?, share: Double, hot: Bool, free: Bool = false
    ) -> NSView {
        let name = RowKit.label(label, font: MacTheme.Ramp.font(.panelFootnote), color: MacTheme.Color.label)
        name.setContentCompressionResistancePriority(.init(200), for: .horizontal)
        let count = RowKit.label(
            detail, font: MacTheme.Ramp.font(.panelFootnote), color: MacTheme.Color.tertiaryLabel)
        count.setContentHuggingPriority(.required, for: .horizontal)
        var topViews: [NSView] = [name, RowKit.spacer(), count]
        if let money {
            let amount = RowKit.label(
                money, font: MacTheme.Ramp.font(.metricValue),
                color: free ? MacTheme.Color.info : MacTheme.Color.label)
            amount.setContentHuggingPriority(.required, for: .horizontal)
            topViews.append(amount)
        }
        let top = NSStackView(views: topViews)
        top.orientation = .horizontal
        top.spacing = MacTheme.Spacing.s
        top.alignment = .firstBaseline

        let track = AnalyticsBar(fill: MacTheme.Color.separator)
        let fill = AnalyticsBar(fill: hot ? MacTheme.Color.accent : MacTheme.Color.info)
        track.addSubview(fill)
        let proportional = fill.widthAnchor.constraint(
            equalTo: track.widthAnchor, multiplier: min(max(share, 0), 1))
        proportional.priority = MacTheme.Layout.belowWindowSize
        NSLayoutConstraint.activate([
            track.heightAnchor.constraint(equalToConstant: 6),
            fill.leadingAnchor.constraint(equalTo: track.leadingAnchor),
            fill.trailingAnchor.constraint(lessThanOrEqualTo: track.trailingAnchor),
            fill.topAnchor.constraint(equalTo: track.topAnchor),
            fill.bottomAnchor.constraint(equalTo: track.bottomAnchor),
            proportional,
            fill.widthAnchor.constraint(greaterThanOrEqualToConstant: 2),
        ])

        let block = FillingStack(views: [top, track])
        block.spacing = 3
        return block
    }

    private func heading(_ text: String, trailing: String? = nil) -> NSView {
        let title = RowKit.label(text, font: MacTheme.Ramp.font(.cardTitle), color: MacTheme.Color.label)
        var views: [NSView] = [title, RowKit.spacer()]
        if let trailing {
            views.append(
                RowKit.label(
                    trailing, font: MacTheme.Ramp.font(.panelFootnote), color: MacTheme.Color.tertiaryLabel))
        }
        let row = NSStackView(views: views)
        row.orientation = .horizontal
        row.alignment = .firstBaseline
        return row
    }

    private func card(views: [NSView]) -> NSView {
        let stack = FillingStack(views: views)
        stack.spacing = MacTheme.Spacing.s
        stack.edgeInsets = NSEdgeInsets(
            top: MacTheme.Spacing.m, left: MacTheme.Spacing.m, bottom: MacTheme.Spacing.m,
            right: MacTheme.Spacing.m)
        stack.wantsLayer = true
        stack.layer?.cornerRadius = MacTheme.Radius.control
        stack.layer?.backgroundColor = MacTheme.Color.canvasRaised.cgColor
        stack.translatesAutoresizingMaskIntoConstraints = false
        return stack
    }

    private func footer() -> NSView {
        var views: [NSView] = [RowKit.spacer()]
        if analytics != nil {
            let share = RowKit.ActionButton(title: Localized.text("Share…")) { [weak self] in
                self?.share()
            }
            share.bezelStyle = .rounded
            share.controlSize = .small
            views.append(share)
        }
        let refresh = RowKit.ActionButton(title: Localized.text("Refresh")) { [weak self] in
            self?.reload()
        }
        refresh.bezelStyle = .rounded
        refresh.controlSize = .small
        views.append(refresh)
        let row = NSStackView(views: views)
        row.orientation = .horizontal
        row.spacing = MacTheme.Spacing.s
        return row
    }

    /// Every road out goes through the preview: the card at its look, the look changeable in
    /// place, and share, copy or save from there.
    private func share() {
        guard let analytics, let window else { return }
        ShareCardPanel.present(analytics, on: window)
    }

    private func clearColumn() {
        column.arrangedSubviews.forEach { $0.removeFromSuperview() }
    }

    /// The month's one big number, in the ramp's own hero size — rounded is a design, not a size,
    /// so the descriptor is redrawn at the size the ramp already scaled for the type preference.
    private static func heroFont() -> NSFont {
        let base = MacTheme.Ramp.font(.metricHero)
        guard let descriptor = base.fontDescriptor.withDesign(.rounded),
            let rounded = NSFont(descriptor: descriptor, size: base.pointSize)
        else { return base }
        return rounded
    }
}

/// A plain filled rectangle — the same shape `SpendPanelView` draws its bars with, because the
/// chart needs a rounded fill whose height is the whole message and AppKit has no bar.
@MainActor
private final class RunningTotalLine: NSView {
    var shares: [Double] = [] {
        didSet { needsDisplay = true }
    }

    override func draw(_ dirtyRect: NSRect) {
        guard shares.count > 1, bounds.width > 0 else { return }
        let step = bounds.width / CGFloat(shares.count - 1)
        let points = shares.enumerated().map { index, share in
            CGPoint(x: CGFloat(index) * step, y: bounds.height * CGFloat(min(1, max(0, share))))
        }
        let curve = NSBezierPath()
        curve.move(to: points[0])
        for point in points.dropFirst() { curve.line(to: point) }
        let area = NSBezierPath()
        area.move(to: points[0])
        for point in points.dropFirst() { area.line(to: point) }
        area.line(to: CGPoint(x: bounds.width, y: 0))
        area.line(to: CGPoint(x: 0, y: 0))
        area.close()
        MacTheme.Color.info.withAlphaComponent(0.18).setFill()
        area.fill()
        curve.lineWidth = 2
        curve.lineJoinStyle = .round
        curve.lineCapStyle = .round
        MacTheme.Color.info.setStroke()
        curve.stroke()
    }
}

private final class AnalyticsBar: NSView {
    init(fill: NSColor) {
        super.init(frame: .zero)
        wantsLayer = true
        layer?.backgroundColor = fill.cgColor
        layer?.cornerRadius = 2
        translatesAutoresizingMaskIntoConstraints = false
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    /// A chart says everything in its heights, and a height says nothing to a screen reader — so
    /// the bar carries the sentence its tooltip carries, which is a pointer's affordance alone.
    func speak(_ sentence: String?) {
        guard let sentence, !sentence.isEmpty else { return }
        setAccessibilityElement(true)
        setAccessibilityRole(.staticText)
        setAccessibilityLabel(sentence)
    }
}

/// The window's own content, which is where a change of light is heard: AppKit tells a view its
/// effective appearance changed and tells a window controller nothing at all.
@MainActor
private final class AnalyticsContentView: NSView {
    var onAppearanceChange: (() -> Void)?

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        onAppearanceChange?()
    }
}
