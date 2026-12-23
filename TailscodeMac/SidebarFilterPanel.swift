import AppKit
import CodingAgentKit
import TailscodeCore

/// Everything the filter panel draws, read from the list, so a draw that changed none of it leaves
/// the panel alone.
struct FilterPanelReading: Equatable {
    let lens: ChatListLens
    let counts: ChatListFacetCounts
    let places: ChatListPlaces
    let machines: [String]
    let views: [SavedChatView]
    let preset: ChatRowPreset
    let calendar: Bool
}

/// The button beside the search field, named after the view or the facets on, that opens the
/// filter panel under it: the same place and the same panel the Linux list has.
@MainActor
final class SidebarFilterButton: NSButton {
    var onPress: (() -> Void)?

    init() {
        super.init(frame: .zero)
        isBordered = false
        imagePosition = .imageTrailing
        image = NSImage(systemSymbolName: "chevron.down", accessibilityDescription: nil)?
            .withSymbolConfiguration(.init(pointSize: 9, weight: .bold))
        target = self
        action = #selector(pressed)
        refusesFirstResponder = true
        setContentHuggingPriority(.required, for: .horizontal)
        setContentCompressionResistancePriority(.defaultHigh, for: .horizontal)
        show(title: Localized.text("Filter"), narrows: false)
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    /// The view or facets on, in the accent while anything narrows the list.
    func show(title: String, narrows: Bool) {
        attributedTitle = NSAttributedString(
            string: title + " ",
            attributes: [
                .font: NSFont.systemFont(ofSize: 13 * MacTheme.UIScale.factor, weight: .semibold),
                .foregroundColor: narrows ? MacTheme.Color.accent : MacTheme.Color.label,
            ])
        contentTintColor = narrows ? MacTheme.Color.accent : MacTheme.Color.secondaryLabel
        toolTip = Localized.text("Narrow the chat list, switch views, or change how much a row says")
        setAccessibilityLabel(title)
    }

    @objc private func pressed() { onPress?() }
}

/// The filter panel: List or Calendar, the state facets, the models and efforts, the views, the
/// places and the rows, each with how many chats it would keep. It stays open while facets and
/// places are pressed, so a list is narrowed in a few presses with the counts moving under them;
/// a view, Save and Manage close it. n, w and u turn the facets on and off, 1 to 6 press a view and
/// 0 shows every chat.
@MainActor
final class SidebarFilterPanel: NSViewController {
    weak var sidebar: SidebarViewController?
    private let column = NSStackView()
    private let scroller = NSScrollView()
    private var drawn: FilterPanelReading?
    static let width: CGFloat = 340
    private static let tallest: CGFloat = 640

    override func loadView() {
        let root = FilterPanelKeys()
        root.panel = self
        column.orientation = .vertical
        column.alignment = .leading
        column.spacing = 4
        column.edgeInsets = NSEdgeInsets(top: 12, left: 12, bottom: 12, right: 12)
        column.translatesAutoresizingMaskIntoConstraints = false
        let document = FlippedView()
        document.translatesAutoresizingMaskIntoConstraints = false
        document.addSubview(column)
        scroller.documentView = document
        scroller.hasVerticalScroller = true
        scroller.drawsBackground = false
        scroller.autohidesScrollers = true
        scroller.translatesAutoresizingMaskIntoConstraints = false
        root.addSubview(scroller)
        NSLayoutConstraint.activate([
            scroller.topAnchor.constraint(equalTo: root.topAnchor),
            scroller.bottomAnchor.constraint(equalTo: root.bottomAnchor),
            scroller.leadingAnchor.constraint(equalTo: root.leadingAnchor),
            scroller.trailingAnchor.constraint(equalTo: root.trailingAnchor),
            document.widthAnchor.constraint(equalTo: scroller.contentView.widthAnchor),
            column.topAnchor.constraint(equalTo: document.topAnchor),
            column.bottomAnchor.constraint(equalTo: document.bottomAnchor),
            column.leadingAnchor.constraint(equalTo: document.leadingAnchor),
            column.trailingAnchor.constraint(equalTo: document.trailingAnchor),
            column.widthAnchor.constraint(equalToConstant: Self.width),
        ])
        view = root
    }

