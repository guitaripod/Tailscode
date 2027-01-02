import AppKit
import TailscodeCore

/// The looks of the chat list side by side, each a small list drawn by the real row: four across
/// where there is room, two by two where there is not. Settings and a newcomer's first machine show
/// the same picker.
@MainActor
final class ChatLookPicker: NSView {
    var onPick: ((ChatRowPreset) -> Void)?

    private let tiles = ChatRowPreset.allCases.map { ChatLookTile($0) }
    private let lines = NSStackView()
    private var across = 0

    private static let gap = MacTheme.Spacing.m
    /// Where four tiles still show their rows at a size somebody can read.
    private static let wideEnough: CGFloat = 560

    init() {
        super.init(frame: .zero)
        translatesAutoresizingMaskIntoConstraints = false
        lines.orientation = .vertical
        lines.alignment = .leading
        lines.spacing = Self.gap
        lines.translatesAutoresizingMaskIntoConstraints = false
        addSubview(lines)
        NSLayoutConstraint.activate([
            lines.topAnchor.constraint(equalTo: topAnchor),
            lines.bottomAnchor.constraint(equalTo: bottomAnchor),
            lines.leadingAnchor.constraint(equalTo: leadingAnchor),
            lines.trailingAnchor.constraint(equalTo: trailingAnchor),
        ])
        for (index, tile) in tiles.enumerated() {
            tile.onPress = { [weak self, weak tile] in tile.map { self?.onPick?($0.preset) } }
            tile.onStep = { [weak self] step in self?.take(index + step) }
        }
        setAccessibilityElement(true)
        setAccessibilityRole(.radioGroup)
        setAccessibilityLabel(ChatListSettingsWords.rowsTitle)
        arrange(tiles.count)
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    /// Marks the look that is on.
    func show(_ chosen: ChatRowPreset) {
        for tile in tiles { tile.isOn = tile.preset == chosen }
    }

    /// The tile the keyboard is on, for a page that takes the picker out and puts it back.
    var focused: NSView? { tiles.first { $0.window?.firstResponder === $0 } }

    /// How many chats each look shows at a time, for a harness that proves the four differ.
    var counts: [Int] { tiles.map(\.fits) }

    override func accessibilityChildren() -> [Any]? { tiles }

    private func take(_ index: Int) {
        guard tiles.indices.contains(index) else { return }
        window?.makeFirstResponder(tiles[index])
        onPick?(tiles[index].preset)
    }

    override func setFrameSize(_ newSize: NSSize) {
        super.setFrameSize(newSize)
        if newSize.width > 0 { arrange(newSize.width >= Self.wideEnough ? tiles.count : 2) }
    }

    private func arrange(_ count: Int) {
        guard count != across else { return }
        across = count
        lines.arrangedSubviews.forEach { $0.removeFromSuperview() }
        for start in stride(from: 0, to: tiles.count, by: count) {
            let line = NSStackView(views: Array(tiles[start..<min(start + count, tiles.count)]))
            line.orientation = .horizontal
            line.spacing = Self.gap
            line.distribution = .fillEqually
            line.alignment = .top
            lines.addArrangedSubview(line)
            line.widthAnchor.constraint(equalTo: lines.widthAnchor).isActive = true
        }
    }
}

/// One look: a small list of real rows, cut off at its foot the way a list runs on past a window,
/// with the look's name and how many chats it shows at a time.
@MainActor
final class ChatLookTile: NSView {
    let preset: ChatRowPreset
    var onPress: (() -> Void)?
    /// An arrow key, a step to the look before or after this one.
    var onStep: ((Int) -> Void)?
    private(set) var fits = 0

    private let screen = ChatLookScreen()
    private let page = ChatLookPage()
    private let fade = CAGradientLayer()
    private let name = NSTextField(labelWithString: "")
    private let count = NSTextField(labelWithString: "")
    private let check = NSImageView()
    private let rows = ChatLookPreview.rows()
    private let vocabulary = ChatListFixture.vocabulary()
    private var cells: [SidebarSessionCell] = []
    private var laidFor: NSSize = .zero

    private static let screenHeight: CGFloat = 212
    /// The width of the sidebar a tile is a picture of.
    private static let listWidth: CGFloat = 290
    private static let margin: CGFloat = 10

    init(_ preset: ChatRowPreset) {
        self.preset = preset
        super.init(frame: .zero)
        build()
        fill()
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    var isOn = false {
        didSet { if isOn != oldValue { ring() } }
    }

    override var isFlipped: Bool { true }

    private func build() {
        screen.wantsLayer = true
        screen.layer?.cornerRadius = MacTheme.Radius.control
        screen.layer?.cornerCurve = .continuous
        screen.layer?.masksToBounds = true
        screen.addSubview(page)
        screen.layer?.addSublayer(fade)
        name.stringValue = preset.title
        name.font = MacTheme.Ramp.font(.rowTitleUnread)
        name.lineBreakMode = .byTruncatingTail
        count.font = MacTheme.Ramp.font(.panelFootnote)
        count.textColor = MacTheme.Color.secondaryLabel
        count.lineBreakMode = .byTruncatingTail
        for label in [name, count] { label.setContentCompressionResistancePriority(.defaultLow, for: .horizontal) }
        check.symbolConfiguration = .init(pointSize: 14 * MacTheme.UIScale.factor, weight: .regular)
        check.setContentHuggingPriority(.required, for: .horizontal)
        for view in [screen, name, count, check] as [NSView] {
            view.translatesAutoresizingMaskIntoConstraints = false
            addSubview(view)
        }
        NSLayoutConstraint.activate([
            screen.topAnchor.constraint(equalTo: topAnchor),
            screen.leadingAnchor.constraint(equalTo: leadingAnchor),
            screen.trailingAnchor.constraint(equalTo: trailingAnchor),
            screen.heightAnchor.constraint(equalToConstant: Self.screenHeight),
            name.topAnchor.constraint(equalTo: screen.bottomAnchor, constant: MacTheme.Spacing.s),
            name.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 2),
            name.trailingAnchor.constraint(lessThanOrEqualTo: check.leadingAnchor, constant: -4),
            count.topAnchor.constraint(equalTo: name.bottomAnchor, constant: 1),
            count.leadingAnchor.constraint(equalTo: name.leadingAnchor),
            count.trailingAnchor.constraint(lessThanOrEqualTo: check.leadingAnchor, constant: -4),
            count.bottomAnchor.constraint(equalTo: bottomAnchor),
            check.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -2),
            check.topAnchor.constraint(equalTo: name.topAnchor),
        ])
        toolTip = preset.explanation
        setAccessibilityElement(true)
        setAccessibilityRole(.radioButton)
        setAccessibilityLabel(preset.title)
        setAccessibilityHelp(preset.explanation)
        ring()
    }

