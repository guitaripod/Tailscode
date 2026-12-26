import AppKit
import CodingAgentKit
import ObjectiveC
import TailscodeCore

/// The Avatars page of Settings: what the person gave an avatar of its own, the packs (`AvatarPackSheet`), and every maker, service, agent and model the
/// person's servers offer, each wearing its avatar as it is now, where a press on any of them opens the picker
/// (`AvatarPickerSheet`). What is listed and in what order is Core's (`MarkCatalog`), the same on the phone and the Linux desktop.
@MainActor
final class AvatarsPane: NSObject {
    private static var key: UInt8 = 0
    /// The page open now, for a check and a staged look.
    private(set) static weak var open: AvatarsPane?

    /// The most rows a search draws.
    private static let most = 60

    private let corner = NSSegmentedControl(
        labels: MarkCorner.allCases.map(\.title), trackingMode: .selectOne, target: nil, action: nil)
    private let cornerDetail = MacDialogs.detailLabel("", wraps: true)
    private let search = HeardSearchField()
    private let reset = NSButton(title: MarkLookWords.resetAll, target: nil, action: nil)
    private let list = NSStackView()
    private var catalog = MarkCatalog(models: [], agents: [])
    private var rows: [AvatarSubjectRow] = []
    private var packs: [AvatarPackRow] = []
    /// What the person dressed themselves, gone while there is nothing.
    private let given = NSStackView()
    /// The makers whose models are open, by the section's id.
    private var opened: Set<String> = []
    private var query = ""

    /// Fills `column` with the page and ties this pane's life to it.
    static func fill(_ column: NSStackView, gap: () -> Void) {
        let pane = AvatarsPane()
        objc_setAssociatedObject(column, &key, pane, .OBJC_ASSOCIATION_RETAIN_NONATOMIC)
        pane.build(into: column, gap: gap)
        open = pane
    }