    override func viewDidAppear() {
        super.viewDidAppear()
        view.window?.makeFirstResponder(view)
    }

    /// Draws the panel again when what it would say moved.
    func reload(force: Bool = false) {
        guard let sidebar else { return }
        let reading = sidebar.filterPanelReading()
        guard force || reading != drawn else { return }
        drawn = reading
        _ = view
        column.arrangedSubviews.forEach { $0.removeFromSuperview() }
        appendArrangement(reading, sidebar: sidebar)
        appendFacets(reading, sidebar: sidebar)
        appendRuns(reading, sidebar: sidebar)
        appendViews(reading, sidebar: sidebar)
        appendPlaces(reading, sidebar: sidebar)
        appendFoot(reading, sidebar: sidebar)
        column.layoutSubtreeIfNeeded()
        let height = min(column.fittingSize.height, Self.tallest)
        preferredContentSize = NSSize(width: Self.width, height: height)
        print("FILTERPANEL \(Self.summary(reading))")
    }

    /// The panel in one line, for a check run without a screen.
    static func summary(_ reading: FilterPanelReading) -> String {
        let counts = reading.counts
        let filter = reading.lens.filter
        let runs = counts.modelChoices(keeping: filter, limit: 6).map { "\($0):\(counts.models[$0] ?? 0)" }
            + counts.effortChoices(keeping: filter).map { "\($0):\(counts.efforts[$0] ?? 0)" }
        let active = ChatListViews.active(reading.views, lens: reading.lens)
        let views = reading.views.map { $0.id == active?.id ? "[\($0.name)]" : $0.name }
        return "needs=\(counts.needsYou) working=\(counts.working) unread=\(counts.unread) "
            + "runs=\(runs.joined(separator: ",")) all=\(reading.places.all) "
            + "projects=\(reading.places.projects.map(\.scope.name).joined(separator: ",")) "
            + "views=\(views.joined(separator: ","))"
    }

    /// n, w and u turn the facets on and off, 1 to 6 press a view, 0 shows every chat.
    func press(key: String) -> Bool {
        guard let sidebar else { return false }
        let lens = sidebar.listLens
        switch key {
        case "n": sidebar.setLens(lens.toggling(.needsYou))
        case "w": sidebar.setLens(lens.toggling(.working))
        case "u": sidebar.toggleUnreadFilter()
        case "0": sidebar.setLens(.everything)
        case "1", "2", "3", "4", "5", "6":
            let views = ChatListSettingsStore.current.sortedViews
            guard let index = Int(key).map({ $0 - 1 }), index < views.count else { return true }
            sidebar.closeFilterPanel()
            sidebar.pressView(views[index])
        default: return false
        }
        return true
    }

    private func appendArrangement(_ reading: FilterPanelReading, sidebar: SidebarViewController) {
        let control = NSSegmentedControl(
            labels: [ChatCalendarWords.list, ChatCalendarWords.calendar], trackingMode: .selectOne,
            target: nil, action: nil)
        control.setAccessibilityLabel(ChatListSettingsWords.groupTitle)
        control.selectedSegment = reading.calendar ? 1 : 0
        control.segmentDistribution = .fillEqually
        control.controlSize = .regular
        let target = ClosureTarget { [weak sidebar, weak control] in
            guard let sidebar, let control else { return }
            sidebar.closeFilterPanel()
            sidebar.setCalendar(control.selectedSegment == 1)
        }
        control.target = target
        control.action = #selector(ClosureTarget.fire)
        target.retain(on: control)
        appendFull(control, gapAfter: 8)
    }

    private func appendFacets(_ reading: FilterPanelReading, sidebar: SidebarViewController) {
        let filter = reading.lens.filter
        var chips = ChatStateBucket.allCases.map { bucket in
            FilterChip(
                title: bucket.title, count: reading.counts.count(bucket), on: filter.states.contains(bucket),
                key: bucket == .needsYou ? "n" : "w"
            ) { [weak sidebar] in
                guard let sidebar else { return }
                sidebar.setLens(sidebar.listLens.toggling(bucket))
            }
        }
        chips.append(
            FilterChip(title: Localized.text("Unread"), count: reading.counts.unread, on: filter.unreadOnly, key: "u") {
                [weak sidebar] in sidebar?.toggleUnreadFilter()
            })
        appendGrid(chips, perLine: 3)
    }