    private func fill() {
        cells = rows.map { row in
            let cell = SidebarSessionCell()
            cell.standStill()
            cell.configure(with: row.model, marked: false, dress: dress(row))
            page.addSubview(cell)
            return cell
        }
    }

    private func dress(_ row: ChatListFixture.Row) -> SidebarRowDress {
        SidebarRowDress(vocabulary: vocabulary, section: row.section, news: row.news, preset: preset)
    }

    private func ring() {
        effectiveAppearance.performAsCurrentDrawingAppearance {
            let ground = MacTheme.Color.canvas
            screen.layer?.backgroundColor = ground.cgColor
            screen.layer?.borderWidth = isOn ? 2.5 : 1
            screen.layer?.borderColor = (isOn ? MacTheme.Color.accent : MacTheme.Color.separator).cgColor
            fade.colors = [ground.withAlphaComponent(0).cgColor, ground.cgColor]
        }
        check.image = NSImage(
            systemSymbolName: isOn ? "checkmark.circle.fill" : "circle", accessibilityDescription: nil)
        check.contentTintColor = isOn ? MacTheme.Color.accent : MacTheme.Color.tertiaryLabel
        name.textColor = MacTheme.Color.label
        setAccessibilityValue(isOn)
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        ring()
    }

    override func layout() {
        super.layout()
        guard screen.bounds.width > 0, screen.bounds.size != laidFor else { return }
        laidFor = screen.bounds.size
        placeRows()
    }

    /// Lays the rows out at the sidebar's own width and draws the page they stand on smaller, so a
    /// tile is the list as it is and never a list squeezed to the tile's width.
    private func placeRows() {
        let scale = min(0.75, max(0.44, laidFor.width / Self.listWidth))
        let size = NSSize(width: laidFor.width / scale, height: laidFor.height / scale)
        page.setFrameSize(laidFor)
        page.setBoundsSize(size)
        let width = size.width - Self.margin * 2
        var y = Self.margin
        var heights: [Double] = []
        for (row, cell) in zip(rows, cells) {
            let height = SidebarSessionCell.height(for: row.model, dress: dress(row), width: width)
            cell.frame = NSRect(x: Self.margin, y: y, width: width, height: height)
            cell.isHidden = y > size.height
            y += height
            heights.append(Double(height))
        }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        fade.frame = CGRect(x: 0, y: laidFor.height - 26, width: laidFor.width, height: 26)
        CATransaction.commit()
        fits = ChatLookPreview.fits(heights, in: Double(Self.listHeight))
        count.stringValue = ChatListSettingsWords.fits(fits)
        setAccessibilityLabel("\(preset.title), \(count.stringValue)")
    }

    /// The height the chat list's rows have in the window it is in, its search field and headings
    /// left out.
    private static var listHeight: CGFloat {
        let chats = NSApp.windows.first { $0.windowController is MainWindowController }
        return max(420, (chats?.contentLayoutRect.height ?? 800) - 120)
    }

    override var acceptsFirstResponder: Bool { true }
    override var canBecomeKeyView: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override var focusRingMaskBounds: NSRect { screen.frame }

    override func drawFocusRingMask() {
        NSBezierPath(
            roundedRect: screen.frame, xRadius: MacTheme.Radius.control, yRadius: MacTheme.Radius.control).fill()
    }

    override func hitTest(_ point: NSPoint) -> NSView? {
        super.hitTest(point) == nil ? nil : self
    }

    override func mouseDown(with event: NSEvent) {
        alphaValue = 0.7
    }

    override func mouseUp(with event: NSEvent) {
        alphaValue = 1
        guard bounds.contains(convert(event.locationInWindow, from: nil)) else { return }
        onPress?()
    }

    override func keyDown(with event: NSEvent) {
        switch event.specialKey {
        case .leftArrow?, .upArrow?: onStep?(-1)
        case .rightArrow?, .downArrow?: onStep?(1)
        default:
            guard event.charactersIgnoringModifiers == " " else { return super.keyDown(with: event) }
            onPress?()
        }
    }

    override func accessibilityPerformPress() -> Bool {
        onPress?()
        return true
    }
}

/// The ground a tile's rows stand on, counted from its top.
private final class ChatLookScreen: NSView {
    override var isFlipped: Bool { true }
}

/// The list itself, drawn smaller by giving it more room inside than it takes outside.
private final class ChatLookPage: NSView {
    override var isFlipped: Bool { true }
}