    private func build(into column: NSStackView, gap: () -> Void) {
        column.addArrangedSubview(MacDialogs.sectionHeader(MarkLookWords.pageTitle))
        let about = MacDialogs.detailLabel(MarkLookWords.pageDetail, wraps: true)
        column.addArrangedSubview(about)
        column.setCustomSpacing(MacTheme.Spacing.l, after: about)
        given.orientation = .vertical
        given.alignment = .leading
        given.spacing = 2
        column.addArrangedSubview(given)
        column.setCustomSpacing(MacTheme.Spacing.l, after: given)
        let title = NSTextField(labelWithString: MarkLookWords.cornerTitle)
        title.font = MacTheme.Ramp.font(.panelLabel)
        let line = NSStackView(views: [title, NSView(), corner])
        line.orientation = .horizontal
        line.spacing = MacTheme.Spacing.s
        column.addArrangedSubview(line)
        column.addArrangedSubview(cornerDetail)
        corner.target = self
        corner.action = #selector(cornerChanged)
        corner.setAccessibilityLabel(MarkLookWords.cornerTitle)
        column.setCustomSpacing(MacTheme.Spacing.l, after: cornerDetail)
        packs = AvatarPack.allCases.map { pack in
            let row = AvatarPackRow(pack) { [weak self] in self?.open(pack) }
            column.addArrangedSubview(row)
            return row
        }
        packs.last.map { column.setCustomSpacing(MacTheme.Spacing.l, after: $0) }

        search.placeholderString = MarkLookWords.search
        search.setAccessibilityLabel(MarkLookWords.search)
        search.onWords = { [weak self] in self.map { $0.find($0.search.stringValue) } }
        reset.bezelStyle = .rounded
        reset.hasDestructiveAction = true
        reset.target = self
        reset.action = #selector(resetAll)
        reset.setContentHuggingPriority(.required, for: .horizontal)
        let tools = NSStackView(views: [search, reset])
        tools.orientation = .horizontal
        tools.spacing = MacTheme.Spacing.s
        column.addArrangedSubview(tools)
        gap()

        list.orientation = .vertical
        list.alignment = .leading
        list.spacing = 2
        list.identifier = SettingsColumnsView.spanID
        column.addArrangedSubview(list)
        NotificationCenter.default.addObserver(
            self, selector: #selector(looksChanged), name: MarkLookStore.didChange, object: nil)
        read()
        refresh()
    }

    private func read() {
        let models = ServerDirectory.shared.profiles.flatMap { ModelCatalogStore.cached($0.id) }
        show(MarkCatalog(models: models, agents: AgentType.allCases))
    }

    func open(_ pack: AvatarPack) {
        search.window.map { AvatarPackSheet.present(pack, catalog: catalog, over: $0) }
    }

    func show(_ catalog: MarkCatalog) {
        self.catalog = catalog
        drawGiven()
        draw()
    }

    private func drawGiven() {
        for view in given.arrangedSubviews { view.removeFromSuperview() }
        let section = catalog.given()
        given.isHidden = section == nil
        guard let section else { return }
        let title = MacDialogs.sectionHeader(section.title)
        title.identifier = nil
        given.addArrangedSubview(title)
        for subject in section.subjects {
            let row = subjectRow(subject, isGiven: true)
            given.addArrangedSubview(row)
            row.widthAnchor.constraint(equalTo: given.widthAnchor).isActive = true
        }
    }

    @objc private func cornerChanged() {
        let corners = MarkCorner.allCases
        guard corners.indices.contains(corner.selectedSegment) else { return }
        let chosen = corners[corner.selectedSegment]
        MarkLookStore.update { $0.corner = chosen }
    }

    @objc private func resetAll() { MarkLookStore.update { $0 = .automatic } }

    @objc private nonisolated func looksChanged() {
        DispatchQueue.main.async { [weak self] in MainThread.call { self?.refresh() } }
    }

    func find(_ text: String) {
        guard text != query else { return }
        query = text
        draw()
    }

    private func draw() {
        for view in list.arrangedSubviews { view.removeFromSuperview() }
        rows = []
        let isSearching = !query.trimmingCharacters(in: .whitespaces).isEmpty
        var left = isSearching ? Self.most : .max
        for section in catalog.matching(query) where left > 0 {
            let folds = section.id.hasPrefix("models:") && !isSearching
            if folds {
                let isOpen = opened.contains(section.id)
                add(
                    AvatarFoldRow(title: section.title, count: section.subjects.count, isOpen: isOpen) { [weak self] in
                        self?.fold(section.id)
                    })
                if isOpen { section.subjects.forEach(addRow) }
                continue
            }
            let title = MacDialogs.sectionHeader(section.title)
            title.identifier = nil
            if let last = list.arrangedSubviews.last { list.setCustomSpacing(MacTheme.Spacing.l, after: last) }
            list.addArrangedSubview(title)
            if let footer = section.footer { add(MacDialogs.detailLabel(footer, wraps: true)) }
            section.subjects.prefix(left).forEach(addRow)
            left -= section.subjects.count
            if let last = list.arrangedSubviews.last { list.setCustomSpacing(MacTheme.Spacing.l, after: last) }
        }
    }

    private func add(_ view: NSView) {
        list.addArrangedSubview(view)
        view.widthAnchor.constraint(equalTo: list.widthAnchor).isActive = true
    }

    private func subjectRow(_ subject: MarkSubject, isGiven: Bool = false) -> AvatarSubjectRow {
        AvatarSubjectRow(subject, isGiven: isGiven) { [weak self] in
            self?.list.window.map { AvatarPickerSheet.present(subject, over: $0) }
        }
    }

    private func addRow(_ subject: MarkSubject) {
        let row = subjectRow(subject)
        rows.append(row)
        add(row)
    }

    private func fold(_ id: String) {
        if opened.remove(id) == nil { opened.insert(id) }
        draw()
    }

    /// The choices changed: every row wears its avatar as it is now, where it stands.
    private func refresh() {
        drawGiven()
        for row in rows { row.dress() }
        for row in packs { row.dress() }
        let looks = MarkLooks.current
        reset.isEnabled = !looks.isAutomatic
        corner.selectedSegment = MarkCorner.allCases.firstIndex(of: looks.corner) ?? 0
        cornerDetail.stringValue = looks.corner.detail
    }

    var rowCount: Int { rows.count }
    var givenCount: Int { given.isHidden ? 0 : given.arrangedSubviews.count - 1 }
}

/// What a row of the Avatars page has in common: pressed anywhere, lit under the pointer, one button to a
/// screen reader.
@MainActor
class AvatarRow: NSView, KeyboardPressable {
    private let onPress: () -> Void

    init(onPress: @escaping () -> Void) {
        self.onPress = onPress
        super.init(frame: .zero)
        translatesAutoresizingMaskIntoConstraints = false
        setAccessibilityElement(true)
        setAccessibilityRole(.button)
        HoverPlate.attach(to: self, placement: .behind(NSEdgeInsets(top: 0, left: 8, bottom: 0, right: 8)), radius: 8)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    func hold(_ views: [NSView]) {
        let line = NSStackView(views: views)
        line.orientation = .horizontal
        line.alignment = .centerY
        line.spacing = MacTheme.Spacing.m
        line.translatesAutoresizingMaskIntoConstraints = false
        addSubview(line)
        NSLayoutConstraint.activate([
            line.leadingAnchor.constraint(equalTo: leadingAnchor),
            line.trailingAnchor.constraint(equalTo: trailingAnchor),
            line.topAnchor.constraint(equalTo: topAnchor, constant: 7),
            line.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -7),
        ])
    }