    /// The place's busiest models two to a line, and every effort its chats run at three to a
    /// line; neither when no chat in the place says which.
    private func appendRuns(_ reading: FilterPanelReading, sidebar: SidebarViewController) {
        let filter = reading.lens.filter
        let models = reading.counts.modelChoices(keeping: filter, limit: 6)
        if !models.isEmpty {
            appendHeading(Localized.text("Model"))
            appendGrid(
                models.map { model in
                    FilterChip(
                        title: model, count: reading.counts.models[model] ?? 0, on: filter.models.contains(model),
                        squeezes: true
                    ) { [weak sidebar] in
                        guard let sidebar else { return }
                        sidebar.setLens(sidebar.listLens.toggling(model: model))
                    }
                }, perLine: 2)
        }
        let efforts = reading.counts.effortChoices(keeping: filter)
        if !efforts.isEmpty {
            appendHeading(Localized.text("Effort"))
            appendGrid(
                efforts.map { effort in
                    FilterChip(
                        title: effort, count: reading.counts.efforts[effort] ?? 0, on: filter.efforts.contains(effort)
                    ) { [weak sidebar] in
                        guard let sidebar else { return }
                        sidebar.setLens(sidebar.listLens.toggling(effort: effort))
                    }
                }, perLine: 3)
        }
    }

    private func appendViews(_ reading: FilterPanelReading, sidebar: SidebarViewController) {
        let lens = reading.lens
        let active = ChatListViews.active(reading.views, lens: lens)
        let canSave = lens.narrows && active == nil
        guard !reading.views.isEmpty || canSave else { return }
        appendHeading(ChatListSettingsWords.viewsTitle)
        let profiles = Set(ServerDirectory.shared.profiles.map(\.id))
        let projects = sidebar.listedProjects()
        for (index, saved) in reading.views.enumerated() {
            let reason = saved.unavailable(profiles: profiles, projects: projects)
            let row = FilterChoiceRow(
                name: saved.name,
                detail: ChatListViews.detail(saved, profiles: profiles, projects: projects, serverName: sidebar.serverName),
                trailing: index < 6 ? "\(index + 1)" : nil, on: saved.id == active?.id, enabled: reason == nil
            ) { [weak sidebar] in
                sidebar?.closeFilterPanel()
                sidebar?.pressView(saved)
            }
            appendFull(row)
        }
        if canSave {
            appendFull(
                FilterChoiceRow(
                    name: Localized.text("Save View…"), detail: lens.suggestedName(serverName: sidebar.serverName),
                    on: false
                ) { [weak sidebar] in
                    sidebar?.closeFilterPanel()
                    sidebar?.askToSaveView()
                })
        }
        if !reading.views.isEmpty {
            appendFull(
                FilterChoiceRow(name: Localized.text("Manage Views…"), on: false) { [weak sidebar] in
                    sidebar?.closeFilterPanel()
                    sidebar?.presentFilterSheet()
                })
        }
    }

    /// Every chat, each machine with the projects it was busiest in lately under it, each with
    /// the chats the filter would keep there. Pressing the project the list is on goes back to
    /// its machine.
    private func appendPlaces(_ reading: FilterPanelReading, sidebar: SidebarViewController) {
        appendHeading(Localized.text("Where"))
        let lens = reading.lens
        let places = reading.places
        appendFull(
            FilterChoiceRow(
                name: ChatListScope.all.title(serverName: sidebar.serverName),
                trailing: ChatListStatus.count(places.all), on: lens.scope == .all
            ) { [weak sidebar] in sidebar?.setLens(lens.placed(.all)) })
        var machines = reading.machines
        for project in places.projects where !machines.contains(project.scope.profileID) {
            machines.append(project.scope.profileID)
        }
        for profileID in machines {
            let scope = ChatListScope.machine(profileID: profileID)
            appendFull(
                FilterChoiceRow(
                    name: scope.title(serverName: sidebar.serverName),
                    trailing: ChatListStatus.count(places.machines[profileID] ?? 0), on: lens.scope == scope
                ) { [weak sidebar] in sidebar?.setLens(lens.placed(scope)) })
            for project in places.projects where project.scope.profileID == profileID {
                let place = ChatListScope.project(project.scope)
                let on = lens.scope == place
                let row = FilterChoiceRow(
                    name: project.scope.name, trailing: ChatListStatus.count(project.count), on: on, indented: true
                ) { [weak sidebar] in sidebar?.setLens(lens.placed(on ? scope : place)) }
                row.toolTip = project.scope.directory
                appendFull(row)
            }
        }
    }

