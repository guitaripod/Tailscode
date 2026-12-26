import AppKit
import TailscodeCore

/// The welcome's table of avatars: a row for the app's own cast and one for every pack, a column for every level of
/// power, and in each place one of the set alive at that level, as it burns beside a chat. A press puts the set on. In a
/// pane too narrow for both, a row's avatars stand under its name.
@MainActor
final class WelcomeAvatarTable: NSView {
    /// How wide the names are, each level's column and the air at a row's two ends, in points of a screen nobody made larger.
    private static let names: CGFloat = 216, level: CGFloat = 86, edge: CGFloat = 16
    /// How wide all of it is where there is room.
    static var width: CGFloat { (names + 5 * level + 2 * edge) * MacTheme.UIScale.factor }
    private static var narrow: CGFloat { (5 * level * 0.9 + 2 * edge) * MacTheme.UIScale.factor }

    private var rows: [WelcomeAvatarRow] = []
    private var lines: [WelcomeAvatarLine] = []
    private lazy var span = widthAnchor.constraint(equalToConstant: Self.width)

    static var table: WelcomeAvatars { .reading(isOpen: AvatarDoor.isOpen) }

    init(_ table: WelcomeAvatars = WelcomeAvatarTable.table) {
        super.init(frame: .zero)
        translatesAutoresizingMaskIntoConstraints = false
        rows = table.options.map { option in
            WelcomeAvatarRow(option) { [weak self] in self?.wear(option.pack) }
        }
        let title = RowKit.label(table.title, font: MacTheme.Ramp.font(.panelTitle), color: MacTheme.Color.label)
        let isDark = NSApp.effectiveAppearance.isDark
        let head = WelcomeAvatarLine(
            names: title,
            levels: table.levels.map { level in
                let ink = PowerStyle.standard.tint(level.tier, dark: isDark)
                return RowKit.label(
                    level.title, font: .systemFont(ofSize: MacTheme.Ramp.font(.panelFootnote).pointSize, weight: .bold),
                    color: NSColor(srgbRed: ink.red, green: ink.green, blue: ink.blue, alpha: 1))
            })
        lines = [head] + rows.map(\.line)
        let caption = RowKit.wrapping(
            table.caption, font: MacTheme.Ramp.font(.panelFootnote), color: MacTheme.Color.secondaryLabel)
        caption.alignment = .center
        caption.isSelectable = false
        caption.preferredMaxLayoutWidth = 420
        let list = NSStackView(views: [head] + rows)
        list.orientation = .vertical
        list.spacing = 6
        let column = NSStackView(views: [list, caption])
        column.orientation = .vertical
        column.alignment = .centerX
        column.spacing = MacTheme.Spacing.s
        column.translatesAutoresizingMaskIntoConstraints = false
        addSubview(column)
        NSLayoutConstraint.activate([
            column.topAnchor.constraint(equalTo: topAnchor), column.bottomAnchor.constraint(equalTo: bottomAnchor),
            column.leadingAnchor.constraint(equalTo: leadingAnchor), column.trailingAnchor.constraint(equalTo: trailingAnchor),
            list.widthAnchor.constraint(equalTo: widthAnchor), span,
        ])
        for part in [head] + rows as [NSView] { part.widthAnchor.constraint(equalTo: list.widthAnchor).isActive = true }
        setAccessibilityElement(true)
        setAccessibilityRole(.radioGroup)
        setAccessibilityLabel(table.title)
        setAccessibilityChildren(rows)
        for name in [MarkLookStore.didChange, ProAccess.didChange] {
            NotificationCenter.default.addObserver(self, selector: #selector(looksChanged), name: name, object: nil)
        }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    @objc private nonisolated func looksChanged() {
        DispatchQueue.main.async { [weak self] in MainThread.call { self?.restate() } }
    }

    /// Takes as much of `room` as it has use for, and stands every row's avatars beside its name or under it.
    func fit(_ room: CGFloat) {
        let isWide = room >= Self.width, next = isWide ? Self.width : max(Self.narrow, room.rounded(.down))
        guard span.constant != next else { return }
        span.constant = next
        for line in lines { line.isWide = isWide }
        for row in rows { row.wraps(isWide) }
    }

    func restate() {
        for (row, option) in zip(rows, Self.table.options) { row.show(option) }
    }

    /// Every model wears `pack`, or the app's own cast. A pack is Pro's, which is asked about here and not before.
    private func wear(_ pack: AvatarPack?) {
        guard MarkLooks.current.pack != pack else { return }
        AvatarDoor.wear(pack?.avatars.first) { MarkLookStore.update { $0.pack = pack } }
    }

    /// The names on its rows in order and the one that is chosen, for a check that has no eyes.
    var setTitles: [String] { rows.map(\.option.title) }
    var chosenTitle: String? { rows.first { $0.option.isChosen }?.option.title }
}

/// One line of the table: what stands at the names, and one thing for each of the five levels, at the same places in
/// every line.
@MainActor
final class WelcomeAvatarLine: NSStackView {
    private let widest: NSLayoutConstraint
    var isWide = true {
        didSet {
            orientation = isWide ? .horizontal : .vertical
            alignment = isWide ? .centerY : .leading
            widest.isActive = isWide
        }
    }

    init(names: NSView, levels: [NSView]) {
        let places = NSStackView(
            views: levels.map { level in
                let place = NSView()
                level.translatesAutoresizingMaskIntoConstraints = false
                place.addSubview(level)
                NSLayoutConstraint.activate([
                    level.centerXAnchor.constraint(equalTo: place.centerXAnchor), level.topAnchor.constraint(equalTo: place.topAnchor),
                    level.bottomAnchor.constraint(equalTo: place.bottomAnchor),
                ])
                return place
            })
        widest = places.widthAnchor.constraint(lessThanOrEqualToConstant: 430 * MacTheme.UIScale.factor)
        super.init(frame: .zero)
        translatesAutoresizingMaskIntoConstraints = false
        spacing = MacTheme.Spacing.m
        edgeInsets = NSEdgeInsets(top: 0, left: 16, bottom: 0, right: 16)
        places.distribution = .fillEqually
        places.spacing = 0
        for part in [names, places] { addArrangedSubview(part) }
        names.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        let share = places.widthAnchor.constraint(equalTo: widthAnchor, multiplier: 1, constant: -32)
        share.priority = .init(400)
        NSLayoutConstraint.activate([
            share, widest,
            places.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -16),
        ])
        isWide = true
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }
}

/// One set as a press: a check and its name over its avatars, and a ring round the set that is worn. It takes its place
/// in the key loop and answers Space and Return.
@MainActor
final class WelcomeAvatarRow: NSView {
    private static let side: CGFloat = 54