    static func symbol(_ name: String) -> NSImageView {
        let image = NSImage(systemSymbolName: name, accessibilityDescription: nil) ?? NSImage()
        let mark = NSImageView(image: image)
        mark.symbolConfiguration = NSImage.SymbolConfiguration(pointSize: 10 * MacTheme.UIScale.factor, weight: .semibold)
        mark.contentTintColor = MacTheme.Color.tertiaryLabel
        mark.setContentHuggingPriority(.required, for: .horizontal)
        return mark
    }

    override func hitTest(_ point: NSPoint) -> NSView? { super.hitTest(point) == nil ? nil : self }
    override var acceptsFirstResponder: Bool { NSApp.isFullKeyboardAccessEnabled }
    override var canBecomeKeyView: Bool { NSApp.isFullKeyboardAccessEnabled }
    override var focusRingMaskBounds: NSRect { bounds }
    override func drawFocusRingMask() { NSBezierPath(roundedRect: bounds, xRadius: 8, yRadius: 8).fill() }
    override func mouseDown(with event: NSEvent) {}
    override func mouseUp(with event: NSEvent) {
        if bounds.contains(convert(event.locationInWindow, from: nil)) { onPress() }
    }
    override func keyDown(with event: NSEvent) {
        guard [49, 36, 76].contains(event.keyCode) else { return super.keyDown(with: event) }
        onPress()
    }
    override func accessibilityPerformPress() -> Bool {
        onPress()
        return true
    }
}

/// One thing that wears an avatar: the avatar, its name, and what it wears and why.
@MainActor
final class AvatarSubjectRow: AvatarRow {
    private static let side: CGFloat = 30
    private let subject: MarkSubject
    /// Whether the row stands under the heading that already says the avatar was chosen.
    private let isGiven: Bool
    private let mark: MarkLookView
    private let detail = MacDialogs.detailLabel("")

    init(_ subject: MarkSubject, isGiven: Bool = false, onPress: @escaping () -> Void) {
        self.subject = subject
        self.isGiven = isGiven
        let side = Self.side * MacTheme.UIScale.factor
        mark = MarkLookView(nil, side: side)
        super.init(onPress: onPress)
        mark.setContentHuggingPriority(.required, for: .horizontal)
        mark.setContentCompressionResistancePriority(.required, for: .horizontal)
        mark.setContentCompressionResistancePriority(.required, for: .vertical)
        let title = RowKit.label(subject.title, font: MacTheme.Ramp.font(.panelLabel), color: MacTheme.Color.label)
        let words = NSStackView(views: [title, detail])
        words.orientation = .vertical
        words.alignment = .leading
        words.spacing = 1
        hold([mark, words, NSView(), Self.symbol("chevron.right")])
        dress()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    func dress() {
        mark.look = subject.look()
        detail.stringValue = isGiven ? subject.look()?.spoken ?? "" : subject.detail()
        setAccessibilityLabel("\(subject.title), \(subject.detail())")
    }
}

/// A pack: its name, whether it is worn, and a few of its avatars.
@MainActor
final class AvatarPackRow: AvatarRow {
    private let pack: AvatarPack
    private let detail = MacDialogs.detailLabel("")

    init(_ pack: AvatarPack, onPress: @escaping () -> Void) {
        self.pack = pack
        super.init(onPress: onPress)
        let title = RowKit.label(pack.title, font: MacTheme.Ramp.font(.rowTitleStrong), color: MacTheme.Color.label)
        let words = NSStackView(views: [title, detail])
        words.orientation = .vertical
        words.alignment = .leading
        words.spacing = 1
        let cover = NSStackView(
            views: pack.cover.map { avatar in
                let mark = MarkLookView(MarkLook(avatar), side: 40 * MacTheme.UIScale.factor)
                for axis in [NSLayoutConstraint.Orientation.horizontal, .vertical] {
                    mark.setContentCompressionResistancePriority(.required, for: axis)
                    mark.setContentHuggingPriority(.required, for: axis)
                }
                return mark
            })
        cover.spacing = 6
        hold([words, NSView(), cover, Self.symbol("chevron.right")])
        dress()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    func dress() {
        detail.stringValue = pack.summary()
        setAccessibilityLabel("\(pack.title), \(pack.summary())")
    }
}

/// A maker's models folded to one line that says how many there are.
@MainActor
final class AvatarFoldRow: AvatarRow {
    init(title: String, count: Int, isOpen: Bool, onPress: @escaping () -> Void) {
        super.init(onPress: onPress)
        let name = RowKit.label(title, font: MacTheme.Ramp.font(.panelLabel), color: MacTheme.Color.label)
        let many = RowKit.label("\(count)", font: MacTheme.Ramp.font(.panelLabel), color: MacTheme.Color.tertiaryLabel)
        hold([name, NSView(), many, Self.symbol(isOpen ? "chevron.up" : "chevron.down")])
        setAccessibilityLabel("\(title), \(count)")
        setAccessibilityExpanded(isOpen)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }
}