    private func appendFoot(_ reading: FilterPanelReading, sidebar: SidebarViewController) {
        appendHeading(ChatListSettingsWords.rowsTitle)
        let presets = ChatRowPreset.allCases
        let control = NSSegmentedControl(
            labels: presets.map(\.title), trackingMode: .selectOne, target: nil, action: nil)
        control.setAccessibilityLabel(ChatListSettingsWords.rowsTitle)
        control.selectedSegment = presets.firstIndex(of: reading.preset) ?? 0
        for (index, preset) in presets.enumerated() { control.setToolTip(preset.explanation, forSegment: index) }
        let target = ClosureTarget { [weak control] in
            guard let control, presets.indices.contains(control.selectedSegment) else { return }
            let preset = presets[control.selectedSegment]
            ChatListSettingsStore.update { $0.preset = preset }
        }
        control.target = target
        control.action = #selector(ClosureTarget.fire)
        target.retain(on: control)
        var parts: [NSView] = [control, NSView()]
        if reading.lens.narrows {
            let everything = NSButton(
                title: ChatListScope.all.title(serverName: sidebar.serverName), target: nil, action: nil)
            everything.bezelStyle = .push
            everything.controlSize = .small
            everything.answers(to: "0")
            let press = ClosureTarget { [weak sidebar] in sidebar?.setLens(.everything) }
            everything.target = press
            everything.action = #selector(ClosureTarget.fire)
            press.retain(on: everything)
            parts.append(everything)
        }
        let row = NSStackView(views: parts)
        row.orientation = .horizontal
        row.alignment = .centerY
        row.distribution = .fill
        appendFull(row)
    }

    private func appendHeading(_ title: String) {
        let label = NSTextField(labelWithString: title)
        label.font = NSFont.systemFont(ofSize: 11 * MacTheme.UIScale.factor, weight: .semibold)
        label.textColor = MacTheme.Color.secondaryLabel
        column.addArrangedSubview(label)
        column.setCustomSpacing(4, after: label)
        if let before = column.arrangedSubviews.dropLast().last { column.setCustomSpacing(12, after: before) }
    }

    private func appendFull(_ view: NSView, gapAfter: CGFloat? = nil) {
        column.addArrangedSubview(view)
        view.widthAnchor.constraint(equalToConstant: Self.width - 24).isActive = true
        if let gapAfter { column.setCustomSpacing(gapAfter, after: view) }
    }

    /// Chips in lines of `perLine`, each as wide as the others, the last line left short.
    private func appendGrid(_ chips: [FilterChip], perLine: Int) {
        let lines = stride(from: 0, to: chips.count, by: perLine).map { start in
            Array(chips[start..<min(start + perLine, chips.count)])
        }
        let grid = NSStackView()
        grid.orientation = .vertical
        grid.spacing = 6
        let gap: CGFloat = 6
        let width = (Self.width - 24 - gap * CGFloat(perLine - 1)) / CGFloat(perLine)
        for line in lines {
            let row = NSStackView(views: line)
            row.orientation = .horizontal
            row.spacing = gap
            for chip in line { chip.widthAnchor.constraint(equalToConstant: width).isActive = true }
            grid.addArrangedSubview(row)
        }
        grid.alignment = .leading
        appendFull(grid)
    }
}

/// The panel's root, which takes the panel's keys while it is open.
private final class FilterPanelKeys: NSView {
    weak var panel: SidebarFilterPanel?

    override var acceptsFirstResponder: Bool { true }