    private(set) var option: WelcomeAvatars.Option
    private let action: () -> Void
    private let check = NSImageView()
    private let name: NSTextField
    private let detail: NSTextField
    private let pro = NSStackView()
    private(set) lazy var line = makeLine()

    init(_ option: WelcomeAvatars.Option, action: @escaping () -> Void) {
        self.option = option
        self.action = action
        name = RowKit.label(option.title, font: MacTheme.Ramp.font(.panelLabel), color: MacTheme.Color.label)
        detail = RowKit.wrapping(option.line, font: MacTheme.Ramp.font(.panelFootnote), color: MacTheme.Color.secondaryLabel)
        super.init(frame: .zero)
        translatesAutoresizingMaskIntoConstraints = false
        let surface = PressSurface(content: makeContent(), outset: NSEdgeInsets(), radius: MacTheme.Radius.card)
        surface.onPress = action
        addSubview(surface)
        NSLayoutConstraint.activate([
            surface.leadingAnchor.constraint(equalTo: leadingAnchor), surface.trailingAnchor.constraint(equalTo: trailingAnchor),
            surface.topAnchor.constraint(equalTo: topAnchor), surface.bottomAnchor.constraint(equalTo: bottomAnchor),
        ])
        setAccessibilityElement(true)
        setAccessibilityRole(.radioButton)
        setAccessibilityIdentifier("welcome.avatars.\(option.id)")
        show(option)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    /// The line with the air a flame needs over it.
    private func makeContent() -> NSView {
        let content = NSView()
        content.addSubview(line)
        NSLayoutConstraint.activate([
            line.topAnchor.constraint(equalTo: content.topAnchor, constant: 14), line.bottomAnchor.constraint(equalTo: content.bottomAnchor, constant: -8),
            line.leadingAnchor.constraint(equalTo: content.leadingAnchor), line.trailingAnchor.constraint(equalTo: content.trailingAnchor),
        ])
        return content
    }

    private func makeLine() -> WelcomeAvatarLine {
        detail.isSelectable = false
        wraps(true)
        let lock = NSImageView()
        lock.image = NSImage(systemSymbolName: "lock.fill", accessibilityDescription: nil)
        lock.contentTintColor = MacTheme.Color.secondaryLabel
        pro.setViews([lock, MacDialogs.detailLabel(WelcomeAvatars.mark)], in: .leading)
        pro.spacing = MacTheme.Spacing.xs
        for part in [check, lock] { part.setAccessibilityElement(false) }
        let title = NSStackView(views: [name, pro])
        title.spacing = MacTheme.Spacing.s
        let words = NSStackView(views: [title, detail])
        words.orientation = .vertical
        words.alignment = .leading
        words.spacing = 2
        let names = NSStackView(views: [check, words])
        names.spacing = MacTheme.Spacing.s
        return WelcomeAvatarLine(
            names: names,
            levels: option.stands.map { stand in
                let face = AgentFaceView(size: .shown(Self.side), power: AvatarDoor.power)
                face.show(.showing(stand.avatar, at: stand.tier), icon: nil, seed: stand.avatar.rawValue)
                return face
            })
    }

    /// Whether what the set is keeps to the names' column, or has the row's own width over its avatars.
    func wraps(_ isBeside: Bool) {
        detail.preferredMaxLayoutWidth = (isBeside ? 172 : 340) * MacTheme.UIScale.factor
    }

    func show(_ option: WelcomeAvatars.Option) {
        self.option = option
        check.image = NSImage(
            systemSymbolName: option.isChosen ? "checkmark.circle.fill" : "circle", accessibilityDescription: nil)?
            .withSymbolConfiguration(NSImage.SymbolConfiguration(pointSize: 14 * MacTheme.UIScale.factor, weight: .medium))
        check.contentTintColor = option.isChosen ? MacTheme.Color.accent : MacTheme.Color.tertiaryLabel
        pro.isHidden = !option.needsPro
        setAccessibilityLabel(option.spoken)
        setAccessibilityValue(option.isChosen ? 1 : 0)
        needsDisplay = true
    }

    /// The ground its avatars burn on, and the ring round the set that is worn.
    override func draw(_ dirtyRect: NSRect) {
        let ring: CGFloat = option.isChosen ? 2 : 1, radius = MacTheme.Radius.card
        let shape = NSBezierPath(roundedRect: bounds.insetBy(dx: ring / 2, dy: ring / 2), xRadius: radius, yRadius: radius)
        MacTheme.Color.label.withAlphaComponent(0.05).setFill()
        shape.fill()
        shape.lineWidth = ring
        (option.isChosen ? MacTheme.Color.accent : MacTheme.Color.separator).setStroke()
        shape.stroke()
    }

    override var acceptsFirstResponder: Bool { true }
    override var canBecomeKeyView: Bool { true }
    override var focusRingMaskBounds: NSRect { bounds }

    override func drawFocusRingMask() {
        NSBezierPath(roundedRect: bounds, xRadius: MacTheme.Radius.card, yRadius: MacTheme.Radius.card).fill()
    }

    /// Reached with Tab in a window too short for the whole welcome, the row comes into view.
    override func becomeFirstResponder() -> Bool {
        scrollToVisible(bounds)
        return super.becomeFirstResponder()
    }

    override func keyDown(with event: NSEvent) {
        switch event.charactersIgnoringModifiers {
        case " ", "\r": action()
        default: super.keyDown(with: event)
        }
    }

    override func accessibilityPerformPress() -> Bool {
        action()
        return true
    }
}
