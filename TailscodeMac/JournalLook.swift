import AppKit
import TailscodeCore
import TailscodeMetal

/// What the Journal is set in on the Mac: a newspaper's face for what is read, the app's own for
/// what is counted.
@MainActor
enum JournalLook {
    static let cardRadius: CGFloat = 16
    static let tileSide: CGFloat = 30
    static let columnWidth: CGFloat = 760

    /// The colours of the lights over the lake, for a mark that says who wrote.
    static let lights: [NSColor] = [0x3FD9C4, 0x4A9DFF, 0x8F6BFF, 0xFF5FA8, 0xFF9A55].map {
        NSColor(srgbRed: CGFloat(($0 >> 16) & 255) / 255, green: CGFloat(($0 >> 8) & 255) / 255, blue: CGFloat($0 & 255) / 255, alpha: 1)
    }

    static var isStill: Bool { NSWorkspace.shared.accessibilityDisplayShouldReduceMotion }

    private static func face(_ size: CGFloat, _ weight: NSFont.Weight, _ design: NSFontDescriptor.SystemDesign) -> NSFont {
        let size = size * MacTheme.UIScale.factor
        let plain = NSFont.systemFont(ofSize: size, weight: weight)
        return plain.fontDescriptor.withDesign(design).flatMap { NSFont(descriptor: $0, size: size) } ?? plain
    }

    static func chapter() -> NSFont { face(20, .bold, .serif) }
    static func figure(_ size: CGFloat = 24) -> NSFont { face(size, .bold, .rounded) }
    static func small(_ weight: NSFont.Weight = .regular) -> NSFont {
        .monospacedDigitSystemFont(ofSize: 11.5 * MacTheme.UIScale.factor, weight: weight)
    }
    static func text() -> NSFont { .systemFont(ofSize: 13.5 * MacTheme.UIScale.factor) }

    static func headline(on view: NSView) -> InkStyle {
        ink(face(36, .bold, .serif), MacTheme.Color.label, on: view, leading: 0.98, tracking: -0.4)
    }

    static func lede(on view: NSView) -> InkStyle {
        ink(face(17, .regular, .serif), MacTheme.Color.label.withAlphaComponent(0.74), on: view, leading: 1.1)
    }

    static func line(on view: NSView) -> InkStyle { ink(text(), MacTheme.Color.label, on: view) }

    /// A colour is only a number once it is known on which ground it is read.
    static func resolved(_ color: NSColor, on view: NSView) -> CGColor {
        var plain = color.cgColor
        view.effectiveAppearance.performAsCurrentDrawingAppearance { plain = (color.usingColorSpace(.sRGB) ?? color).cgColor }
        return plain
    }

    private static func ink(
        _ font: NSFont, _ color: NSColor, on view: NSView, leading: CGFloat = 1, tracking: CGFloat = 0
    ) -> InkStyle {
        InkStyle(
            font: font as CTFont, ink: resolved(color, on: view),
            dim: resolved(MacTheme.Color.secondaryLabel.withAlphaComponent(0.34), on: view), leading: leading, tracking: tracking)
    }

    static func tint(_ kind: JournalKind) -> NSColor {
        switch kind {
        case .feature: .systemPurple
        case .repair: .systemOrange
        case .design: .systemPink
        case .speed: .systemYellow
        case .writing: .systemTeal
        case .release: .systemGreen
        case .upkeep: .systemMint
        case .research: .systemBlue
        }
    }

    static func symbol(_ name: String, size: CGFloat, weight: NSFont.Weight = .semibold) -> NSImage? {
        (NSImage(systemSymbolName: name, accessibilityDescription: nil) ?? NSImage(systemSymbolName: "sparkles", accessibilityDescription: nil))?
            .withSymbolConfiguration(.init(pointSize: size * MacTheme.UIScale.factor, weight: weight))
    }

    /// A card with something in it, that far from every edge.
    static func card(_ content: NSView, inset: CGFloat = 0, stroke: NSColor? = nil) -> NSView {
        let card = NSView()
        card.translatesAutoresizingMaskIntoConstraints = false
        RowKit.ground(
            behind: card, fill: MacTheme.Color.canvasRaised, stroke: stroke ?? MacTheme.Color.separator, radius: cardRadius)
        content.pinned(in: card, inset: inset)
        return card
    }
}

extension NSView {
    /// Puts this view inside another, edge to edge or that far from every edge.
    func pinned(in host: NSView, inset: CGFloat = 0) {
        translatesAutoresizingMaskIntoConstraints = false
        host.addSubview(self)
        NSLayoutConstraint.activate([
            topAnchor.constraint(equalTo: host.topAnchor, constant: inset), bottomAnchor.constraint(equalTo: host.bottomAnchor, constant: -inset),
            leadingAnchor.constraint(equalTo: host.leadingAnchor, constant: inset),
            trailingAnchor.constraint(equalTo: host.trailingAnchor, constant: -inset),
        ])
    }
}

extension InkView.Words {
    /// The page's words as ink shows them.
    init(_ words: JournalBoard.Words, lines: Int) {
        switch words {
        case .awaited: self = .awaited(lines: lines)
        case .writing(let text): self = .writing(text)
        case .settled(let text): self = .settled(text)
        case .standIn(let text): self = .standIn(text)
        }
    }
}

/// A line of the lights' colours as long as its share, which uncovers colours that stand still.
final class JournalBar: NSView {
    var level: Double { didSet { if level != oldValue { needsDisplay = true } } }