    override func keyDown(with event: NSEvent) {
        let plain = event.modifierFlags.intersection([.command, .option, .control]).isEmpty
        guard plain, let key = event.charactersIgnoringModifiers?.lowercased(), panel?.press(key: key) == true
        else { return super.keyDown(with: event) }
    }
}

private final class FlippedView: NSView {
    override var isFlipped: Bool { true }
}

/// A press handed to an AppKit control, kept alive by the control it answers.
@MainActor
final class ClosureTarget: NSObject {
    private let action: () -> Void
    private static var key: UInt8 = 0

    init(_ action: @escaping () -> Void) {
        self.action = action
    }

    func retain(on owner: NSObject) {
        objc_setAssociatedObject(owner, &Self.key, self, .OBJC_ASSOCIATION_RETAIN_NONATOMIC)
    }

    @objc func fire() { action() }
}

/// One facet as a rounded chip with the chats it would keep beside its name: filled with the
/// accent while on, dim while it would keep none.
@MainActor
final class FilterChip: NSView {
    private let press: () -> Void
    private let on: Bool

    init(title: String, count: Int, on: Bool, key: String? = nil, squeezes: Bool = false, press: @escaping () -> Void) {
        self.press = press
        self.on = on
        super.init(frame: .zero)
        wantsLayer = true
        let factor = MacTheme.UIScale.factor
        let name = NSTextField(labelWithString: title)
        name.font = NSFont.systemFont(ofSize: 12.5 * factor, weight: on ? .semibold : .regular)
        name.lineBreakMode = squeezes ? .byTruncatingMiddle : .byClipping
        name.setContentCompressionResistancePriority(squeezes ? .defaultLow : .required, for: .horizontal)
        let figure = NSTextField(labelWithString: ChatListStatus.count(count))
        figure.font = NSFont.monospacedDigitSystemFont(ofSize: 11 * factor, weight: .regular)
        figure.setContentCompressionResistancePriority(.required, for: .horizontal)
        let words = NSStackView(views: [name, figure])
        words.orientation = .horizontal
        words.spacing = 4
        words.translatesAutoresizingMaskIntoConstraints = false
        addSubview(words)
        NSLayoutConstraint.activate([
            heightAnchor.constraint(equalToConstant: 26 * factor),
            words.centerXAnchor.constraint(equalTo: centerXAnchor),
            words.centerYAnchor.constraint(equalTo: centerYAnchor),
            words.leadingAnchor.constraint(greaterThanOrEqualTo: leadingAnchor, constant: 8),
            words.trailingAnchor.constraint(lessThanOrEqualTo: trailingAnchor, constant: -8),
        ])
        let accent = MacTheme.Color.accent
        let dim = count == 0 && !on
        name.textColor = on ? accent : (dim ? MacTheme.Color.tertiaryLabel : MacTheme.Color.label)
        figure.textColor = on ? accent : MacTheme.Color.tertiaryLabel
        toolTip = title
        answers(to: key)
        setAccessibilityElement(true)
        setAccessibilityRole(.checkBox)
        setAccessibilityLabel("\(title), \(ChatListStatus.count(count))")
        setAccessibilityValue(on ? 1 : 0)
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    override var wantsUpdateLayer: Bool { true }

    /// The border and fill, resolved in the panel's own appearance each time it changes.
    override func updateLayer() {
        let accent = MacTheme.Color.accent
        layer?.cornerRadius = bounds.height / 2
        layer?.borderWidth = 1
        layer?.borderColor = (on ? accent : MacTheme.Color.separator).cgColor
        layer?.backgroundColor = (on ? accent.withAlphaComponent(0.14) : .clear).cgColor
    }

    override func mouseDown(with event: NSEvent) {
        layer?.opacity = 0.7
    }

    override func mouseUp(with event: NSEvent) {
        layer?.opacity = 1
        guard bounds.contains(convert(event.locationInWindow, from: nil)) else { return }
        press()
    }

    override func accessibilityPerformPress() -> Bool {
        press()
        return true
    }
}

/// One choice of the panel: a mark column so every name starts on one line, the name, a dim
/// second line, and a figure or key at the end; the row the list is on is filled.
@MainActor
final class FilterChoiceRow: NSView {
    private let press: () -> Void
    private let enabled: Bool
    private var tracking: NSTrackingArea?
    private let on: Bool

