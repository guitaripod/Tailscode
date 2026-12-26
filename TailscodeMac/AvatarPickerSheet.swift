import AppKit
import TailscodeCore

/// The picker: what the thing wears now, large, small as a list draws it and as a face, and under it every
/// avatar of the app by its kind, for the thing itself or for the decoration in its corner. A press wears it at
/// once, everywhere; one from a pack asks for Pro first where the copy sells it (`AvatarDoor`).
@MainActor
final class AvatarPickerSheet: NSObject {
    private(set) static var current: AvatarPickerSheet?

    static let size = NSSize(width: 640, height: 720)

    let sheet: NSWindow
    private let subject: MarkSubject
    private(set) var slot = MarkSlot.icon
    private let stage = AvatarStageView()
    private let slots = NSSegmentedControl(
        labels: MarkSlot.allCases.map(\.title), trackingMode: .selectOne, target: nil, action: nil)
    private let search = HeardSearchField()
    private let reset = NSButton(title: MarkLookWords.reset, target: nil, action: nil)
    private let done = NSButton(title: Localized.text("Done"), target: nil, action: nil)
    let shelves = AvatarShelvesView()

    static func present(_ subject: MarkSubject, over host: NSWindow) {
        current?.close()
        let picker = AvatarPickerSheet(subject)
        current = picker
        host.beginSheet(picker.sheet) { _ in if current === picker { current = nil } }
        picker.sheet.makeFirstResponder(picker.search)
    }

