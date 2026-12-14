import AppKit
import CodingAgentKit
import TailscodeCore

/// The strip at the head of the party that says what the catalogs said lately (`ModelNews`): a
/// newer model on a line the person uses, or one they hold that a server stopped offering. A line
/// is the model on its house's colour, one sentence, its presses and a close. A hold offers those
/// presses and dismisses the line, or every line when more than one is showing. Everything it
/// says is Core's reading (`PartyInputs.news`, `ModelNewsLine.hold`). Placed by frame, as tall as
/// its words need.
@MainActor
final class PartyNewsView: NSView {
    var onPress: ((ModelNewsLine, ModelNewsLine.Action) -> Void)?
    private let head = NSTextField(labelWithString: "")
    private let spark = NSImageView()
    private var rows: [Row] = []
    private(set) var lines: [ModelNewsLine] = []

    private static var pad: CGFloat { 10 * PartyMetrics.scale }
    private static var headHeight: CGFloat { PartyMetrics.lineHeight(PartyMetrics.headFont) + 6 * PartyMetrics.scale }

    init() {
        super.init(frame: .zero)
        wantsLayer = true
        layer?.cornerCurve = .continuous
        head.font = PartyMetrics.headFont
        head.textColor = MacTheme.Color.secondaryLabel
        spark.image = NSImage(systemSymbolName: "sparkles", accessibilityDescription: nil)
        spark.symbolConfiguration = .init(pointSize: 10 * PartyMetrics.scale, weight: .semibold)
        spark.contentTintColor = MacTheme.Color.accent
        addSubview(spark)
        addSubview(head)
        setAccessibilityElement(false)
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    override var isFlipped: Bool { true }

    func show(_ fresh: [ModelNewsLine]) {
        guard fresh != lines else { return }
        lines = fresh
        isHidden = fresh.isEmpty
        head.stringValue = ModelNewsLine.heading(fresh.count).uppercased()
        rows.forEach { $0.removeFromSuperview() }
        rows = fresh.map { line in
            let row = Row(line: line, among: fresh.count)
            row.onPress = { [weak self] action in self?.onPress?(line, action) }
            addSubview(row)
            return row
        }
        needsLayout = true
        restyle()
    }

    /// The strip as tall as its lines need at `width`; nothing when there is nothing to say.
    func height(at width: CGFloat) -> CGFloat {
        guard !lines.isEmpty else { return 0 }
        let inner = width - 2 * Self.pad
        let body = rows.reduce(CGFloat(0)) { $0 + $1.height(at: inner) }
        return ceil(Self.pad + Self.headHeight + body + 4 * PartyMetrics.scale)
    }

    override func layout() {
        super.layout()
        let scale = PartyMetrics.scale
        let inner = bounds.width - 2 * Self.pad
        let size = 12 * scale
        spark.frame = NSRect(x: Self.pad, y: Self.pad - 1 * scale, width: size, height: size)
        head.sizeToFit()
        head.setFrameOrigin(NSPoint(x: spark.frame.maxX + 5 * scale, y: Self.pad - 1 * scale))
        var y = Self.pad + Self.headHeight
        for (index, row) in rows.enumerated() {
            let height = row.height(at: inner)
            row.frame = NSRect(x: Self.pad, y: y, width: inner, height: height)
            row.showsRule = index > 0
            y += height
        }
        layer?.cornerRadius = 12 * scale
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        restyle()
    }

    private func restyle() {
        effectiveAppearance.performAsCurrentDrawingAppearance {
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            layer?.backgroundColor = MacTheme.Color.accent.withAlphaComponent(0.09).cgColor
            layer?.borderWidth = 1
            layer?.borderColor = MacTheme.Color.accent.withAlphaComponent(0.4).cgColor
            CATransaction.commit()
        }
    }

    /// One line: the house's dot, the name over the sentence, the presses and a close.
    @MainActor
    final class Row: NSView {
        var onPress: ((ModelNewsLine.Action) -> Void)?
        var showsRule = false {
            didSet { rule.isHidden = !showsRule }
        }
        let line: ModelNewsLine
        let among: Int
        private let dot = CALayer()
        private let title = NSTextField(wrappingLabelWithString: "")
        private let detail = NSTextField(wrappingLabelWithString: "")
        private var buttons: [NSButton] = []
        private var prominent: [Bool] = []
        private let close = NSButton()
        private let rule = NSView()

        private static var titleFont: NSFont { .systemFont(ofSize: 13 * PartyMetrics.scale, weight: .semibold) }
        private static var detailFont: NSFont { .systemFont(ofSize: 11 * PartyMetrics.scale) }
        private static var pressFont: NSFont { .systemFont(ofSize: 12 * PartyMetrics.scale, weight: .semibold) }
        private static var pressHeight: CGFloat { 24 * PartyMetrics.scale }

        private static func pressWidth(_ button: NSButton) -> CGFloat {
            ceil(PartyMetrics.width(of: button.title, font: pressFont)) + 22 * PartyMetrics.scale
        }

        init(line: ModelNewsLine, among: Int) {
            self.line = line
            self.among = among
            super.init(frame: .zero)
            wantsLayer = true
            layer?.addSublayer(dot)
            title.isSelectable = false
            title.font = Self.titleFont
            title.stringValue = line.title
            title.maximumNumberOfLines = 2
            detail.isSelectable = false
            detail.font = Self.detailFont
            detail.stringValue = line.detail
            detail.maximumNumberOfLines = 2
            for press in [line.secondary, line.primary].compactMap({ $0 }) {
                let button = NSButton(title: press.title, target: self, action: #selector(pressed(_:)))
                button.isBordered = false
                button.wantsLayer = true
                button.layer?.cornerCurve = .continuous
                button.tag = buttons.count
                button.setAccessibilityLabel(press.title)
                buttons.append(button)
                prominent.append(press.title == line.primary?.title)
                addSubview(button)
            }
            close.image = NSImage(
                systemSymbolName: "xmark", accessibilityDescription: Localized.text("Dismiss"))
            close.symbolConfiguration = .init(pointSize: 10 * PartyMetrics.scale, weight: .semibold)
            close.isBordered = false
            close.contentTintColor = MacTheme.Color.secondaryLabel
            close.toolTip = Localized.text("Dismiss")
            close.target = self
            close.action = #selector(dismiss)
            rule.wantsLayer = true
            rule.isHidden = true
            for view in [title, detail, close, rule] as [NSView] { addSubview(view) }
            setAccessibilityElement(true)
            setAccessibilityRole(.group)
            setAccessibilityLabel(line.spoken)
            restyle()
        }

        @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

        override var isFlipped: Bool { true }

        private var actions: [ModelNewsLine.Action] {
            [line.secondary, line.primary].compactMap { $0?.action }
        }

        private func trailingWidth() -> CGFloat {
            let scale = PartyMetrics.scale
            let presses = buttons.reduce(CGFloat(0)) { total, button in
                total + Self.pressWidth(button) + 6 * scale
            }
            return presses + 22 * scale
        }

        private func wordsWidth(at width: CGFloat) -> CGFloat {
            max(80, width - 20 * PartyMetrics.scale - trailingWidth() - 8 * PartyMetrics.scale)
        }

        func height(at width: CGFloat) -> CGFloat {
            let wide = wordsWidth(at: width)
            let words =
                PartyMetrics.height(of: line.title, font: Self.titleFont, width: wide, maxLines: 2)
                + PartyMetrics.height(of: line.detail, font: Self.detailFont, width: wide, maxLines: 2)
            return ceil(max(38 * PartyMetrics.scale, words + 12 * PartyMetrics.scale))
        }

        override func layout() {
            super.layout()
            let scale = PartyMetrics.scale
            let mid = bounds.height / 2
            let size = 9 * scale
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            dot.frame = CGRect(x: 4 * scale, y: mid - size / 2, width: size, height: size)
            dot.cornerRadius = size / 2
            CATransaction.commit()
            let wide = wordsWidth(at: bounds.width)
            let titleHeight = PartyMetrics.height(of: line.title, font: Self.titleFont, width: wide, maxLines: 2)
            let detailHeight = PartyMetrics.height(of: line.detail, font: Self.detailFont, width: wide, maxLines: 2)
            let top = mid - (titleHeight + detailHeight) / 2
            title.frame = NSRect(x: 20 * scale, y: top, width: wide, height: titleHeight)
            detail.frame = NSRect(x: 20 * scale, y: top + titleHeight, width: wide, height: detailHeight)
            let closeSize = 18 * scale
            close.frame = NSRect(
                x: bounds.width - closeSize, y: mid - closeSize / 2, width: closeSize, height: closeSize)
            var right = close.frame.minX - 4 * scale
            for button in buttons.reversed() {
                let wide = Self.pressWidth(button)
                right -= wide
                button.frame = NSRect(
                    x: right, y: mid - Self.pressHeight / 2, width: wide, height: Self.pressHeight)
                button.layer?.cornerRadius = Self.pressHeight / 2
                right -= 6 * scale
            }
            rule.frame = NSRect(x: 0, y: 0, width: bounds.width, height: 1)
            effectiveAppearance.performAsCurrentDrawingAppearance {
                rule.layer?.backgroundColor = MacTheme.Color.separator.cgColor
            }
        }

        override func viewDidChangeEffectiveAppearance() {
            super.viewDidChangeEffectiveAppearance()
            restyle()
        }

        private func restyle() {
            effectiveAppearance.performAsCurrentDrawingAppearance {
                let hue = line.chip.map(MacTheme.Color.modelIdentity) ?? MacTheme.Color.secondaryLabel
                CATransaction.begin()
                CATransaction.setDisableActions(true)
                if line.kind == .gone {
                    dot.backgroundColor = NSColor.clear.cgColor
                    dot.borderWidth = 1.5
                    dot.borderColor = hue.cgColor
                } else {
                    dot.backgroundColor = hue.cgColor
                    dot.borderWidth = 0
                }
                CATransaction.commit()
                for (button, lit) in zip(buttons, prominent) {
                    button.layer?.backgroundColor =
                        lit
                        ? MacTheme.Color.accent.cgColor
                        : NSColor.labelColor.withAlphaComponent(0.08).cgColor
                    button.attributedTitle = NSAttributedString(
                        string: button.title,
                        attributes: [
                            .font: Self.pressFont,
                            .foregroundColor: lit ? MacTheme.Color.onAccent : MacTheme.Color.label,
                        ])
                }
                title.textColor = line.kind == .gone ? MacTheme.Color.secondaryLabel : MacTheme.Color.label
                detail.textColor = line.kind == .gone ? MacTheme.Color.danger : MacTheme.Color.secondaryLabel
            }
        }

        @objc private func pressed(_ sender: NSButton) {
            guard actions.indices.contains(sender.tag) else { return }
            onPress?(actions[sender.tag])
        }

        @objc private func dismiss() {
            ModelNews.dismiss(line.id)
        }

        override func menu(for event: NSEvent) -> NSMenu? {
            let menu = NSMenu()
            menu.autoenablesItems = false
            var section = -1
            for hold in line.hold(among: among) {
                if section >= 0, hold.section != section { menu.addItem(.separator()) }
                section = hold.section
                let item = ClosureMenuItem(title: hold.title) { [weak self] in self?.perform(hold.verb) }
                item.image = NSImage(systemSymbolName: Self.symbol(hold.verb), accessibilityDescription: nil)
                menu.addItem(item)
            }
            return menu
        }

        private func perform(_ verb: ModelNewsLine.Hold.Verb) {
            switch verb {
            case .act(let action): onPress?(action)
            case .dismiss: ModelNews.dismiss(line.id)
            case .dismissAll: ModelNews.dismissAll()
            }
        }

        private static func symbol(_ verb: ModelNewsLine.Hold.Verb) -> String {
            switch verb {
            case .act(.take): return "arrow.right.circle"
            case .act(.swap): return "arrow.left.arrow.right"
            case .act(.place): return "plus.circle"
            case .act(.refill): return "arrow.triangle.2.circlepath"
            case .dismiss: return "xmark"
            case .dismissAll: return "xmark.circle"
            }
        }
    }
}