    init(
        name: String, detail: String? = nil, trailing: String? = nil, on: Bool, enabled: Bool = true,
        indented: Bool = false, press: @escaping () -> Void
    ) {
        self.press = press
        self.enabled = enabled
        self.on = on
        super.init(frame: .zero)
        wantsLayer = true
        layer?.cornerRadius = 6
        let factor = MacTheme.UIScale.factor
        let accent = MacTheme.Color.accent
        let mark = NSTextField(labelWithString: on ? "✓" : "")
        mark.font = NSFont.systemFont(ofSize: 12 * factor, weight: .bold)
        mark.textColor = accent
        mark.widthAnchor.constraint(equalToConstant: 16).isActive = true
        let title = NSTextField(labelWithString: name)
        title.font = NSFont.systemFont(ofSize: 13 * factor, weight: on ? .semibold : .regular)
        title.textColor =
            !enabled ? MacTheme.Color.tertiaryLabel
            : on ? accent : indented ? MacTheme.Color.secondaryLabel : MacTheme.Color.label
        title.lineBreakMode = .byTruncatingTail
        title.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        var lines: [NSView] = [title]
        if let detail, !detail.isEmpty {
            let second = NSTextField(labelWithString: detail)
            second.font = NSFont.systemFont(ofSize: 11 * factor)
            second.textColor = MacTheme.Color.tertiaryLabel
            second.lineBreakMode = .byTruncatingTail
            second.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
            lines.append(second)
        }
        let words = NSStackView(views: lines)
        words.orientation = .vertical
        words.alignment = .leading
        words.spacing = 0
        words.setContentHuggingPriority(.init(1), for: .horizontal)
        var parts: [NSView] = [mark, words]
        if let trailing {
            let figure = NSTextField(labelWithString: trailing)
            figure.font = NSFont.monospacedDigitSystemFont(ofSize: 11 * factor, weight: .regular)
            figure.textColor = MacTheme.Color.tertiaryLabel
            figure.alignment = .right
            figure.setContentCompressionResistancePriority(.required, for: .horizontal)
            figure.setContentHuggingPriority(.required, for: .horizontal)
            parts.append(figure)
        }
        let row = NSStackView(views: parts)
        row.orientation = .horizontal
        row.alignment = .centerY
        row.distribution = .fill
        row.spacing = 6
        row.translatesAutoresizingMaskIntoConstraints = false
        addSubview(row)
        NSLayoutConstraint.activate([
            row.topAnchor.constraint(equalTo: topAnchor, constant: 4),
            row.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -4),
            row.leadingAnchor.constraint(equalTo: leadingAnchor, constant: indented ? 22 : 4),
            row.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -8),
            heightAnchor.constraint(greaterThanOrEqualToConstant: 26 * factor),
        ])
        setAccessibilityElement(true)
        setAccessibilityRole(.button)
        setAccessibilityLabel([name, detail, trailing].compactMap { $0 }.joined(separator: ", "))
        setAccessibilitySelected(on)
        setAccessibilityEnabled(enabled)
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    private var hovering = false

    override var wantsUpdateLayer: Bool { true }

    /// The fill, resolved in the panel's own appearance: the accent on the row the list is on, a
    /// faint wash under the pointer.
    override func updateLayer() {
        let accent = MacTheme.Color.accent
        let fill: NSColor =
            on ? accent.withAlphaComponent(0.14) : hovering && enabled ? MacTheme.Color.label.withAlphaComponent(0.07) : .clear
        layer?.backgroundColor = fill.cgColor
    }

    private func paint(hovering: Bool) {
        self.hovering = hovering
        needsDisplay = true
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let tracking { removeTrackingArea(tracking) }
        let area = NSTrackingArea(rect: bounds, options: [.mouseEnteredAndExited, .activeAlways], owner: self)
        addTrackingArea(area)
        tracking = area
    }

    override func mouseEntered(with event: NSEvent) { paint(hovering: true) }

    override func mouseExited(with event: NSEvent) { paint(hovering: false) }

    override func mouseUp(with event: NSEvent) {
        guard enabled, bounds.contains(convert(event.locationInWindow, from: nil)) else { return }
        press()
    }

    override func accessibilityPerformPress() -> Bool {
        guard enabled else { return false }
        press()
        return true
    }
}