    init(_ subject: MarkSubject) {
        self.subject = subject
        sheet = NSWindow(
            contentRect: NSRect(origin: .zero, size: Self.size), styleMask: [.titled, .resizable], backing: .buffered,
            defer: false)
        sheet.isReleasedWhenClosed = false
        sheet.title = "\(subject.title), \(MarkLookWords.pageTitle)"
        sheet.contentMinSize = NSSize(width: 460, height: 480)
        sheet.appearance = MacTheme.Chrome.appearance
        super.init()
        build()
        NotificationCenter.default.addObserver(
            self, selector: #selector(looksChanged), name: MarkLookStore.didChange, object: nil)
        draw()
    }

    private func build() {
        let content = NSView()
        sheet.contentView = content
        let title = RowKit.label(subject.title, font: MacTheme.Ramp.font(.panelTitle), color: MacTheme.Color.label)
        let under = MacDialogs.detailLabel(MarkLookWords.pageTitle)
        let words = NSStackView(views: [title, under])
        words.orientation = .vertical
        words.alignment = .leading
        words.spacing = 1
        for button in [reset, done] {
            button.bezelStyle = .rounded
            button.target = self
            button.setContentHuggingPriority(.required, for: .horizontal)
        }
        reset.action = #selector(resetPressed)
        done.action = #selector(donePressed)
        done.keyEquivalent = "\u{1b}"
        let head = NSStackView(views: [words, NSView(), reset, done])
        head.orientation = .horizontal
        head.spacing = MacTheme.Spacing.s

        slots.target = self
        slots.action = #selector(slotChanged)
        slots.selectedSegment = 0
        slots.setAccessibilityLabel(MarkLookWords.pageTitle)
        slots.setContentHuggingPriority(.required, for: .horizontal)
        search.placeholderString = MarkLookWords.searchAvatars
        search.setAccessibilityLabel(MarkLookWords.searchAvatars)
        search.onWords = { [weak self] in self?.draw() }
        let tools = NSStackView(views: [slots, search])
        tools.orientation = .horizontal
        tools.spacing = MacTheme.Spacing.m

        shelves.onPick = { [weak self] pick in self?.wear(pick) }
        let scroll = NSScrollView()
        scroll.drawsBackground = false
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        scroll.contentView = RowKit.FlippedClip()
        scroll.contentView.drawsBackground = false
        scroll.documentView = shelves
        shelves.autoresizingMask = [.width]

        let edge = MacTheme.Spacing.l
        for view in [head, stage, tools, scroll] {
            view.translatesAutoresizingMaskIntoConstraints = false
            content.addSubview(view)
            NSLayoutConstraint.activate([
                view.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: edge),
                view.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -edge),
            ])
        }
        NSLayoutConstraint.activate([
            head.topAnchor.constraint(equalTo: content.topAnchor, constant: edge),
            stage.topAnchor.constraint(equalTo: head.bottomAnchor, constant: MacTheme.Spacing.m),
            tools.topAnchor.constraint(equalTo: stage.bottomAnchor, constant: MacTheme.Spacing.m),
            scroll.topAnchor.constraint(equalTo: tools.bottomAnchor, constant: MacTheme.Spacing.s),
            scroll.bottomAnchor.constraint(equalTo: content.bottomAnchor),
        ])
    }

    @objc private func slotChanged() {
        MarkSlot(rawValue: slots.selectedSegment).map(turn)
    }

    @objc private func resetPressed() { choose(MarkChoice()) }
    @objc private func donePressed() { close() }

    @objc private nonisolated func looksChanged() {
        DispatchQueue.main.async { [weak self] in MainThread.call { self?.refresh() } }
    }

    func close() {
        if let host = sheet.sheetParent { host.endSheet(sheet) }
        sheet.orderOut(nil)
        if Self.current === self { Self.current = nil }
    }

    func turn(to next: MarkSlot) {
        guard next != slot else { return }
        slot = next
        slots.selectedSegment = next.rawValue
        draw()
    }

    func find(_ words: String) {
        search.stringValue = words
        draw()
    }

    private var choice: MarkChoice { MarkLooks.current.choice(for: subject) }

    private func choose(_ next: MarkChoice) {
        let subject = self.subject
        MarkLookStore.update { $0.set(next, for: subject) }
        refresh()
    }

    /// What a cell stands for: a character, what the app would put there by itself, or nothing at all.
    enum Pick: Equatable {
        case automatic
        case none
        case mark(BrandMark)
    }

    func wear(_ pick: Pick) {
        switch pick {
        case .automatic: choose(slot.choosing(nil, in: choice))
        case .mark(let mark):
            AvatarDoor.wear(mark) { [weak self] in
                self.map { $0.choose($0.slot.choosing(mark, in: $0.choice)) }
            }
        case .none:
            var next = choice
            next.badge = .none
            choose(next)
        }
    }

    private func draw() {
        let query = search.stringValue
        var first: [AvatarCell.Face] = []
        if query.trimmingCharacters(in: .whitespaces).isEmpty {
            first.append(AvatarCell.Face(pick: .automatic, words: MarkLookWords.automatic, mark: slot == .icon ? subject.automatic() : nil))
            if slot == .decoration {
                first.append(AvatarCell.Face(pick: .none, words: MarkLookWords.noDecoration, mark: nil))
            }
        }
        let kinds = MarkSlot.shelves(query).map { shelf in
            (title: String?.some(shelf.cast.title), faces: shelf.marks.map {
                AvatarCell.Face(pick: .mark($0), words: $0.character, mark: $0)
            })
        }
        shelves.show((first.isEmpty ? [] : [(title: nil, faces: first)]) + kinds)
        refresh()
    }

    /// The stage and the lit cell, as the choice stands now.
    private func refresh() {
        let choice = self.choice
        let slot = self.slot
        shelves.light { pick in
            switch pick {
            case .automatic: return slot.isChosen(nil, in: choice)
            case .mark(let mark): return slot.isChosen(mark, in: choice)
            case .none: return choice.badge == .none
            }
        }
        reset.isEnabled = !choice.isAutomatic
        stage.show(subject)
    }
}

/// What the thing wears now: its avatar large, its name as a list draws it, and its face.
@MainActor
final class AvatarStageView: NSView {
    private let large = MarkLookView(nil, side: 96)
    private let small = MarkLookView(nil, side: 16)
    private let name = RowKit.label("", font: MacTheme.Ramp.font(.rowTitleStrong), color: MacTheme.Color.label)
    private let detail = MacDialogs.detailLabel("", wraps: true)
    private let face = AgentFaceView(size: .peek)