    init(level: Double) {
        self.level = level
        super.init(frame: .zero)
        translatesAutoresizingMaskIntoConstraints = false
        heightAnchor.constraint(equalToConstant: 4).isActive = true
        setAccessibilityElement(false)
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    override func draw(_ dirtyRect: NSRect) {
        MacTheme.Color.secondaryLabel.withAlphaComponent(0.16).setFill()
        NSBezierPath(roundedRect: bounds, xRadius: 2, yRadius: 2).fill()
        guard level > 0 else { return }
        let long = max(bounds.width * min(level, 1), 4), isRight = userInterfaceLayoutDirection == .rightToLeft
        let rect = NSRect(x: isRight ? bounds.width - long : 0, y: 0, width: long, height: bounds.height)
        NSBezierPath(roundedRect: rect, xRadius: 2, yRadius: 2).addClip()
        NSGradient(colors: JournalLook.lights)?.draw(in: bounds, angle: isRight ? 180 : 0)
    }
}

/// Chips that break where the width ends.
final class JournalFlow: NSView {
    private var chips: [NSView] = []
    private var tall: CGFloat = 0
    private var laidWidth: CGFloat = 0
    private let gap: CGFloat = 8

    override var isFlipped: Bool { true }

    func set(_ views: [NSView]) {
        chips.forEach { $0.removeFromSuperview() }
        chips = views
        for view in views {
            view.translatesAutoresizingMaskIntoConstraints = true
            addSubview(view)
        }
        laidWidth = 0
        needsLayout = true
    }

    override var intrinsicContentSize: NSSize { NSSize(width: NSView.noIntrinsicMetric, height: tall) }

    override func layout() {
        super.layout()
        guard bounds.width > 0, bounds.width != laidWidth else { return }
        laidWidth = bounds.width
        var at = NSPoint.zero
        var row: CGFloat = 0
        for chip in chips {
            var size = chip.fittingSize
            size.width = min(size.width, bounds.width)
            if at.x > 0, at.x + size.width > bounds.width {
                at = NSPoint(x: 0, y: at.y + row + gap)
                row = 0
            }
            let x = userInterfaceLayoutDirection == .rightToLeft ? bounds.width - at.x - size.width : at.x
            chip.frame = NSRect(origin: NSPoint(x: x, y: at.y), size: size)
            at.x += size.width + gap
            row = max(row, size.height)
        }
        let next = chips.isEmpty ? 0 : at.y + row
        guard next != tall else { return }
        tall = next
        invalidateIntrinsicContentSize()
    }
}

/// Tiles side by side in columns of one width, in two rows where one would cut them short.
final class JournalTiles: NSView {
    private let tiles: [NSView]
    private var tall: CGFloat = 0
    private let gap: CGFloat = 12

    init(_ tiles: [NSView]) {
        self.tiles = tiles
        super.init(frame: .zero)
        for tile in tiles {
            tile.translatesAutoresizingMaskIntoConstraints = true
            addSubview(tile)
        }
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    override var isFlipped: Bool { true }
    override var intrinsicContentSize: NSSize { NSSize(width: NSView.noIntrinsicMetric, height: tall) }

    override func layout() {
        super.layout()
        guard bounds.width > 0, !tiles.isEmpty else { return }
        let sizes = tiles.map(\.fittingSize)
        let widest = (sizes.map(\.width).max() ?? 0) + gap, high = sizes.map(\.height).max() ?? 0
        let columns = widest * CGFloat(tiles.count) <= bounds.width + gap ? tiles.count : (tiles.count + 1) / 2
        let wide = bounds.width / CGFloat(columns)
        for (index, tile) in tiles.enumerated() {
            let x = CGFloat(index % columns) * wide, isRight = userInterfaceLayoutDirection == .rightToLeft
            let width = min(sizes[index].width, wide)
            tile.frame = NSRect(
                x: isRight ? bounds.width - x - width : x, y: CGFloat(index / columns) * (high + gap), width: width, height: high)
        }
        let rows = (tiles.count - 1) / columns + 1
        let next = CGFloat(rows) * high + CGFloat(rows - 1) * gap
        guard next != tall else { return }
        tall = next
        invalidateIntrinsicContentSize()
    }
}

/// A name the page is about, drawn as a chip in one of the lights' colours.
final class JournalChip: NSButton {
    private let tint: NSColor
    private let run: () -> Void

    init(_ name: String, tint: NSColor, run: @escaping () -> Void) {
        self.tint = tint
        self.run = run
        super.init(frame: .zero)
        title = name
        isBordered = false
        font = .systemFont(ofSize: 12.5 * MacTheme.UIScale.factor, weight: .medium)
        contentTintColor = MacTheme.Color.label
        target = self
        action = #selector(pressed)
        HoverPlate.attach(to: self, placement: .over, radius: 14)
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    override var intrinsicContentSize: NSSize {
        let words = super.intrinsicContentSize
        return NSSize(width: words.width + 24, height: max(words.height + 10, 26))
    }

    override var fittingSize: NSSize { intrinsicContentSize }

    override func draw(_ dirtyRect: NSRect) {
        let path = NSBezierPath(roundedRect: bounds.insetBy(dx: 0.5, dy: 0.5), xRadius: bounds.height / 2, yRadius: bounds.height / 2)
        tint.withAlphaComponent(0.16).setFill()
        path.fill()
        tint.withAlphaComponent(0.55).setStroke()
        path.stroke()
        super.draw(dirtyRect)
    }

    @objc private func pressed() { run() }
}
