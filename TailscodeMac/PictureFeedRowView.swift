import AppKit
import CodingAgentKit
import TailscodeCore

/// The line under a turn's pictures that opens everything the agent worked through: the newest few as a
/// small stack, the words, and how many there are.
@MainActor
final class PictureFeedRowView: NSView {
    private let line: Line

    init(_ reading: PictureFeedLine, context: TranscriptContext) {
        let open = context.openFeed
        let ask = context.requestSmall
        line = Line(reading, ask: { ask?($0) }) { open?(reading.turn) }
        super.init(frame: .zero)
        translatesAutoresizingMaskIntoConstraints = false
        addSubview(line)
        NSLayoutConstraint.activate([
            line.leadingAnchor.constraint(equalTo: leadingAnchor),
            line.trailingAnchor.constraint(lessThanOrEqualTo: trailingAnchor),
            line.topAnchor.constraint(equalTo: topAnchor),
            line.bottomAnchor.constraint(equalTo: bottomAnchor),
        ])
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    func press() { line.onPress() }

    /// The part that is pressed, no wider than what it says.
    final class Line: NSView, KeyboardPressable {
        let onPress: () -> Void

        init(_ reading: PictureFeedLine, ask: @escaping (FileReference) -> Void, onPress: @escaping () -> Void) {
            self.onPress = onPress
            super.init(frame: .zero)
            translatesAutoresizingMaskIntoConstraints = false
            let title = RowKit.label(
                reading.title, font: MacTheme.Ramp.font(.panelFootnote), color: MacTheme.Color.secondaryLabel)
            let count = RowKit.label(
                "\(reading.countWords)  ›", font: MacTheme.Ramp.font(.panelFootnote), color: MacTheme.Color.tertiaryLabel)
            for label in [title, count] {
                label.isSelectable = false
                label.setContentHuggingPriority(.required, for: .horizontal)
            }
            let row = NSStackView(views: [PictureStackView(reading.newest, ask: ask), title, count])
            row.orientation = .horizontal
            row.alignment = .centerY
            row.spacing = 8
            row.translatesAutoresizingMaskIntoConstraints = false
            addSubview(row)
            NSLayoutConstraint.activate([
                row.leadingAnchor.constraint(equalTo: leadingAnchor),
                row.trailingAnchor.constraint(equalTo: trailingAnchor),
                row.topAnchor.constraint(equalTo: topAnchor, constant: 2),
                row.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -2),
            ])
            HoverPlate.attach(
                to: self, placement: .behind(NSEdgeInsets(top: 1, left: 6, bottom: 1, right: 6)), radius: 6)
            setAccessibilityElement(true)
            setAccessibilityRole(.button)
            setAccessibilityLabel(reading.spoken)
        }

        @available(*, unavailable)
        required init?(coder: NSCoder) { fatalError() }

        override func hitTest(_ point: NSPoint) -> NSView? { super.hitTest(point) == nil ? nil : self }
        override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
        override var acceptsFirstResponder: Bool { NSApp.isFullKeyboardAccessEnabled }
        override var canBecomeKeyView: Bool { NSApp.isFullKeyboardAccessEnabled }
        override var focusRingMaskBounds: NSRect { bounds }
        override func drawFocusRingMask() {
            NSBezierPath(roundedRect: bounds, xRadius: 6, yRadius: 6).fill()
        }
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
}

/// A turn's newest pictures as small overlapping tiles, the newest on top. It asks for the ones it does
/// not have and draws again when they land.
@MainActor
private final class PictureStackView: NSView {
    private static let thumb: CGFloat = 22
    /// How far each picture stands out from under the one before it.
    private static let step: CGFloat = 13

    private let files: [FileReference]
    private let ask: (FileReference) -> Void

    init(_ files: [FileReference], ask: @escaping (FileReference) -> Void) {
        self.files = files
        self.ask = ask
        super.init(frame: .zero)
        setContentHuggingPriority(.required, for: .horizontal)
        setAccessibilityElement(false)
        NotificationCenter.default.addObserver(
            self, selector: #selector(landed), name: PictureSmall.landed, object: nil)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    override var isFlipped: Bool { true }

    override var intrinsicContentSize: NSSize {
        NSSize(width: Self.thumb + CGFloat(max(0, files.count - 1)) * Self.step, height: Self.thumb)
    }

    @objc private func landed(_ note: Notification) {
        guard let key = note.userInfo?[PictureSmall.keyInfo] as? String,
            files.contains(where: { PictureSmall.key($0) == key })
        else { return }
        needsDisplay = true
    }

    override func draw(_ dirtyRect: NSRect) {
        for (index, file) in files.enumerated() {
            let place = NSRect(x: CGFloat(index) * Self.step, y: 0, width: Self.thumb, height: Self.thumb)
            if index > 0 {
                MacTheme.Color.canvas.setFill()
                NSBezierPath(roundedRect: place.insetBy(dx: -1.5, dy: -1.5), xRadius: 6.5, yRadius: 6.5).fill()
            }
            let picture = PictureSmall.shared.picture(file)
            if picture == nil { ask(file) }
            PictureTilePaint.draw(
                picture, in: place, radius: 5, ground: MacTheme.Color.secondaryLabel.withAlphaComponent(0.22))
        }
    }
}