    init() {
        super.init(frame: .zero)
        let sample = NSStackView(views: [small, name])
        sample.orientation = .horizontal
        sample.spacing = 6
        let words = NSStackView(views: [sample, detail])
        words.orientation = .vertical
        words.alignment = .leading
        words.spacing = 8
        let line = NSStackView(views: [large, words, NSView(), face])
        line.orientation = .horizontal
        line.alignment = .centerY
        line.spacing = 18
        line.translatesAutoresizingMaskIntoConstraints = false
        addSubview(line)
        for mark in [large, small] {
            mark.setContentHuggingPriority(.required, for: .horizontal)
            mark.setContentCompressionResistancePriority(.required, for: .horizontal)
            mark.setContentCompressionResistancePriority(.required, for: .vertical)
        }
        words.setContentHuggingPriority(.defaultLow, for: .horizontal)
        NSLayoutConstraint.activate([
            line.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 18),
            line.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -22),
            line.topAnchor.constraint(equalTo: topAnchor, constant: 16),
            line.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -16),
        ])
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    override func draw(_ dirtyRect: NSRect) {
        MacTheme.Color.label.withAlphaComponent(0.05).setFill()
        NSBezierPath(roundedRect: bounds, xRadius: 14, yRadius: 14).fill()
    }

    func show(_ subject: MarkSubject) {
        let look = subject.look()
        large.look = look
        small.look = look
        name.stringValue = subject.title
        detail.stringValue = subject.detail()
        face.show(subject.crest(), icon: nil, seed: "icons")
    }
}

/// The characters by their kind, in even cells across the width there is.
@MainActor
final class AvatarShelvesView: NSView {
    private static let gap: CGFloat = 4

    private let cell: NSSize
    private let mark: CGFloat
    /// How tall the shelves are at the width they have, for a page that lays them out with others.
    private var needed: CGFloat = 0 {
        didSet { if needed != oldValue { invalidateIntrinsicContentSize() } }
    }

    /// - Parameters:
    ///   - cell: The least a cell is wide, and how tall it is.
    ///   - mark: How large the avatar stands in it.
    init(cell: NSSize = NSSize(width: 76, height: 76), mark: CGFloat = 38) {
        self.cell = cell
        self.mark = mark
        super.init(frame: .zero)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    override var intrinsicContentSize: NSSize { NSSize(width: NSView.noIntrinsicMetric, height: needed) }

    var onPick: ((AvatarPickerSheet.Pick) -> Void)?
    private var shelves: [(title: NSTextField?, cells: [AvatarCell])] = []

    override var isFlipped: Bool { true }

    var cells: [AvatarCell] { shelves.flatMap(\.cells) }

    func show(_ next: [(title: String?, faces: [AvatarCell.Face])]) {
        subviews.forEach { $0.removeFromSuperview() }
        shelves = next.map { shelf in
            let title = shelf.title.map(MacDialogs.sectionHeader)
            title.map(addSubview)
            let cells = shelf.faces.map { face in
                let cell = AvatarCell(face, side: mark) { [weak self] in self?.onPick?(face.pick) }
                addSubview(cell)
                return cell
            }
            return (title, cells)
        }
        place()
    }

    func light(_ isLit: (AvatarPickerSheet.Pick) -> Bool) {
        for cell in cells { cell.isLit = isLit(cell.face.pick) }
    }

    override func setFrameSize(_ newSize: NSSize) {
        let isWider = newSize.width != frame.width
        super.setFrameSize(newSize)
        if isWider { place() }
    }

    private func place() {
        let columns = max(1, Int((bounds.width + Self.gap) / (cell.width + Self.gap)))
        let wide = floor((bounds.width - CGFloat(columns - 1) * Self.gap) / CGFloat(columns))
        guard wide > 0 else { return }
        var top: CGFloat = 4
        for shelf in shelves {
            if let title = shelf.title {
                let height = ceil(title.intrinsicContentSize.height)
                title.frame = NSRect(x: 2, y: top + 10, width: bounds.width - 4, height: height)
                top += 10 + height + 6
            }
            for (index, made) in shelf.cells.enumerated() {
                made.frame = NSRect(
                    x: CGFloat(index % columns) * (wide + Self.gap), y: top + CGFloat(index / columns) * (cell.height + Self.gap),
                    width: wide, height: cell.height)
            }
            top += CGFloat((shelf.cells.count + columns - 1) / columns) * (cell.height + Self.gap) + 6
        }
        needed = top
        guard translatesAutoresizingMaskIntoConstraints else { return }
        let height = max(top + 16, enclosingScrollView?.contentSize.height ?? 0)
        if frame.height != height { super.setFrameSize(NSSize(width: frame.width, height: height)) }
    }
}

/// One character to wear, or the word for wearing none.
@MainActor
final class AvatarCell: NSView, KeyboardPressable {
    struct Face: Equatable {
        let pick: AvatarPickerSheet.Pick
        let words: String
        let mark: BrandMark?
    }

    let face: Face
    private let side: CGFloat
    private let onPress: () -> Void
    var isLit = false {
        didSet {
            guard isLit != oldValue else { return }
            setAccessibilityValue(isLit ? NSNumber(value: true) : nil)
            needsDisplay = true
        }
    }

    /// A second line under the name, for a cell tall enough to have one.
    var detail: String? {
        didSet {
            guard detail != oldValue else { return }
            setAccessibilityLabel([face.words, detail].compactMap(\.self).joined(separator: ", "))
            needsDisplay = true
        }
    }

    init(_ face: Face, side: CGFloat = 38, onPress: @escaping () -> Void) {
        self.face = face
        self.side = side
        self.onPress = onPress
        super.init(frame: .zero)
        toolTip = face.words
        setAccessibilityElement(true)
        setAccessibilityRole(.button)
        setAccessibilityLabel(face.words)
        HoverPlate.attach(to: self, placement: .over, radius: 10)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    override var isFlipped: Bool { true }
    override var acceptsFirstResponder: Bool { NSApp.isFullKeyboardAccessEnabled }
    override var canBecomeKeyView: Bool { NSApp.isFullKeyboardAccessEnabled }
    override var focusRingMaskBounds: NSRect { bounds }
    override func drawFocusRingMask() { NSBezierPath(roundedRect: bounds, xRadius: 10, yRadius: 10).fill() }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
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

    override func draw(_ dirtyRect: NSRect) {
        if isLit {
            let shape = NSBezierPath(roundedRect: bounds.insetBy(dx: 1, dy: 1), xRadius: 10, yRadius: 10)
            MacTheme.Color.accent.withAlphaComponent(0.14).setFill()
            shape.fill()
            shape.lineWidth = 2
            MacTheme.Color.accent.setStroke()
            shape.stroke()
        }
        let square = CGRect(x: (bounds.width - side) / 2, y: 9, width: side, height: side)
        if let mark = face.mark, let context = NSGraphicsContext.current?.cgContext {
            let ink = MacTheme.Color.brandMark(mark)
            MarkPaint.draw(MarkLook(mark), in: square, context: context, mark: ink, badge: ink)
        } else {
            centre(
                face.pick == .none ? "∅" : "✦", in: square, font: .systemFont(ofSize: 24),
                color: MacTheme.Color.secondaryLabel)
        }
        centre(
            face.words, in: CGRect(x: 4, y: square.maxY + 5, width: bounds.width - 8, height: 16),
            font: .systemFont(ofSize: 11), color: MacTheme.Color.secondaryLabel)
        guard let detail else { return }
        centre(
            detail, in: CGRect(x: 4, y: square.maxY + 20, width: bounds.width - 8, height: 16),
            font: .systemFont(ofSize: 10, weight: .medium), color: MacTheme.Color.accent)
    }

    private func centre(_ words: String, in place: CGRect, font: NSFont, color: NSColor) {
        let line = NSMutableParagraphStyle()
        line.alignment = .center
        line.lineBreakMode = .byTruncatingTail
        let drawn = NSAttributedString(
            string: words, attributes: [.font: font, .foregroundColor: color, .paragraphStyle: line])
        let height = ceil(drawn.size().height)
        drawn.draw(in: CGRect(x: place.minX, y: place.midY - height / 2, width: place.width, height: height))
    }
}
